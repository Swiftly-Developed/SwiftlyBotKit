import Foundation
import XCTest
import XCTVapor
import SQLKit
@testable import SwiftlyBotKit

/// Every public query, against the package's own migrations.
final class BotKitQueriesIntegrationTests: PostgresIntegrationTestCase {

    private let brussels = TimeZone(identifier: "Europe/Brussels")!
    /// 2026-09-26 in Brussels (UTC+2).
    private let day = BotKitDay("2026-09-26")!
    private let midnight = Date(timeIntervalSince1970: 1_790_373_600)
    private var noon: Date { midnight.addingTimeInterval(12 * 3_600) }

    /// One Brussels day of traffic on the site `web`, with a row the day
    /// before, a row the day after and a row on another site around it.
    private func seed() async throws -> BotKitQueries {
        var config = baseConfiguration()
        config.pageViews.isEnabled = true
        config.pageViews.dimensions.isEnabled = true
        config.dashboard.timeZone = .europeBrussels
        try BotKit.install(on: app, config: config)
        try await app.autoMigrate()

        try await insertBotRows(at: [noon, noon, noon], siteKey: "web", path: "/pricing/")
        try await insertBotRows(at: [noon], siteKey: "web", path: "/robots.txt", verification: .unverified)
        try await insertBotRows(at: [noon, noon], siteKey: "web", path: "/", agent: "Claude-User",
                                operatorName: "Anthropic", purpose: .userTriggered)
        try await insertBotRows(at: [midnight.addingTimeInterval(10 * 3_600)], siteKey: "web", path: "/",
                                agent: "Claude-User", operatorName: "Anthropic", purpose: .userTriggered,
                                verification: .spoofed)
        try await insertBotRows(at: [noon.addingTimeInterval(-86_400)], siteKey: "web", path: "/pricing/")
        try await insertBotRows(at: [noon], siteKey: "other", path: "/pricing/")
        for (platform, count) in [("ChatGPT", 2), ("Claude", 1)] {
            try await sql().raw("""
                INSERT INTO ai_bot_visits (id, site_key, path, method, status_code, verification, referrer_platform, ip_hash, created_at)
                SELECT gen_random_uuid(), 'web', '/', 'GET', 200, 'notApplicable', \(bind: platform), 'hash', \(bind: noon)
                FROM generate_series(1, \(bind: count))
                """).run()
        }

        let counter = try XCTUnwrap(app.storage[BotKit.PageViewCounterKey.self])
        func facts(referer: String, query: String?) -> PageViewFacts {
            var headers = HTTPHeaders()
            headers.add(name: .referer, value: referer)
            return .derive(headers: headers, query: query, host: "example.com", clientIP: nil, countries: nil)
        }
        let newsletter = facts(referer: "https://www.google.com/", query: "utm_source=newsletter")
        for _ in 0..<6 { counter.record(siteKey: "web", path: "/pricing/", facts: newsletter, at: noon) }
        let bing = facts(referer: "https://www.bing.com/", query: nil)
        for _ in 0..<2 { counter.record(siteKey: "web", path: "/", facts: bing, at: midnight.addingTimeInterval(900)) }
        counter.record(siteKey: "web", path: "/pricing/", facts: newsletter, at: noon.addingTimeInterval(86_400))
        await counter.flush()

        return try BotKit.queries(on: app.db)
    }

    private func oneDay() throws -> BotKitPeriod { try .day(day, in: brussels) }

    func testAgentVisitsPerBucketAndPurpose() async throws {
        let queries = try await seed()
        let points = try await queries.agentVisits(in: oneDay(), siteKey: "web")
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points[0].start, midnight)
        XCTAssertEqual(points[0].end, midnight.addingTimeInterval(86_400))
        XCTAssertEqual(points[0].total, 7)
        XCTAssertEqual(points[0].purposes.map(\.purpose), AIAgentPurpose.displayOrder)
        XCTAssertEqual(points[0].purposes.map(\.count), [3, 0, 0, 4, 0])

        let twoDays = try BotKitPeriod.days(2, endingOn: day, in: brussels)
        let perDay = try await queries.agentVisits(in: twoDays, siteKey: "web")
        XCTAssertEqual(perDay.map(\.total), [1, 7])
        let allSites = try await queries.agentVisits(in: oneDay(), by: .total)
        XCTAssertEqual(allSites.map(\.total), [8])
        let hours = try await queries.agentVisits(in: oneDay(), siteKey: "web", by: .hour)
        XCTAssertEqual(hours.count, 24)
        XCTAssertEqual(hours[10].total, 1)
        XCTAssertEqual(hours[12].total, 6)
    }

    func testAgentTotalsByPurposeAndVerification() async throws {
        let queries = try await seed()
        let totals = try await queries.agentTotals(in: oneDay(), siteKey: "web")
        XCTAssertEqual(totals.visits, 7)
        XCTAssertEqual(totals.purposes.map(\.count), [3, 0, 0, 4, 0])
        XCTAssertEqual(totals.verified, 5)
        XCTAssertEqual(totals.unverified, 1)
        XCTAssertEqual(totals.spoofed, 1)
    }

    func testTopAgentsWithOperatorAndVerifiedCounts() async throws {
        let queries = try await seed()
        let agents = try await queries.topAgents(in: oneDay(), siteKey: "web")
        XCTAssertEqual(agents, [
            .init(name: "GPTBot", operatorName: "OpenAI", purpose: .training, count: 4, verified: 3, spoofed: 0),
            .init(name: "Claude-User", operatorName: "Anthropic", purpose: .userTriggered, count: 3, verified: 2, spoofed: 1),
        ])
        let first = try await queries.topAgents(in: oneDay(), siteKey: "web", limit: 1)
        XCTAssertEqual(first.map(\.name), ["GPTBot"])
    }

    func testReferralsByPlatform() async throws {
        let queries = try await seed()
        let referrals = try await queries.referrals(in: oneDay(), siteKey: "web")
        XCTAssertEqual(referrals, [.init(platform: "ChatGPT", count: 2), .init(platform: "Claude", count: 1)])
        let other = try await queries.referrals(in: oneDay(), siteKey: "other")
        XCTAssertEqual(other, [])
    }

    func testPageViewsPerDayHourAndQuarterHour() async throws {
        let queries = try await seed()
        // robots.txt is a request, not a page read.
        let days = try await queries.pageViews(in: oneDay(), siteKey: "web")
        XCTAssertEqual(days, [.init(start: midnight, end: midnight.addingTimeInterval(86_400), people: 8, agents: 6)])
        let hours = try await queries.pageViews(in: oneDay(), siteKey: "web", by: .hour)
        XCTAssertEqual(hours.count, 24)
        XCTAssertEqual(hours[0].people, 2)
        XCTAssertEqual(hours[12].people, 6)
        XCTAssertEqual(hours[12].agents, 5)
        let quarters = try await queries.pageViews(in: oneDay(), siteKey: "web", by: .quarterHour)
        XCTAssertEqual(quarters.count, 96)
        XCTAssertEqual(quarters[1].people, 2)
        XCTAssertEqual(quarters.map(\.people).reduce(0, +), 8)
    }

    func testPageViewCountsPerSiteAndPath() async throws {
        let queries = try await seed()
        let counts = try await queries.pageViewCounts(in: oneDay())
        XCTAssertEqual(counts.map(\.siteKey), ["web", "web"])
        XCTAssertEqual(counts.map(\.path), ["/pricing/", "/"])
        XCTAssertEqual(counts.map(\.views), [6, 2])
        let quarters = try await queries.pageViewCounts(in: oneDay(), siteKey: "web", by: .quarterHour)
        XCTAssertEqual(quarters.map(\.start), [midnight.addingTimeInterval(900), noon])
    }

    func testTopPagesSplitByAudience() async throws {
        let queries = try await seed()
        let people = try await queries.topPages(in: oneDay(), siteKey: "web")
        XCTAssertEqual(people, [.init(path: "/pricing/", people: 6, agents: 3), .init(path: "/", people: 2, agents: 3)])
        let agents = try await queries.topPages(in: oneDay(), siteKey: "web", audience: .agents)
        XCTAssertEqual(agents.map(\.path), ["/", "/pricing/"])
        let combined = try await queries.topPages(in: oneDay(), siteKey: "web", audience: .combined, limit: 1)
        XCTAssertEqual(combined.map(\.path), ["/pricing/"])
    }

    func testDimensionCountsFoldSmallValues() async throws {
        let queries = try await seed()
        // Two views came from bing.com: under 5, so folded, never listed.
        let referrers = try await queries.dimensionCounts(.referrer, in: oneDay(), siteKey: "web")
        XCTAssertEqual(referrers.rows, [.init(value: "google.com", path: nil, count: 6)])
        XCTAssertEqual(referrers.total, 8)
        XCTAssertEqual(referrers.folded, 2)

        let sources = try await queries.dimensionCounts(.campaignSource, in: oneDay(), siteKey: "web", perPage: true)
        XCTAssertEqual(sources.rows, [.init(value: "newsletter", path: "/pricing/", count: 6)])
        XCTAssertEqual(sources.folded, 2)

        let withoutGoogle = try await queries.dimensionCounts(.referrer, in: oneDay(), excluding: ["google.com"])
        XCTAssertEqual(withoutGoogle.rows, [])
        XCTAssertEqual(withoutGoogle.total, 2)

        // The view on the 27th is outside the day and inside two days.
        let twoDays = try BotKitPeriod(from: day, through: day.adding(days: 1), in: brussels)
        let both = try await queries.dimensionCounts(.referrer, in: twoDays, siteKey: "web")
        XCTAssertEqual(both.rows.map(\.count), [7])
    }

    func testTheThresholdHasAFloor() async throws {
        _ = try await seed()
        let queries = try BotKit.queries(on: app.db, smallCellThreshold: 1)
        let referrers = try await queries.dimensionCounts(.referrer, in: oneDay(), siteKey: "web")
        XCTAssertEqual(referrers.rows.map(\.value), ["google.com"])
    }

    func testLandingPages() async throws {
        let queries = try await seed()
        let landings = try await queries.landingPages(in: oneDay(), siteKey: "web")
        XCTAssertEqual(landings.rows, [.init(value: "/pricing/", path: nil, count: 6), .init(value: "/", path: nil, count: 2)])
        XCTAssertEqual(landings.total, 8)
        let first = try await queries.landingPages(in: oneDay(), siteKey: "web", limit: 1)
        XCTAssertEqual(first.folded, 2)
    }

    /// The rows hold `hash` as the IP hash and `test` as the user agent.
    func testResultsEncodeWithoutIPHashOrUserAgent() async throws {
        let queries = try await seed()
        let period = try oneDay()
        let encoder = JSONEncoder()
        var json = ""
        json += String(decoding: try encoder.encode(try await queries.agentVisits(in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.agentTotals(in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.topAgents(in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.referrals(in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.pageViews(in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.pageViewCounts(in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.topPages(in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.dimensionCounts(.referrer, in: period)), as: UTF8.self)
        json += String(decoding: try encoder.encode(try await queries.landingPages(in: period)), as: UTF8.self)
        XCTAssertTrue(json.contains("GPTBot"))
        XCTAssertFalse(json.contains("hash"))
        XCTAssertFalse(json.contains("test"))
        XCTAssertFalse(json.lowercased().contains("useragent"))
    }
}
