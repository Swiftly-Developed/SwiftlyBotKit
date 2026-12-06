import Foundation

/// A calendar date, without a time or a zone.
public struct BotKitDay: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Parses `yyyy-MM-dd`. `nil` for a date that does not exist or lies
    /// outside the years 1970 to 9999.
    public init?(_ isoDate: String) {
        guard let parsed = BotExportDay(isoDate) else { return nil }
        year = parsed.year
        month = parsed.month
        day = parsed.day
    }

    /// The local date of `date` in `timeZone`.
    public init(_ date: Date, in timeZone: TimeZone) {
        self.init(PageViewDay(date, in: timeZone))
    }

    private init(_ stored: PageViewDay) {
        let parsed = BotExportDay(stored.isoDate) ?? BotExportDay("1970-01-01")!
        year = parsed.year
        month = parsed.month
        day = parsed.day
    }

    /// `yyyy-MM-dd`.
    public var isoDate: String { exportDay.string }

    public var description: String { isoDate }

    /// The date `days` later, or earlier for a negative number.
    public func adding(days: Int) -> BotKitDay {
        let utc = TimeZone(secondsFromGMT: 0)!
        guard let start = exportDay.start(in: BotDateRange.calendar(in: utc)) else { return self }
        let stored = PageViewDay(start, in: utc)
        return BotKitDay(PageViewDay(daysSince1970: stored.daysSince1970 + Int32(days)))
    }

    var exportDay: BotExportDay { BotExportDay(String(format: "%04d-%02d-%02d", year, month, day))! }

    public static func < (lhs: BotKitDay, rhs: BotKitDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let day = BotKitDay(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(raw) is not a yyyy-MM-dd date")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoDate)
    }
}

/// Whole calendar days in a time zone: what a ``BotKitQueries`` query covers.
///
/// A day runs from its local midnight to the next, so it is 23 or 25 hours
/// long when the clock changes.
public struct BotKitPeriod: Sendable, Equatable, Codable {
    /// The longest period, in days.
    public static let maximumDays = BotExportOptions.maximumCustomDays

    public let first: BotKitDay
    /// Included.
    public let last: BotKitDay
    public let timeZone: TimeZone
    /// The first instant of ``first``.
    public let start: Date
    /// The first instant after ``last``.
    public let end: Date

    /// `first` to `last`, both included, in `timeZone`.
    ///
    /// - Throws: ``BotKitQueryError/reversedDays`` or
    ///   ``BotKitQueryError/periodTooLong``.
    public init(from first: BotKitDay, through last: BotKitDay, in timeZone: TimeZone) throws {
        guard first <= last else { throw BotKitQueryError.reversedDays }
        let calendar = BotExportOptions.isoCalendar(in: timeZone)
        guard let start = first.exportDay.start(in: calendar),
              let lastStart = last.exportDay.start(in: calendar),
              let dayAfter = calendar.date(byAdding: .day, value: 1, to: lastStart),
              (calendar.dateComponents([.day], from: start, to: lastStart).day ?? 0) < Self.maximumDays
        else { throw BotKitQueryError.periodTooLong }
        self.first = first
        self.last = last
        self.timeZone = timeZone
        self.start = start
        self.end = calendar.startOfDay(for: dayAfter)
    }

    /// One day.
    public static func day(_ day: BotKitDay, in timeZone: TimeZone) throws -> BotKitPeriod {
        try BotKitPeriod(from: day, through: day, in: timeZone)
    }

    /// The `count` days that end with `last`: `days(7, endingOn: yesterday, in: zone)`.
    public static func days(_ count: Int, endingOn last: BotKitDay, in timeZone: TimeZone) throws -> BotKitPeriod {
        try BotKitPeriod(from: last.adding(days: 1 - max(1, count)), through: last, in: timeZone)
    }

    /// How finely a series is cut in time.
    public enum Granularity: String, Sendable, Codable, CaseIterable {
        /// A quarter of an hour, the finest page views are stored in.
        case quarterHour
        case hour
        /// A calendar day in the period's time zone.
        case day
        /// The whole period as one bucket.
        case total
    }

    /// The most buckets one query is cut into.
    public static let maximumBuckets = 3_660

    /// The period's buckets, oldest first.
    func buckets(_ granularity: Granularity) throws -> [BotExportPlan.Period] {
        let step: TimeInterval
        switch granularity {
        case .total, .day:
            return BotExportOptions.periods(
                detail: granularity == .day ? .day : .total, start: start, end: end,
                calendar: BotExportOptions.isoCalendar(in: timeZone)
            )
        case .hour: step = 3_600
        case .quarterHour: step = 900
        }
        guard end.timeIntervalSince(start) / step <= Double(Self.maximumBuckets) else {
            throw BotKitQueryError.tooManyBuckets
        }
        var buckets: [BotExportPlan.Period] = []
        var cursor = start
        while cursor < end {
            let next = min(cursor.addingTimeInterval(step), end)
            buckets.append(.init(label: "", start: cursor, end: next))
            cursor = next
        }
        return buckets
    }
}

/// Why a ``BotKitQueries`` query could not run.
public enum BotKitQueryError: Error, Equatable, Sendable {
    /// The database is not an SQL database. The queries need PostgreSQL.
    case notSQLDatabase
    /// The period's first day is after its last.
    case reversedDays
    /// The period is longer than ``BotKitPeriod/maximumDays`` days.
    case periodTooLong
    /// The period has more than ``BotKitPeriod/maximumBuckets`` hours or
    /// quarter-hours. Ask for a shorter period or a coarser granularity.
    case tooManyBuckets
}
