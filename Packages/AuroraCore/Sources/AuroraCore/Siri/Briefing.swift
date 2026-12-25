import Foundation

/// Everything the morning briefing can mention. Each part is optional; the briefing
/// leaves out whatever is missing.
public struct Briefing: Sendable {
    public struct Weather: Sendable {
        public var placeName: String
        public var currentC: Double?
        public var condition: WeatherCondition?
        public var highC: Double?
        public var tip: String?

        public init(placeName: String, currentC: Double? = nil, condition: WeatherCondition? = nil, highC: Double? = nil, tip: String? = nil) {
            self.placeName = placeName
            self.currentC = currentC
            self.condition = condition
            self.highC = highC
            self.tip = tip
        }
    }

    public struct ParkPlan: Sendable {
        public var parkName: String
        /// True when the visit is tomorrow, for an evening preview.
        public var isTomorrow: Bool
        public var hours: ParkHours?
        public var earlyEntry: ParkHours?
        public var rain: [RainWindow]
        public var headliners: [Performance]
        public var timeZone: TimeZone
        /// The drive there right now, with traffic, in seconds. Only for today's visit.
        public var drive: TimeInterval?
        /// How busy the park is expected to be.
        public var crowd: CrowdLevel?
        /// Whether it should stay dry while the park is open. False with no `rain` means that
        /// rain is possible, but not likely in any one hour. Nil without a forecast for those
        /// hours.
        public var staysDry: Bool?

        public init(
            parkName: String,
            isTomorrow: Bool = false,
            hours: ParkHours? = nil,
            earlyEntry: ParkHours? = nil,
            rain: [RainWindow] = [],
            headliners: [Performance] = [],
            timeZone: TimeZone,
            drive: TimeInterval? = nil,
            crowd: CrowdLevel? = nil,
            staysDry: Bool? = nil
        ) {
            self.parkName = parkName
            self.isTomorrow = isTomorrow
            self.hours = hours
            self.earlyEntry = earlyEntry
            self.rain = rain
            self.headliners = headliners
            self.timeZone = timeZone
            self.drive = drive
            self.crowd = crowd
            self.staysDry = staysDry
        }
    }

    public var now: Date
    public var timeZone: TimeZone
    public var units: UnitSystem
    public var weather: Weather?
    public var alert: WeatherAlert?
    public var alertTimeZone: TimeZone?
    /// Today's events, in order. Those already over are skipped. Nil when the calendar
    /// is not part of the briefing, so it is not called empty.
    public var events: [AgendaEvent]?
    public var park: ParkPlan?
    public var dinner: AgendaEvent?
    public var countdown: Countdown?
    public var countdownUnit: CountdownUnit
    /// The park that looks best for this evening, on a morning worth mentioning one.
    public var tonight: TonightsPick.Option?

    public init(
        now: Date,
        timeZone: TimeZone,
        units: UnitSystem = .us,
        weather: Weather? = nil,
        alert: WeatherAlert? = nil,
        alertTimeZone: TimeZone? = nil,
        events: [AgendaEvent]? = nil,
        park: ParkPlan? = nil,
        dinner: AgendaEvent? = nil,
        countdown: Countdown? = nil,
        countdownUnit: CountdownUnit = .sleeps,
        tonight: TonightsPick.Option? = nil
    ) {
        self.now = now
        self.timeZone = timeZone
        self.units = units
        self.weather = weather
        self.alert = alert
        self.alertTimeZone = alertTimeZone
        self.events = events
        self.park = park
        self.dinner = dinner
        self.countdown = countdown
        self.countdownUnit = countdownUnit
        self.tonight = tonight
    }

    /// Whether to say which park looks best for the evening: at the weekend, when a family
    /// has the evening free to go, and only with no visit planned already.
    public static func mentionsTonight(on day: LocalDay, hasParkDay: Bool) -> Bool {
        WaitHistory.isWeekend(day) && !hasParkDay
    }
}

extension Briefing.ParkPlan {
    /// The plan for a featured park day: its hours, the rain expected while it is open,
    /// and the parades and evening shows still to come, leaving out those for a
    /// separately ticketed event, such as a holiday party.
    ///
    /// - Parameters:
    ///   - forecast: Hourly weather at the park. Hours already past are ignored.
    ///   - attractions: Today's live data. Show times are only known on the day itself.
    public init(
        featured: FeaturedParkDay,
        schedule: ParkSchedule?,
        forecast: [HourlyWeather],
        attractions: [LiveAttraction],
        now: Date,
        fallbackTimeZone: TimeZone,
        queueTimes: QueueTimesDay? = nil
    ) {
        let day = featured.parkDay.day
        let zone = schedule?.timeZone ?? fallbackTimeZone
        let hours = schedule?.operatingHours(on: day)
        // Without posted hours, cover a typical park day of 9 AM to 10 PM.
        let opens = hours?.opens ?? day.start(in: zone).addingTimeInterval(9 * 3600)
        let closes = hours?.closes ?? day.start(in: zone).addingTimeInterval(22 * 3600)
        let events = schedule?.ticketedEvents(on: day) ?? []
        let shows = featured.isTomorrow
            ? []
            : ShowSchedule.headliners(in: attractions, parkID: featured.parkDay.park.id, on: day, timeZone: zone)
                .filter { $0.time >= now && !ShowSchedule.isTicketed($0, events: events) }
        self.init(
            parkName: featured.parkDay.park.name,
            isTomorrow: featured.isTomorrow,
            hours: hours,
            earlyEntry: schedule?.earlyEntry(on: day),
            rain: RainOutlook.windows(in: forecast, from: max(opens, now), to: closes),
            headliners: shows,
            timeZone: zone,
            crowd: CrowdForecast.estimates(
                parkID: featured.parkDay.park.id,
                schedule: schedule,
                days: [day],
                queueTimes: queueTimes.map { [$0.day: $0] } ?? [:]
            ).first?.level,
            staysDry: RainOutlook.staysDry(in: forecast, from: max(opens, now), to: closes)
        )
    }
}

extension SpokenTime {
    static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    /// "Thursday, November 26"
    public static func date(_ day: LocalDay) -> String {
        "\(weekday(day)), \(monthNames[(day.month - 1) % 12]) \(day.day)"
    }

    /// A day after `today`, as said aloud: "tomorrow", a weekday within the coming week,
    /// or the date beyond it, where a weekday alone would be unclear. Nil for today.
    static func laterDay(_ day: LocalDay, from today: LocalDay) -> String? {
        switch today.days(until: day) {
        case ...0: nil
        case 1: "tomorrow"
        case 2..<7: weekday(day)
        default: date(day)
        }
    }

    /// The day an alert starts or ends, when it is not today. Midnight counts toward the
    /// day it closes, so an alert until midnight tonight is just "until midnight".
    static func alertDay(_ time: Date, today: LocalDay, timeZone: TimeZone) -> String? {
        let day = LocalDay(time, in: timeZone)
        let isMidnight = NightSchedule.minuteOfDay(for: time, in: timeZone) == 0
        return laterDay(isMidnight ? day.adding(days: -1) : day, from: today)
    }
}

extension SpokenAnswers {
    /// The morning briefing, as Siri or the hub reads it aloud.
    public static func briefing(_ briefing: Briefing) -> String {
        let zone = briefing.timeZone
        let today = LocalDay(briefing.now, in: zone)
        let hour = NightSchedule.minuteOfDay(for: briefing.now, in: zone) / 60
        var sentences = ["\(Greeting.text(hour: hour))! It's \(SpokenTime.date(today))."]

        if let weather = briefing.weather {
            sentences.append(weatherSentence(weather, units: briefing.units))
        }
        if let alert = briefing.alert {
            let alertZone = briefing.alertTimeZone ?? zone
            let alertToday = LocalDay(briefing.now, in: alertZone)
            let article = alert.event.first.map { "AEIOUaeiou".contains($0) } == true ? "an" : "a"
            switch alert.timing(at: briefing.now) {
            case .until(let end):
                let day = SpokenTime.alertDay(end, today: alertToday, timeZone: alertZone).map { "\($0) at " } ?? ""
                sentences.append("There's \(article) \(alert.event) until \(day)\(SpokenTime.text(end, in: alertZone)).")
            case .starts(let start):
                let day = SpokenTime.alertDay(start, today: alertToday, timeZone: alertZone).map { "\($0) " } ?? ""
                sentences.append("There's \(article) \(alert.event) starting \(day)at \(SpokenTime.text(start, in: alertZone)).")
            case .ongoing:
                sentences.append("There's \(article) \(alert.event) in effect.")
            }
        }
        if let park = briefing.park {
            sentences.append(parkPlan(park))
        }
        if let events = briefing.events {
            sentences.append(eventsSentence(events, now: briefing.now, timeZone: zone))
        }
        if let dinner = briefing.dinner {
            sentences.append("Dinner tonight is \(EmojiTitle.split(dinner.title).title).")
        }
        if let tonight = briefing.tonight {
            sentences.append(tonightPreview(tonight))
        }
        if let countdown = briefing.countdown {
            let line = Countdowns.sentence(for: countdown, on: today, unit: briefing.countdownUnit)
            sentences.append(line.hasSuffix("!") ? line : line + "!")
        }
        return sentences.joined(separator: " ")
    }

    /// "It's Magic Kingdom day! It's open from 8 AM to 11 PM, with early entry at 7:30 AM.
    /// Rain is likely from 3 PM to 5 PM. Happily Ever After is at 8 PM."
    public static func parkPlan(_ plan: Briefing.ParkPlan) -> String {
        let zone = plan.timeZone
        let name = spokenName(ParkDayFinder.shortName(plan.parkName))
        var parts = [plan.isTomorrow ? "Tomorrow is \(name) day!" : "It's \(name) day!"]
        if let hours = plan.hours {
            var line = "It's open from \(SpokenTime.text(hours.opens, in: zone)) to \(SpokenTime.text(hours.closes, in: zone))"
            if let early = plan.earlyEntry {
                line += ", with early entry at \(SpokenTime.text(early.opens, in: zone))"
            }
            parts.append(line + ".")
        } else {
            parts.append("There are no hours posted yet.")
        }
        if let crowd = plan.crowd {
            parts.append(crowdSentence(crowd))
        }
        if let drive = plan.drive, !plan.isTomorrow {
            parts.append("It's about a \(DriveText.spokenLength(drive)) drive right now.")
        }
        if let rain = plan.rain.first {
            parts.append("Rain is likely from \(SpokenTime.text(rain.start, in: zone)) to \(SpokenTime.text(rain.end, in: zone)).")
        }
        if let shows = showsSentence(plan.headliners, timeZone: zone) {
            parts.append(shows)
        }
        return parts.joined(separator: " ")
    }

    /// What Aurora expects of the crowds, in one short sentence: "Expect a busy day."
    static func crowdSentence(_ level: CrowdLevel) -> String {
        switch level {
        case .veryQuiet: "Crowds should be very light."
        case .quiet: "Crowds should be light."
        case .busy: "Expect a busy day."
        case .veryBusy: "Expect a very busy day."
        }
    }

    /// "Festival of Fantasy Parade is at noon and 3 PM, and Happily Ever After is at 8 PM."
    /// The first two shows of the day, with every time each one plays.
    static func showsSentence(_ performances: [Performance], timeZone: TimeZone) -> String? {
        showsList(ShowSchedule.grouped(performances), limit: 2, timeZone: timeZone).map { $0 + "." }
    }

    /// "A is at 2 PM, B is at 6 PM and 8 PM, and C is at 9 PM", for up to `limit` shows.
    static func showsList(_ shows: [ShowTimes], limit: Int, timeZone: TimeZone) -> String? {
        let clauses = shows.prefix(limit).map { show in
            "\(spokenName(show.name)) is at \(show.times.map { SpokenTime.text($0, in: timeZone) }.joined(separator: " and "))"
        }
        guard let last = clauses.last else { return nil }
        return clauses.count <= 2 ? clauses.joined(separator: ", and ") : clauses.dropLast().joined(separator: ", ") + ", and " + last
    }

    /// Today's parades and fireworks at a park, from now on: "Today at Magic Kingdom,
    /// Disney Festival of Fantasy Parade is at 2 PM, and Happily Ever After is at 9 PM."
    public static func parkShows(parkName: String, lineup: ShowLineup, now: Date, timeZone: TimeZone) -> String {
        let name = spokenName(ParkDayFinder.shortName(parkName))
        guard lineup.hasPostedTimes else {
            return "\(name) hasn't posted today's show times yet."
        }
        guard !lineup.isEmpty else {
            return "There are no parades or fireworks listed at \(name) today."
        }
        let ahead = { (shows: [ShowTimes]) in
            shows.compactMap { show -> ShowTimes? in
                let times = show.times.filter { $0 >= now }
                return times.isEmpty ? nil : ShowTimes(name: show.name, times: times, isTicketedEvent: show.isTicketedEvent)
            }
        }
        let regular = ahead(lineup.regular)
        let ticketed = ahead(lineup.ticketed)
        guard !regular.isEmpty || !ticketed.isEmpty else {
            return "\(name)'s parades and fireworks are over for today."
        }
        var sentences: [String] = []
        if let list = showsList(regular, limit: 3, timeZone: timeZone) {
            sentences.append("Today at \(name), \(list).")
        }
        if let list = showsList(ticketed, limit: 2, timeZone: timeZone) {
            sentences.append(regular.isEmpty
                ? "Tonight at \(name), for a separately ticketed event, \(list)."
                : "For a separately ticketed event, \(list).")
        }
        return sentences.joined(separator: " ")
    }

    static func weatherSentence(_ weather: Briefing.Weather, units: UnitSystem) -> String {
        var line = "In \(weather.placeName)"
        // Rain, snow and storms are nouns: "72 degrees with showers", "expect showers".
        var highJoin = ", with"
        if let current = weather.currentC {
            line += " it's \(WeatherFormat.degrees(celsius: current, in: units)) degrees"
            if let condition = weather.condition, condition != .unknown {
                if condition.isWet {
                    line += " with \(fallingNoun(condition))"
                    highJoin = ", and"
                } else {
                    line += " and \(condition.label.lowercased())"
                }
            }
        } else if let condition = weather.condition, condition != .unknown {
            line += condition.isWet ? ", expect \(fallingNoun(condition))" : " it's \(condition.label.lowercased())"
        } else {
            line += " the weather is unknown"
        }
        if let high = weather.highC {
            line += "\(highJoin) a high of \(WeatherFormat.degrees(celsius: high, in: units))"
        }
        line += "."
        if let tip = weather.tip {
            line += " \(tip)"
        }
        return line
    }

    /// What is falling, said as a noun: "showers", "thunderstorms and hail".
    static func fallingNoun(_ condition: WeatherCondition) -> String {
        condition == .thunderstormWithHail ? "thunderstorms and hail" : condition.label.lowercased()
    }

    static func eventsSentence(_ events: [AgendaEvent], now: Date, timeZone: TimeZone) -> String {
        let ahead = events.filter { $0.isAllDay || $0.end > now }
        guard !ahead.isEmpty else {
            return "There's nothing else on the calendar today."
        }
        let today = LocalDay(now, in: timeZone)
        let shown = ahead.prefix(5).map { event -> String in
            let title = EmojiTitle.split(event.title).title
            if event.isAllDay { return title }
            let span = Agenda.daySpan(of: event, timeZone: timeZone)
            // An event that began on an earlier day is under way, so its end is what counts.
            guard span.first < today else {
                return "\(title) at \(SpokenTime.text(event.start, in: timeZone))"
            }
            return "\(title) until \(SpokenTime.laterDay(span.last, from: today) ?? SpokenTime.text(event.end, in: timeZone))"
        }
        var list = shown.count == 1 ? shown[0] : shown.dropLast().joined(separator: ", ") + " and " + shown.last!
        if ahead.count > shown.count {
            list = shown.joined(separator: ", ") + ", and \(ahead.count - shown.count) more"
        }
        return "On the calendar: \(list)."
    }
}

/// When the hub reads the briefing aloud.
public enum BriefingSchedule {
    /// Whether the briefing should play now: it is switched on, today is a briefing day,
    /// the chosen time has passed by less than an hour, and it has not played today.
    ///
    /// `changedAt` is when the briefing's settings were last changed. A time that had
    /// already passed when it was chosen waits for the next day, so changing the setting
    /// never starts the briefing at once.
    public static func isDue(now: Date, timeZone: TimeZone, settings: BriefingSettings, lastPlayed: LocalDay?, changedAt: Date? = nil) -> Bool {
        guard settings.speaksAloud else { return false }
        let today = LocalDay(now, in: timeZone)
        guard lastPlayed != today else { return false }
        if settings.weekdaysOnly, WaitHistory.isWeekend(today) { return false }
        if let changedAt, LocalDay(changedAt, in: timeZone) == today,
           NightSchedule.minuteOfDay(for: changedAt, in: timeZone) >= settings.minuteOfDay {
            return false
        }
        let minute = NightSchedule.minuteOfDay(for: now, in: timeZone)
        return minute >= settings.minuteOfDay && minute < settings.minuteOfDay + 60
    }
}
