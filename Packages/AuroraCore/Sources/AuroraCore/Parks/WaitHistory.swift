import Foundation

/// Typical waits learned by watching the feed: for every ride, the average posted wait
/// for each hour of the day, kept apart for weekdays and weekends.
///
/// Only running totals are kept, so the history stays small (about a kilobyte a ride)
/// however long the hub runs. Rides in parks the family stops following are kept, so
/// following a park again picks up where it left off.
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
        record([(attractions, timeZone)], at: now)
    }

    /// Adds every destination's waits in one sample, each by its own clock, so a family
    /// following resorts in different time zones still gets one sample per quarter hour.
    @discardableResult
    public mutating func record(_ destinations: [DestinationLive], at now: Date) -> Bool {
        record(destinations.map { ($0.attractions, $0.timeZone) }, at: now)
    }

    private mutating func record(_ groups: [(attractions: [LiveAttraction], timeZone: TimeZone)], at now: Date) -> Bool {
        let quarterHour = Int((now.timeIntervalSince1970 / 900).rounded(.down))
        // A last one still to come is from a clock that ran ahead. Waiting for it to come round
        // could take a year, so only this same quarter hour counts as done.
        if quarterHour == lastQuarterHour { return false }
        var added = false
        for group in groups {
            let day = LocalDay(now, in: group.timeZone)
            let hour = NightSchedule.minuteOfDay(for: now, in: group.timeZone) / 60
            let weekend = Self.isWeekend(day)
            var addedHere = false
            for attraction in group.attractions {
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
                addedHere = true
            }
            if addedHere {
                days.insert(day)
                added = true
            }
        }
        if added {
            lastQuarterHour = quarterHour
        }
        return added
    }

    /// The usual wait for each hour of `day`, for hours seen at least `minimumSamples`
    /// times on the same kind of day (weekday or weekend). Shaped like the feed's own
    /// predictions, so the same best-time logic works on both.
    public func typicalWaits(rideID: String, on day: LocalDay, timeZone: TimeZone, minimumSamples: Int = 3) -> [WaitForecastPoint] {
        guard let record = rides[rideID] else { return [] }
        let cells = Self.isWeekend(day) ? record.weekend : record.weekday
        // Hours are read off the clock, so a day when the clocks change still gets each
        // hour at its own time. An hour the clocks skip that day is left out.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return cells.enumerated().compactMap { hour, cell in
            guard cell.count >= max(1, minimumSamples), let average = cell.average,
                  let time = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour)),
                  calendar.component(.hour, from: time) == hour
            else { return nil }
            return WaitForecastPoint(time: time, waitMinutes: average)
        }
    }

    /// Three weeks of made-up waits for every ride with a line, for demo mode and
    /// previews. Each ride is quiet at opening, busiest in the early afternoon, quiet
    /// again late at night, and a little busier at weekends. The same rides always get
    /// the same sample, so screenshots stay steady.
    public static func sample(for attractions: [LiveAttraction], today: LocalDay) -> WaitHistory {
        var history = WaitHistory()
        // Busyness by hour from 8 AM to 11 PM, as a share of the ride's peak wait.
        let shape: [Int: Double] = [
            8: 0.30, 9: 0.55, 10: 0.80, 11: 0.92, 12: 1.00, 13: 1.00, 14: 0.95, 15: 0.90,
            16: 0.80, 17: 0.70, 18: 0.62, 19: 0.55, 20: 0.45, 21: 0.35, 22: 0.25,
        ]
        for attraction in attractions where attraction.kind == .ride || attraction.hasStandbyQueue {
            // Rides differ a little in size and shape, so the sample does not look stamped out.
            let seed = attraction.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
            let lean = Double(seed % 7 - 3) * 0.02
            let peak = Double(attraction.currentWait.map { max($0, 15) } ?? 20 + seed % 8 * 10) * 1.15
            var record = RideRecord()
            for (hour, share) in shape {
                let skew = 1 + lean * Double(hour - 14)
                let weekday = Int((peak * share * skew / 5).rounded() * 5)
                let weekend = Int((peak * share * skew * 1.2 / 5).rounded() * 5)
                record.weekday[hour] = Cell(count: 60, total: max(weekday, 5) * 60)
                record.weekend[hour] = Cell(count: 24, total: max(weekend, 5) * 24)
            }
            history.rides[attraction.id] = record
        }
        history.days = Set((1...21).map { today.adding(days: -$0) })
        return history
    }
}
