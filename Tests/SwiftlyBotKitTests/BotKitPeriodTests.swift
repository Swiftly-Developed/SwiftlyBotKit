import Foundation
import XCTest
@testable import SwiftlyBotKit

final class BotKitPeriodTests: XCTestCase {

    private let brussels = TimeZone(identifier: "Europe/Brussels")!

    func testDayParsesAndRefusesDatesThatDoNotExist() {
        XCTAssertEqual(BotKitDay("2026-09-26")?.isoDate, "2026-09-26")
        XCTAssertNil(BotKitDay("2026-02-30"))
        XCTAssertNil(BotKitDay("26/09/2026"))
    }

    func testDayOfAnInstantIsLocal() {
        // 22:30 UTC on the 26th is the 27th in Brussels.
        let late = Date(timeIntervalSince1970: 1_790_461_800)
        XCTAssertEqual(BotKitDay(late, in: brussels).isoDate, "2026-09-27")
        XCTAssertEqual(BotKitDay(late, in: TimeZone(secondsFromGMT: 0)!).isoDate, "2026-09-26")
    }

    func testAddingDaysCrossesMonthsAndYears() {
        XCTAssertEqual(BotKitDay("2026-12-31")?.adding(days: 1).isoDate, "2027-01-01")
        XCTAssertEqual(BotKitDay("2028-03-01")?.adding(days: -1).isoDate, "2028-02-29")
    }

    func testDayCodesAsItsISODate() throws {
        let day = try XCTUnwrap(BotKitDay("2026-09-26"))
        let data = try JSONEncoder().encode([day])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"["2026-09-26"]"#)
        XCTAssertEqual(try JSONDecoder().decode([BotKitDay].self, from: data), [day])
    }

    func testAPeriodFollowsTheWallClock() throws {
        // The clock goes back on 2026-10-25: a 25-hour day.
        let long = try BotKitPeriod.day(XCTUnwrap(BotKitDay("2026-10-25")), in: brussels)
        XCTAssertEqual(long.end.timeIntervalSince(long.start), 25 * 3_600)
        XCTAssertEqual(try long.buckets(.day).count, 1)
        XCTAssertEqual(try long.buckets(.hour).count, 25)
        XCTAssertEqual(try long.buckets(.quarterHour).count, 100)
        XCTAssertEqual(try long.buckets(.total).count, 1)

        let week = try BotKitPeriod.days(7, endingOn: XCTUnwrap(BotKitDay("2026-09-26")), in: brussels)
        XCTAssertEqual(week.first.isoDate, "2026-09-20")
        XCTAssertEqual(try week.buckets(.day).count, 7)
    }

    func testAPeriodRefusesWhatItCannotCover() throws {
        let first = try XCTUnwrap(BotKitDay("2026-09-26"))
        XCTAssertThrowsError(try BotKitPeriod(from: first, through: first.adding(days: -1), in: brussels)) {
            XCTAssertEqual($0 as? BotKitQueryError, .reversedDays)
        }
        XCTAssertThrowsError(try BotKitPeriod(from: first, through: first.adding(days: 4_000), in: brussels)) {
            XCTAssertEqual($0 as? BotKitQueryError, .periodTooLong)
        }
        let quarter = try BotKitPeriod.days(90, endingOn: first, in: brussels)
        XCTAssertThrowsError(try quarter.buckets(.quarterHour)) {
            XCTAssertEqual($0 as? BotKitQueryError, .tooManyBuckets)
        }
    }
}
