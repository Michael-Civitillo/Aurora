import Foundation

// How busy a park will be on a day. Queue-Times.com's crowd calendar gives a level for
// each day, measured or predicted, and Aurora uses it wherever it has it (see
// QueueTimes.swift). For days and parks Queue-Times doesn't cover, or while it can't be
// reached, Aurora works out its own estimate from the time of year, the day of the week,
// and the park's own schedule: its hours, party nights, and the day's price for skipping
// lines, which parks set from the crowds they expect.

/// How busy a park is expected to be, on Queue-Times' scale.
public enum CrowdLevel: Int, CaseIterable, Comparable, Codable, Sendable {
    case veryQuiet
    case quiet
    case busy
    case veryBusy

    /// The level for a crowd score from 0 to 100, with Queue-Times' boundaries.
    public init(score: Int) {
        switch score {
        case ..<25: self = .veryQuiet
        case ..<50: self = .quiet
        case ..<75: self = .busy
        default: self = .veryBusy
        }
    }

    /// The level for one of Queue-Times' words, such as "Very quiet".
    public init?(queueTimesLabel label: String) {
        let match = Self.allCases.first { $0.label.caseInsensitiveCompare(label.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame }
        guard let match else { return nil }
        self = match
    }

    public static func < (lhs: CrowdLevel, rhs: CrowdLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .veryQuiet: "Very quiet"
        case .quiet: "Quiet"
        case .busy: "Busy"
        case .veryBusy: "Very busy"
        }
    }
}

/// A time of year that fills the parks, or empties them.
public struct CrowdSeason: Hashable, Sendable {
    public let name: String
    /// Points added to a day's crowd score, or taken away when negative.
    public let effect: Int

    public init(name: String, effect: Int) {
        self.name = name
        self.effect = effect
    }
}

/// US holidays, school breaks and quiet spells, as Orlando's parks feel them.
public enum CrowdCalendar {
    public static func season(on day: LocalDay) -> CrowdSeason? {
        let year = day.year
        func date(_ month: Int, _ dayOfMonth: Int) -> LocalDay { LocalDay(year: year, month: month, day: dayOfMonth) }
        func within(_ first: LocalDay, _ last: LocalDay) -> Bool { first <= day && day <= last }

        // Christmas and New Year
        if within(date(12, 26), date(12, 31)) { return CrowdSeason(name: "Christmas to New Year", effect: 45) }
        if day == date(1, 1) { return CrowdSeason(name: "New Year's Day", effect: 30) }
        if within(date(12, 20), date(12, 25)) { return CrowdSeason(name: "Christmas holidays", effect: 25) }
        if within(date(1, 2), date(1, 4)) { return CrowdSeason(name: "New Year holidays", effect: 12) }

        // Thanksgiving: the week before is the busiest part.
        let thanksgiving = nthWeekday(5, ofMonth: 11, year: year, n: 4)
        if within(thanksgiving.adding(days: -5), thanksgiving.adding(days: -1)) {
            return CrowdSeason(name: "Thanksgiving week", effect: 28)
        }
        if day == thanksgiving { return CrowdSeason(name: "Thanksgiving", effect: 25) }
        if within(thanksgiving.adding(days: 1), thanksgiving.adding(days: 2)) {
            return CrowdSeason(name: "Thanksgiving weekend", effect: 10)
        }

        // Spring: Easter week, then the weeks of spring break around it.
        let easter = easterSunday(year: year)
        if within(easter.adding(days: -7), easter.adding(days: 1)) { return CrowdSeason(name: "Easter week", effect: 30) }
        if within(date(3, 7), date(4, 21)) { return CrowdSeason(name: "Spring break", effect: 15) }

        // Long weekends and school holidays
        let mlk = nthWeekday(2, ofMonth: 1, year: year, n: 3)
        if within(mlk.adding(days: -2), mlk) { return CrowdSeason(name: "Martin Luther King Jr. weekend", effect: 15) }
        let presidents = nthWeekday(2, ofMonth: 2, year: year, n: 3)
        if within(presidents.adding(days: -2), presidents.adding(days: 6)) {
            return CrowdSeason(name: "Presidents' Day week", effect: 20)
        }
        let memorial = lastWeekday(2, ofMonth: 5, year: year)
        if within(memorial.adding(days: -2), memorial) { return CrowdSeason(name: "Memorial Day weekend", effect: 15) }
        if within(date(7, 3), date(7, 5)) { return CrowdSeason(name: "Fourth of July", effect: 25) }
        if within(date(6, 7), date(8, 10)) { return CrowdSeason(name: "Summer break", effect: 10) }
        let labor = nthWeekday(2, ofMonth: 9, year: year, n: 1)
        if within(labor.adding(days: -2), labor) { return CrowdSeason(name: "Labor Day weekend", effect: 10) }
        let columbus = nthWeekday(2, ofMonth: 10, year: year, n: 2)
        if within(columbus.adding(days: -2), columbus) { return CrowdSeason(name: "Columbus Day weekend", effect: 12) }

        // The quiet spells, while children are in school
        if within(date(8, 18), date(9, 30)) { return CrowdSeason(name: "Back-to-school lull", effect: -10) }
        if within(date(12, 1), date(12, 19)) { return CrowdSeason(name: "Early December lull", effect: -8) }
        if within(date(1, 5), date(1, 31)) { return CrowdSeason(name: "January lull", effect: -5) }
        return nil
    }

    /// The `n`th given weekday of a month, where 1 is Sunday and 7 is Saturday.
    static func nthWeekday(_ weekday: Int, ofMonth month: Int, year: Int, n: Int) -> LocalDay {
        let first = LocalDay(year: year, month: month, day: 1)
        let offset = (weekday - first.weekday + 7) % 7
        return first.adding(days: offset + (n - 1) * 7)
    }

    /// The last given weekday of a month, where 1 is Sunday and 7 is Saturday.
    static func lastWeekday(_ weekday: Int, ofMonth month: Int, year: Int) -> LocalDay {
        let nextMonth = month == 12 ? LocalDay(year: year + 1, month: 1, day: 1) : LocalDay(year: year, month: month + 1, day: 1)
        let last = nextMonth.adding(days: -1)
        let offset = (last.weekday - weekday + 7) % 7
        return last.adding(days: -offset)
    }

    /// Easter Sunday in the Gregorian calendar.
    static func easterSunday(year: Int) -> LocalDay {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let dayOfMonth = (h + l - 7 * m + 114) % 31 + 1
        return LocalDay(year: year, month: month, day: dayOfMonth)
    }
}

/// How busy one park should be on one day, and where that comes from.
public struct CrowdEstimate: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        /// Queue-Times.com's crowd calendar: a prediction, or a day it has measured.
        case queueTimes(isForecast: Bool)
        /// Aurora's own estimate, for days Queue-Times doesn't cover.
        case aurora
    }

    public let parkID: String
    public let day: LocalDay
    /// From 0 for the quietest days to 100 for the busiest. From Queue-Times, it is its
    /// crowd level in percent.
    public let score: Int
    public let level: CrowdLevel
    /// For Aurora's own estimates, why, the most telling first: "Thanksgiving week",
    /// "Party night: the park closes early". Queue-Times gives no reasons.
    public let reasons: [String]
    /// True when Aurora's estimate drew on the park's published hours or prices, not only
    /// the time of year. Always true for Queue-Times' levels.
    public let usesSchedule: Bool
    public let source: Source

    public init(parkID: String, day: LocalDay, score: Int, reasons: [String], usesSchedule: Bool, source: Source = .aurora, level: CrowdLevel? = nil) {
        self.parkID = parkID
        self.day = day
        self.score = min(max(score, 0), 100)
        self.level = level ?? CrowdLevel(score: self.score)
        self.reasons = reasons
        self.usesSchedule = usesSchedule
        self.source = source
    }

    /// A day from Queue-Times' calendar. Its own word for the day sets the level, so
    /// Aurora always agrees with the site.
    public init(parkID: String, queueTimes day: QueueTimesDay) {
        self.init(
            parkID: parkID,
            day: day.day,
            score: day.percent,
            reasons: [],
            usesSchedule: true,
            source: .queueTimes(isForecast: day.isForecast),
            level: day.label.flatMap(CrowdLevel.init(queueTimesLabel:))
        )
    }

    public var isFromQueueTimes: Bool {
        if case .queueTimes = source { return true }
        return false
    }
}

public enum CrowdForecast {
    /// A plain weekday at an ordinary time of year.
    static let baseScore = 35

    /// Points for each day of the week, from Sunday (1) to Saturday (7). Locals and
    /// weekend trips make Saturdays the busiest.
    static let weekdayEffects = [1: 2, 2: 1, 3: -2, 4: -3, 5: -2, 6: 3, 7: 5]

    /// A park's crowds on each of `days`: Queue-Times' level where its calendar has the
    /// day, and Aurora's own estimate otherwise. For the estimate, the park's hours, party
    /// nights and pass prices are compared with its own other days.
    public static func estimates(
        parkID: String,
        schedule: ParkSchedule?,
        days: [LocalDay],
        queueTimes: [LocalDay: QueueTimesDay] = [:]
    ) -> [CrowdEstimate] {
        let context = ScheduleContext(schedule)
        return days.map { day in
            if let measured = queueTimes[day] {
                return CrowdEstimate(parkID: parkID, queueTimes: measured)
            }
            return estimate(parkID: parkID, day: day, schedule: schedule, context: context)
        }
    }

    /// The parks' crowds on one day taken together, as the level of their average score.
    public static func overall(_ estimates: [CrowdEstimate]) -> CrowdLevel? {
        guard !estimates.isEmpty else { return nil }
        let total = estimates.reduce(0) { $0 + $1.score }
        return CrowdLevel(score: Int((Double(total) / Double(estimates.count)).rounded()))
    }

    private static func estimate(parkID: String, day: LocalDay, schedule: ParkSchedule?, context: ScheduleContext) -> CrowdEstimate {
        var score = baseScore
        var reasons: [(text: String, weight: Int)] = []

        if let season = CrowdCalendar.season(on: day) {
            score += season.effect
            reasons.append((season.name, abs(season.effect)))
        }
        let weekdayEffect = weekdayEffects[day.weekday] ?? 0
        score += weekdayEffect
        if weekdayEffect >= 3 {
            reasons.append((day.weekdayName, weekdayEffect))
        }

        var usesSchedule = false
        if let schedule, let hours = schedule.operatingHours(on: day) {
            usesSchedule = true
            // A separately ticketed party after an early close keeps day guests away. An
            // after-hours event at a park that closes at its usual time changes little.
            let hasEventAfterClose = Self.hasEventAfterClose(hours, schedule)
            let closesEarly = context.usualClosing.map { hourOfDay(hours.closes, on: day, schedule) <= $0 - 1.5 } ?? false
            if hasEventAfterClose, closesEarly {
                score -= 15
                reasons.append(("Party night: the park closes early", 15))
            } else if let usual = context.usualHours {
                let length = hours.closes.timeIntervalSince(hours.opens) / 3600
                if length >= usual + 1.5 {
                    score += 6
                    reasons.append(("Longer hours than usual", 6))
                } else if length <= usual - 1.5 {
                    score -= 6
                    reasons.append(("Shorter hours than usual", 6))
                }
            }
            if let price = hours.passPrice, let effect = context.priceEffect(price.minorUnits), abs(effect) >= 4 {
                score += effect
                reasons.append(("\(price.name) costs \(effect > 0 ? "more" : "less") than usual", abs(effect)))
            } else if let price = hours.passPrice, let effect = context.priceEffect(price.minorUnits) {
                score += effect
            }
        }

        let ordered = reasons.enumerated()
            .sorted { $0.element.weight != $1.element.weight ? $0.element.weight > $1.element.weight : $0.offset < $1.offset }
            .map(\.element.text)
        return CrowdEstimate(parkID: parkID, day: day, score: score, reasons: ordered, usesSchedule: usesSchedule)
    }

    /// Hours from the start of the park's day to `date`, past 24 after midnight.
    private static func hourOfDay(_ date: Date, on day: LocalDay, _ schedule: ParkSchedule) -> Double {
        date.timeIntervalSince(day.start(in: schedule.timeZone)) / 3600
    }

    /// Whether a separately ticketed event, such as a party, starts once the day's regular
    /// hours end.
    private static func hasEventAfterClose(_ hours: ParkHours, _ schedule: ParkSchedule) -> Bool {
        schedule.ticketedEvents(on: hours.day).contains { $0.opens >= hours.closes.addingTimeInterval(-60) }
    }

    /// What is ordinary for one park, from its published days.
    private struct ScheduleContext {
        /// The park's usual length of day, in hours.
        let usualHours: Double?
        /// When the park usually closes, in hours from the start of its day.
        let usualClosing: Double?
        let medianPrice: Double?
        let priceSpan: Double

        init(_ schedule: ParkSchedule?) {
            let operating = schedule?.entries.filter { $0.kind == .operating } ?? []
            // Party nights are left out of the usual hours, so a season with more party
            // nights than not still shows them as closing early. With too few other days,
            // every day counts.
            let regular = schedule.map { schedule in
                operating.filter { !CrowdForecast.hasEventAfterClose($0, schedule) }
            } ?? []
            let basis = regular.count >= 3 ? regular : operating
            usualHours = Self.median(basis.map { $0.closes.timeIntervalSince($0.opens) / 3600 })
            usualClosing = schedule.flatMap { schedule in
                Self.median(basis.map { CrowdForecast.hourOfDay($0.closes, on: $0.day, schedule) })
            }
            let prices = operating.compactMap { $0.passPrice.map { Double($0.minorUnits) } }
            // A handful of prices is too few to say what is usual.
            medianPrice = prices.count >= 5 ? Self.median(prices) : nil
            priceSpan = max((prices.max() ?? 0) - (prices.min() ?? 0), 400)
        }

        /// Up to 10 points either way, by how far a day's price is from the park's usual.
        func priceEffect(_ minorUnits: Int) -> Int? {
            guard let medianPrice else { return nil }
            let effect = ((Double(minorUnits) - medianPrice) / priceSpan * 16).rounded()
            return Int(min(max(effect, -10), 10))
        }

        static func median(_ values: [Double]) -> Double? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        }
    }
}

extension LocalDay {
    /// "Saturday"
    var weekdayName: String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][(weekday - 1 + 7) % 7]
    }
}
