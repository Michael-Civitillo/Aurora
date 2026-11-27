import Foundation

/// Typical waits learned by watching the feed: for every ride, the average posted wait
/// for each hour of the day, kept apart for weekdays and weekends.
///
/// Only running totals are kept, so the history stays small (a few hundred kilobytes
/// for a whole resort) however long the hub runs.
public struct WaitHistory: Hashable, Codable, Sendable {
    public struct Cell: Hashable, Codable, Sendable {
        public var count: Int
        public var total: Int

        public init(count: Int = 0, total: Int = 0) {
            self.count = count
            self.total = total
        }

        public var average: Int? {
            count > 0 ? Int((Double(total) / Double(count)).rounded()) : nil
        }
    }

    /// One ride's totals, 24 hours for weekdays and 24 for weekends.
    public struct RideRecord: Hashable, Codable, Sendable {
        public var weekday: [Cell]
        public var weekend: [Cell]

        public init() {
            weekday = Array(repeating: Cell(), count: 24)
            weekend = Array(repeating: Cell(), count: 24)
        }
    }

    /// Totals by ride identifier.
    public var rides: [String: RideRecord]
    /// The quarter hour most recently recorded, counted from 1970, so a sample is taken
    /// at most once every fifteen minutes.
    public var lastQuarterHour: Int?
    /// Days on which anything was recorded.
    public var days: Set<LocalDay>

    public init() {
        rides = [:]
        lastQuarterHour = nil
        days = []
    }

    public var dayCount: Int {
        days.count
    }

    public static func isWeekend(_ day: LocalDay) -> Bool {
        day.weekday == 1 || day.weekday == 7
    }

    /// Adds the posted waits of running rides, once per quarter hour. Returns whether
    /// anything was added.
    @discardableResult
    public mutating func record(_ attractions: [LiveAttraction], at now: Date, timeZone: TimeZone) -> Bool {
        let quarterHour = Int((now.timeIntervalSince1970 / 900).rounded(.down))
        if let lastQuarterHour, quarterHour <= lastQuarterHour { return false }
        let day = LocalDay(now, in: timeZone)
        let hour = NightSchedule.minuteOfDay(for: now, in: timeZone) / 60
        let weekend = Self.isWeekend(day)
        var added = false
        for attraction in attractions {
            guard let wait = attraction.currentWait else { continue }
            var record = rides[attraction.id] ?? RideRecord()
            if weekend {
                record.weekend[hour].count += 1
                record.weekend[hour].total += wait
            } else {
                record.weekday[hour].count += 1
                record.weekday[hour].total += wait
            }
            rides[attraction.id] = record
            added = true
        }
        if added {
            lastQuarterHour = quarterHour
            days.insert(day)
        }
        return added
    }

    /// The usual wait for each hour of `day`, for hours seen at least `minimumSamples`
    /// times on the same kind of day (weekday or weekend). Shaped like the feed's own
    /// predictions, so the same best-time logic works on both.
    public func typicalWaits(rideID: String, on day: LocalDay, timeZone: TimeZone, minimumSamples: Int = 3) -> [WaitForecastPoint] {
        guard let record = rides[rideID] else { return [] }
        let cells = Self.isWeekend(day) ? record.weekend : record.weekday
        let start = day.start(in: timeZone)
        return cells.enumerated().compactMap { hour, cell in
            guard cell.count >= max(1, minimumSamples), let average = cell.average else { return nil }
            return WaitForecastPoint(time: start.addingTimeInterval(Double(hour) * 3600), waitMinutes: average)
        }
    }

    /// Forgets rides that are no longer in any followed park.
    public mutating func keepOnly(rideIDs: Set<String>) {
        rides = rides.filter { rideIDs.contains($0.key) }
    }
}
