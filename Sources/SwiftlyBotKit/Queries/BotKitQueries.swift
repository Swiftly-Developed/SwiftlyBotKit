import Foundation
import Fluent
import SQLKit

extension BotKit {
    /// The read-only queries behind the dashboard, for your own pages and
    /// reports. See <doc:BuildingYourOwnDashboard>.
    ///
    /// - Parameters:
    ///   - database: The database the package's tables are in.
    ///   - smallCellThreshold: Dimension values with fewer views than this are
    ///     folded together, as on the dashboard. At least 3.
    /// - Throws: ``BotKitQueryError/notSQLDatabase``.
    public static func queries(on database: any Database, smallCellThreshold: Int = 5) throws -> BotKitQueries {
        guard let sql = database as? any SQLDatabase else { throw BotKitQueryError.notSQLDatabase }
        return BotKitQueries(database: sql, smallCellThreshold: max(3, smallCellThreshold))
    }
}

/// What the dashboard counts, as values: AI agent visits, page views and the
/// page view dimensions, for one site or all of them over a ``BotKitPeriod``.
///
/// **PostgreSQL only**, like the dashboard. Nothing here returns an IP
/// address, an IP hash or a user agent, and dimension values under the small
/// cell threshold are folded into ``Ranking/folded``.
///
/// `siteKey` is `nil` for every site.
public struct BotKitQueries: Sendable {
    let database: any SQLDatabase
    let smallCellThreshold: Int

    // MARK: - Results

    /// A count for one ``AIAgentPurpose``.
    public struct PurposeCount: Sendable, Equatable, Codable {
        public let purpose: AIAgentPurpose
        public let count: Int
    }

    /// AI agent requests in one bucket of time.
    public struct AgentVisitsPoint: Sendable, Equatable, Codable {
        public let start: Date
        /// Not included.
        public let end: Date
        public let total: Int
        /// Every purpose, in ``AIAgentPurpose/displayOrder``.
        public let purposes: [PurposeCount]
    }

    /// AI agent requests over a period.
    public struct AgentTotals: Sendable, Equatable, Codable {
        public let visits: Int
        /// Every purpose, in ``AIAgentPurpose/displayOrder``.
        public let purposes: [PurposeCount]
        /// The source IP was in the operator's published ranges.
        public let verified: Int
        /// The operator publishes no ranges to check against.
        public let unverified: Int
        /// The source IP was outside the operator's published ranges.
        public let spoofed: Int
    }

    /// One AI agent's requests.
    public struct AgentRow: Sendable, Equatable, Codable {
        /// The agent's token, such as `GPTBot`.
        public let name: String
        public let operatorName: String
        public let purpose: AIAgentPurpose?
        public let count: Int
        public let verified: Int
        public let spoofed: Int
    }

    /// Whose page reads a list is ranked by.
    public enum Audience: String, Sendable, Codable, CaseIterable {
        case people
        case agents
        case combined
    }

    /// One page's reads.
    public struct PageRow: Sendable, Equatable, Codable {
        public let path: String
        /// Page views by people.
        public let people: Int
        /// Successful page requests by AI agents.
        public let agents: Int
    }

    /// People who arrived from one AI assistant.
    public struct ReferralRow: Sendable, Equatable, Codable {
        /// Such as `ChatGPT`.
        public let platform: String
        public let count: Int
    }

    /// Page reads in one bucket of time.
    public struct PageViewsPoint: Sendable, Equatable, Codable {
        public let start: Date
        /// Not included.
        public let end: Date
        public let people: Int
        public let agents: Int
    }

    /// People's views of one page of one site in one bucket of time.
    public struct PageViewCount: Sendable, Equatable, Codable {
        public let start: Date
        /// Not included.
        public let end: Date
        public let siteKey: String
        public let path: String
        public let views: Int
    }

    /// A ranked list from the daily dimension counters.
    public struct Ranking: Sendable, Equatable, Codable {
        public struct Row: Sendable, Equatable, Codable {
            /// The dimension's value, or the path for landing pages.
            public let value: String
            /// The page, when the ranking was asked for per page.
            public let path: String?
            public let count: Int
        }

        /// Largest first.
        public let rows: [Row]
        /// Every view the ranking is a share of, ``folded`` included.
        public let total: Int
        /// Views left out of ``rows``: values under the small cell threshold
        /// and what the limit cut off.
        public let folded: Int
    }

    // MARK: - AI agents

    /// AI agent requests per bucket and purpose. Quiet buckets are included.
    public func agentVisits(
        in period: BotKitPeriod,
        siteKey: String? = nil,
        by granularity: BotKitPeriod.Granularity = .day
    ) async throws -> [AgentVisitsPoint] {
        let plan = try plan(period, granularity, audiences: [.agents], dimensions: [.purpose], siteKey: siteKey)
        var counts = Array(repeating: [AIAgentPurpose: Int](), count: plan.periods.count)
        for row in try await rows(plan) {
            counts[row.period][Self.purpose(row.purpose), default: 0] += row.count
        }
        return zip(plan.periods, counts).map { bucket, counts in
            .init(start: bucket.start, end: bucket.end, total: counts.values.reduce(0, +),
                  purposes: Self.purposeCounts(counts))
        }
    }

    /// AI agent requests over the period, by purpose and by verification.
    public func agentTotals(in period: BotKitPeriod, siteKey: String? = nil) async throws -> AgentTotals {
        let plan = try plan(period, .total, audiences: [.agents], dimensions: [.purpose, .verification], siteKey: siteKey)
        var purposes: [AIAgentPurpose: Int] = [:]
        var verification: [String: Int] = [:]
        for row in try await rows(plan) {
            purposes[Self.purpose(row.purpose), default: 0] += row.count
            verification[row.verification ?? "", default: 0] += row.count
        }
        return .init(
            visits: purposes.values.reduce(0, +),
            purposes: Self.purposeCounts(purposes),
            verified: verification[BotVerification.verified.rawValue] ?? 0,
            unverified: verification[BotVerification.unverified.rawValue] ?? 0,
            spoofed: verification[BotVerification.spoofed.rawValue] ?? 0
        )
    }

    /// The agents with the most requests, largest first.
    public func topAgents(in period: BotKitPeriod, siteKey: String? = nil, limit: Int = 12) async throws -> [AgentRow] {
        let plan = try plan(period, .total, audiences: [.agents],
                            dimensions: [.agent, .purpose, .verification], siteKey: siteKey)
        struct Key: Hashable { let name: String, operatorName: String, purpose: AIAgentPurpose? }
        var agents: [Key: (count: Int, verified: Int, spoofed: Int)] = [:]
        for row in try await rows(plan) {
            guard let name = row.agent else { continue }
            let key = Key(name: name, operatorName: row.agentOperator ?? "Unknown",
                          purpose: row.purpose.flatMap(AIAgentPurpose.init(rawValue:)))
            agents[key, default: (0, 0, 0)].count += row.count
            if row.verification == BotVerification.verified.rawValue { agents[key]?.verified += row.count }
            if row.verification == BotVerification.spoofed.rawValue { agents[key]?.spoofed += row.count }
        }
        return agents
            .map { AgentRow(name: $0.name, operatorName: $0.operatorName, purpose: $0.purpose,
                            count: $1.count, verified: $1.verified, spoofed: $1.spoofed) }
            .sorted { ($1.count, $0.name, $0.operatorName) < ($0.count, $1.name, $1.operatorName) }
            .prefix(max(0, limit)).map { $0 }
    }

    /// People who arrived from an AI assistant's answer, per assistant,
    /// largest first.
    public func referrals(in period: BotKitPeriod, siteKey: String? = nil, limit: Int = 10) async throws -> [ReferralRow] {
        let plan = try plan(period, .total, audiences: [.referrals], dimensions: [.referrer], siteKey: siteKey)
        return try await rows(plan)
            .compactMap { row in row.referrer.map { ReferralRow(platform: $0, count: row.count) } }
            .prefix(max(0, limit)).map { $0 }
    }

    // MARK: - Page views

    /// Page reads per bucket, by people and by AI agents. Quiet buckets are
    /// included. An agent's read is a successful `GET` of a page, so the two
    /// add up like for like.
    ///
    /// Needs ``BotKitConfiguration/PageViews/isEnabled``.
    public func pageViews(
        in period: BotKitPeriod,
        siteKey: String? = nil,
        by granularity: BotKitPeriod.Granularity = .day
    ) async throws -> [PageViewsPoint] {
        let plan = try plan(period, granularity, audiences: [.agents, .people], dimensions: [], siteKey: siteKey)
        var people = Array(repeating: 0, count: plan.periods.count)
        var agents = people
        for row in try await rows(plan) {
            if row.audience == .people { people[row.period] += row.count } else { agents[row.period] += row.count }
        }
        return plan.periods.enumerated().map { index, bucket in
            .init(start: bucket.start, end: bucket.end, people: people[index], agents: agents[index])
        }
    }

    /// People's page views per bucket, site and path: oldest bucket first,
    /// most-viewed page first within it. Only what was viewed is returned.
    ///
    /// Needs ``BotKitConfiguration/PageViews/isEnabled``.
    public func pageViewCounts(
        in period: BotKitPeriod,
        siteKey: String? = nil,
        by granularity: BotKitPeriod.Granularity = .day
    ) async throws -> [PageViewCount] {
        let plan = try plan(period, granularity, audiences: [.people], dimensions: [.site, .path], siteKey: siteKey)
        return try await rows(plan).compactMap { row in
            guard let site = row.site, let path = row.path else { return nil }
            let bucket = plan.periods[row.period]
            return .init(start: bucket.start, end: bucket.end, siteKey: site, path: path, views: row.count)
        }
    }

    /// The most-read pages for `audience`, each with both counts.
    ///
    /// Needs ``BotKitConfiguration/PageViews/isEnabled``.
    public func topPages(
        in period: BotKitPeriod,
        siteKey: String? = nil,
        audience: Audience = .people,
        limit: Int = 25
    ) async throws -> [PageRow] {
        let plan = try plan(period, .total, audiences: [.agents, .people], dimensions: [.path], siteKey: siteKey)
        var pages: [String: (people: Int, agents: Int)] = [:]
        for row in try await rows(plan) {
            guard let path = row.path else { continue }
            if row.audience == .people { pages[path, default: (0, 0)].people += row.count }
            else { pages[path, default: (0, 0)].agents += row.count }
        }
        func rank(_ row: PageRow) -> Int {
            switch audience {
            case .people: return row.people
            case .agents: return row.agents
            case .combined: return row.people + row.agents
            }
        }
        return pages
            .map { PageRow(path: $0, people: $1.people, agents: $1.agents) }
            .filter { rank($0) > 0 }
            .sorted { (rank($1), $0.path) < (rank($0), $1.path) }
            .prefix(max(0, limit)).map { $0 }
    }

    // MARK: - Dimensions

    /// The most frequent values of `dimension`: referring hosts, `utm_`
    /// values, countries and so on.
    ///
    /// Dimensions are stored per day in the zone of
    /// ``BotKitConfiguration/Dashboard/timeZone``; the period's dates are read
    /// as those days, so use that zone for the period.
    ///
    /// Needs ``BotKitConfiguration/PageViews/Dimensions/isEnabled``.
    ///
    /// - Parameters:
    ///   - perPage: Rank each value per page instead of over all pages.
    ///   - excluding: Values to leave out of the rows and the total, such as
    ///     `(internal)` for referrers.
    public func dimensionCounts(
        _ dimension: PageViewDimension,
        in period: BotKitPeriod,
        siteKey: String? = nil,
        perPage: Bool = false,
        excluding: [String] = [],
        limit: Int = 10
    ) async throws -> Ranking {
        Ranking(try await pageViewQueries(period).ranking(
            dimension, firstDay: period.first.isoDate, lastDay: period.last.isoDate, siteKey: siteKey,
            excluding: excluding, smallCellThreshold: smallCellThreshold, perPage: perPage, limit: max(0, limit)
        ))
    }

    /// The pages people opened first: views with no previous page on the same
    /// site. Paths are not folded; ``Ranking/folded`` is what the limit cut off.
    ///
    /// Stored per day and enabled like ``dimensionCounts(_:in:siteKey:perPage:excluding:limit:)``.
    public func landingPages(in period: BotKitPeriod, siteKey: String? = nil, limit: Int = 10) async throws -> Ranking {
        Ranking(try await pageViewQueries(period).landingPages(
            firstDay: period.first.isoDate, lastDay: period.last.isoDate, siteKey: siteKey, limit: max(0, limit)
        ))
    }

    // MARK: - Shared

    private func plan(
        _ period: BotKitPeriod,
        _ granularity: BotKitPeriod.Granularity,
        audiences: [BotExportAudience],
        dimensions: [BotExportDimension],
        siteKey: String?
    ) throws -> BotExportPlan {
        BotExportPlan(
            start: period.start, end: period.end, periods: try period.buckets(granularity), detail: .total,
            audiences: audiences, dimensions: dimensions,
            // With people in the query, agents count only what a person could have read.
            pageReadsOnly: audiences.contains(.people), siteKey: siteKey, timeZone: period.timeZone
        )
    }

    private func rows(_ plan: BotExportPlan) async throws -> [BotExportQueries.GroupedRow] {
        try await BotExportQueries(database: database).grouped(plan)
    }

    private func pageViewQueries(_ period: BotKitPeriod) -> PageViewQueries {
        PageViewQueries(database: database, timeZone: period.timeZone)
    }

    /// A row without a purpose counts as a scraper, as on the dashboard.
    private static func purpose(_ raw: String?) -> AIAgentPurpose {
        raw.flatMap(AIAgentPurpose.init(rawValue:)) ?? .scraper
    }

    private static func purposeCounts(_ counts: [AIAgentPurpose: Int]) -> [PurposeCount] {
        AIAgentPurpose.displayOrder.map { .init(purpose: $0, count: counts[$0] ?? 0) }
    }
}

private extension BotKitQueries.Ranking {
    init(_ ranking: PageViewRanking) {
        self.init(
            rows: ranking.rows.map { .init(value: $0.value, path: $0.path, count: $0.count) },
            total: ranking.total, folded: ranking.folded
        )
    }
}
