import Foundation

/// Gregorian calendar arithmetic that needs no `Calendar` and no time zone.
enum Gregorian {
    /// Days since 1970-01-01 for a civil date.
    static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let monthFromMarch = (month + 9) % 12
        let dayOfYear = (153 * monthFromMarch + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The civil date that is `days` after 1970-01-01.
    static func civilFromDays(_ days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthFromMarch = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1
        let month = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }
}

/// A calendar date with no time of day and no time zone, such as 2026-11-26.
///
/// Feeds describe park days and forecast days this way, and the agenda groups events by it.
public struct LocalDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day on which `date` falls for someone in `timeZone`.
    public init(_ date: Date, in timeZone: TimeZone) {
        let localSeconds = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        self.init(daysSinceEpoch: Int((localSeconds / 86_400).rounded(.down)))
    }

    public init(daysSinceEpoch: Int) {
        let civil = Gregorian.civilFromDays(daysSinceEpoch)
        self.init(year: civil.year, month: civil.month, day: civil.day)
    }

    /// Parses `YYYY-MM-DD`. Returns nil for anything else.
    public init?(iso string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    public var daysSinceEpoch: Int {
        Gregorian.daysFromCivil(year: year, month: month, day: day)
    }

    /// `YYYY-MM-DD`.
    public var description: String {
        func pad(_ value: Int, _ width: Int) -> String {
            let text = String(value)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    /// 1 is Sunday and 7 is Saturday, the same numbering `Calendar` uses.
    public var weekday: Int {
        let remainder = ((daysSinceEpoch % 7) + 7) % 7   // 1970-01-01 was a Thursday
        return (remainder + 4) % 7 + 1
    }

    public func adding(days: Int) -> LocalDay {
        LocalDay(daysSinceEpoch: daysSinceEpoch + days)
    }

    /// Whole days from this day to `other`. Negative when `other` is earlier.
    public func days(until other: LocalDay) -> Int {
        other.daysSinceEpoch - daysSinceEpoch
    }

    /// The first day of this day's month.
    public var firstOfMonth: LocalDay {
        LocalDay(year: year, month: month, day: 1)
    }

    /// The first day of the month `months` away from this day's month.
    public func firstOfMonth(adding months: Int) -> LocalDay {
        let index = year * 12 + (month - 1) + months
        let newYear = Int((Double(index) / 12).rounded(.down))
        return LocalDay(year: newYear, month: index - newYear * 12 + 1, day: 1)
    }

    public var daysInMonth: Int {
        firstOfMonth.days(until: firstOfMonth(adding: 1))
    }

    /// The instant this day starts for someone in `timeZone`.
    public func start(in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: year, month: month, day: day)
        return calendar.date(from: components)
            ?? Date(timeIntervalSince1970: Double(daysSinceEpoch * 86_400 - timeZone.secondsFromGMT()))
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

extension LocalDay: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = LocalDay(iso: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected YYYY-MM-DD, found \(text)")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
