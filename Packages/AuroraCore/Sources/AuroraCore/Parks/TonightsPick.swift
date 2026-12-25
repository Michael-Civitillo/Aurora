import Foundation

// "Should we go to a park tonight?" Aurora answers with one park: the one whose evening
// comes out best.
//
// Everything is weighed in the same unit, minutes, so the answer can be explained. An
// evening starts as the time the family would have inside the park. The time they would
// spend in line, in the rain and driving home comes off it, and a night show they can
// still make adds half an hour. The park with the most left over is the pick.

/// What Aurora knows about one park this evening.
public struct ParkEvening: Hashable, Sendable {
    public var park: FollowedPark
    /// The park's regular hours today, or nil when it posts none. On a party night they
    /// end when day guests must leave.
    public var hours: ParkHours?
    /// The average posted wait across the park's rides right now.
    public var averageWait: Int?
    /// How busy the park should be today.
    public var crowd: CrowdLevel?
    /// The drive there right now, with traffic, in seconds.
    public var drive: TimeInterval?
    /// How far the park is from home as the crow flies, in meters, which tells a park down
    /// the road from one a flight away when there is no drive to go by.
    public var distance: Double?
    /// The hours ahead at the park, or nil without a forecast.
    public var forecast: [HourlyWeather]?
    /// Today's parades, fireworks and evening shows that need no separate ticket.
    public var shows: [ShowTimes]
    /// How many of the family's starred rides there are running.
    public var starredRidesOpen: Int
    public var timeZone: TimeZone

    public init(
        park: FollowedPark,
        hours: ParkHours?,
        averageWait: Int? = nil,
        crowd: CrowdLevel? = nil,
        drive: TimeInterval? = nil,
        distance: Double? = nil,
        forecast: [HourlyWeather]? = nil,
        shows: [ShowTimes] = [],
        starredRidesOpen: Int = 0,
        timeZone: TimeZone
    ) {
        self.park = park
        self.hours = hours
        self.averageWait = averageWait
        self.crowd = crowd
        self.drive = drive
        self.distance = distance
        self.forecast = forecast
        self.shows = shows
        self.starredRidesOpen = starredRidesOpen
        self.timeZone = timeZone
    }
}

extension ParkEvening {
    /// A park's evening from what the feeds say now, the same way for the board, for Siri
    /// and for the terminal.
    ///
    /// - Parameters:
    ///   - attractions: The live data for the park's resort, with the show times already
    ///     played put back (see `ShowtimeLog`).
    ///   - queueTimes: Queue-Times' crowd calendar for the park. Aurora's own estimate
    ///     stands in for a day it doesn't have.
    ///   - starred: The family's starred rides, at any park.
    public init(
        park: FollowedPark,
        schedule: ParkSchedule?,
        attractions: [LiveAttraction],
        queueTimes: [LocalDay: QueueTimesDay] = [:],
        drive: TimeInterval? = nil,
        distance: Double? = nil,
        forecast: [HourlyWeather]? = nil,
        starred: Set<String> = [],
        now: Date,
        fallbackTimeZone: TimeZone
    ) {
        let zone = schedule?.timeZone ?? fallbackTimeZone
        let hours = schedule?.currentOperatingHours(at: now)
        let day = hours?.day ?? LocalDay(now, in: zone)
        let lineup = ShowSchedule.lineup(
            in: attractions,
            parkID: park.id,
            on: day,
            timeZone: zone,
            ticketedEvents: schedule?.ticketedEvents(on: day) ?? [],
            opens: hours?.opens,
            now: now
        )
        let crowd = CrowdForecast.estimates(parkID: park.id, schedule: schedule, days: [day], queueTimes: queueTimes).first
        self.init(
            park: park,
            hours: hours,
            averageWait: ParkBoard.pulse(for: park.id, in: attractions).averageWait,
            crowd: crowd?.level,
            drive: drive,
            distance: distance,
            forecast: forecast,
            shows: lineup.regular,
            starredRidesOpen: attractions.filter { $0.parkID == park.id && $0.status == .operating && starred.contains($0.id) }.count,
            timeZone: zone
        )
    }
}

/// The parks worth going to this evening, best first.
public struct TonightsPick: Hashable, Sendable {
    /// One park's evening, for a family that sets off in time.
    public struct Option: Identifiable, Hashable, Sendable {
        public var park: FollowedPark
        public var closes: Date
        /// The average posted wait now. Nil in the morning, when the waits say little
        /// about the evening.
        public var averageWait: Int?
        public var crowd: CrowdLevel?
        public var drive: TimeInterval?
        /// When rain is likely while they would be there. Nil without a forecast.
        public var rain: [RainWindow]?
        /// The night show to go for, when there is one they can still make.
        public var show: Performance?
        /// When to be at the park, with time to walk in before the show, or before the
        /// last two hours.
        public var arriveBy: Date
        public var timeZone: TimeZone
        /// What the evening comes to, in minutes. The most wins.
        public var score: Int

        public var id: String { park.id }

        /// When to leave home, rounded down to five minutes, as a drive is never known to
        /// the minute. Nil while the drive isn't known.
        public var leaveBy: Date? {
            drive.map { drive in
                let exact = arriveBy.addingTimeInterval(-drive).timeIntervalSince1970
                return Date(timeIntervalSince1970: (exact / 300).rounded(.down) * 300)
            }
        }

        public init(
            park: FollowedPark,
            closes: Date,
            averageWait: Int? = nil,
            crowd: CrowdLevel? = nil,
            drive: TimeInterval? = nil,
            rain: [RainWindow]? = nil,
            show: Performance? = nil,
            arriveBy: Date,
            timeZone: TimeZone,
            score: Int
        ) {
            self.park = park
            self.closes = closes
            self.averageWait = averageWait
            self.crowd = crowd
            self.drive = drive
            self.rain = rain
            self.show = show
            self.arriveBy = arriveBy
            self.timeZone = timeZone
            self.score = score
        }
    }

    /// Something the pick has over every other park tonight.
    public enum Strength: Hashable, Sendable, CaseIterable {
        case shortestLines
        case lightestCrowd
        case shortestDrive
        case onlyShow
        case driest
        case openLatest
    }

    /// Why a park isn't worth going to tonight.
    public enum Drawback: Hashable, Sendable {
        /// It posts no hours for today.
        case noHours
        /// It closes, or closes to day guests, before the family could have two hours there.
        case closesTooSoon(Date)
        /// The drive is longer than two hours.
        case tooFar(TimeInterval)
        /// Aurora knows no drive there, and it is far off or on another clock.
        case noDrive
    }

    /// A park left out tonight, and why.
    public struct PassedOver: Identifiable, Hashable, Sendable {
        public var park: FollowedPark
        public var drawback: Drawback
        public var timeZone: TimeZone

        public var id: String { park.id }

        public init(park: FollowedPark, drawback: Drawback, timeZone: TimeZone) {
            self.park = park
            self.drawback = drawback
            self.timeZone = timeZone
        }
    }

    /// Every park worth going to, best first. Empty once it is too late for all of them.
    public var options: [Option]
    /// What the first option has over all the others, the most telling first.
    public var strengths: [Strength]
    public var passedOver: [PassedOver]

    public init(options: [Option], strengths: [Strength] = [], passedOver: [PassedOver] = []) {
        self.options = options
        self.strengths = strengths
        self.passedOver = passedOver
    }

    public var best: Option? {
        options.first
    }

    // MARK: What the evening is worth

    /// The evening starts at 5 PM. Someone who could be there sooner still counts from then.
    static let eveningStartMinute = 17 * 60
    /// From 2 PM the posted waits say something about the evening, and the board starts asking.
    static let afternoonMinute = 14 * 60
    /// To park, walk in and find a spot: from the car to inside the park.
    public static let walkIn: TimeInterval = 45 * 60
    /// An evening shorter than this isn't worth the drive, unless there is a show to make.
    public static let shortestVisit: TimeInterval = 2 * 3600
    /// Beyond four hours, more time there makes an evening no better.
    static let longestVisit: TimeInterval = 4 * 3600
    /// Farther than this is a trip, not an evening.
    static let longestDrive: TimeInterval = 2 * 3600
    /// With no drive to go by, a park beyond this many meters, about 95 miles, is too far.
    static let farthestWithNoDrive = 150_000.0
    /// How many lines a family stands in of an evening.
    static let ridesPerEvening = 3
    /// What a night show, and each starred ride that is running, adds in minutes.
    static let showWorth = 30.0
    static let starredRideWorth = 10.0
    static let countedStarredRides = 3

    /// Whether to put the pick on the board: from the middle of the afternoon.
    public static func isTimeToAsk(at now: Date, in timeZone: TimeZone) -> Bool {
        NightSchedule.minuteOfDay(for: now, in: timeZone) >= afternoonMinute
    }

    /// Weighs up the family's parks for this evening. Parks that come out even keep the
    /// family's own order.
    ///
    /// A park whose drive isn't known, as while the drives are still coming in, counts as
    /// far away as the farthest that is, so it is neither favored nor left out.
    ///
    /// - Parameter homeTimeZone: The clock at home. With no drive to go by, a park on
    ///   another clock is taken to be too far away, as is one known to be far off.
    public static func make(from evenings: [ParkEvening], at now: Date, homeTimeZone: TimeZone) -> TonightsPick {
        let farthest = evenings.compactMap(\.drive).filter { $0 <= longestDrive }.max() ?? 0
        var options: [(order: Int, option: Option)] = []
        var passedOver: [PassedOver] = []
        for (order, evening) in evenings.enumerated() {
            switch weigh(evening, at: now, assumedDrive: farthest, homeTimeZone: homeTimeZone) {
            case .success(let option):
                options.append((order, option))
            case .failure(let reason):
                passedOver.append(PassedOver(park: evening.park, drawback: reason.drawback, timeZone: evening.timeZone))
            }
        }
        let ranked = options
            .sorted { $0.option.score != $1.option.score ? $0.option.score > $1.option.score : $0.order < $1.order }
            .map(\.option)
        return TonightsPick(options: ranked, strengths: strengths(in: ranked), passedOver: passedOver)
    }

    private struct NotTonight: Error {
        let drawback: Drawback
    }

    private static func weigh(
        _ evening: ParkEvening,
        at now: Date,
        assumedDrive: TimeInterval,
        homeTimeZone: TimeZone
    ) -> Result<Option, NotTonight> {
        let zone = evening.timeZone
        if let drive = evening.drive {
            guard drive <= longestDrive else { return .failure(NotTonight(drawback: .tooFar(drive))) }
        } else if zone.secondsFromGMT(for: now) != homeTimeZone.secondsFromGMT(for: now) || (evening.distance ?? 0) > farthestWithNoDrive {
            return .failure(NotTonight(drawback: .noDrive))
        }
        let drive = evening.drive ?? assumedDrive
        guard let hours = evening.hours else { return .failure(NotTonight(drawback: .noHours)) }

        // The soonest they could be inside, setting off now, and when their evening starts.
        let soonest = now.addingTimeInterval(drive + walkIn)
        let arrives = max(soonest, hours.day.time(minuteOfDay: eveningStartMinute, in: zone), hours.opens)
        let visit = max(0, hours.closes.timeIntervalSince(arrives))
        let show = nightShow(in: evening.shows, from: soonest, timeZone: zone)
        guard show != nil || visit >= shortestVisit else {
            return .failure(NotTonight(drawback: .closesTooSoon(hours.closes)))
        }

        let leaves = min(hours.closes, arrives.addingTimeInterval(longestVisit))
        let rain = evening.forecast.map { RainOutlook.windows(in: $0, from: arrives, to: leaves) }
        let rainyMinutes = (rain ?? []).reduce(0.0) { total, window in
            total + max(0, min(window.end, leaves).timeIntervalSince(max(window.start, arrives))) / 60
        }
        let isAfternoon = now >= hours.day.time(minuteOfDay: afternoonMinute, in: zone)
        let posted = isAfternoon ? evening.averageWait : nil

        var score = min(visit, longestVisit) / 60
        score -= Double(ridesPerEvening * (posted ?? usualWait(evening.crowd)))
        score -= drive / 60
        // Rides under a roof run on in the rain, so an hour of it costs half an hour.
        score -= rainyMinutes / 2
        score += show == nil ? 0 : showWorth
        score += Double(min(evening.starredRidesOpen, countedStarredRides)) * starredRideWorth

        return .success(Option(
            park: evening.park,
            closes: hours.closes,
            averageWait: posted,
            crowd: evening.crowd,
            drive: evening.drive,
            rain: rain,
            show: show,
            arriveBy: (show?.time ?? hours.closes.addingTimeInterval(-shortestVisit)).addingTimeInterval(-walkIn),
            timeZone: zone,
            score: Int(score.rounded())
        ))
    }

    /// The night show to go for: one that starts at 6 PM or later and can still be made.
    /// A show that plays once, such as fireworks, comes before a parade or one that plays
    /// again and again, and the last of them is the night's finale.
    static func nightShow(in shows: [ShowTimes], from soonest: Date, timeZone: TimeZone) -> Performance? {
        var found: (playsOnce: Bool, performance: Performance)?
        for show in shows where !show.isTicketedEvent {
            let tonight = show.times.filter { NightSchedule.minuteOfDay(for: $0, in: timeZone) >= 18 * 60 }
            guard let last = tonight.max(), last >= soonest else { continue }
            let name = show.name.lowercased()
            let playsOnce = tonight.count == 1 && !name.contains("parade") && !name.contains("cavalcade")
            let candidate = (playsOnce: playsOnce, performance: Performance(name: show.name, time: last))
            guard let current = found else {
                found = candidate
                continue
            }
            if candidate.playsOnce != current.playsOnce {
                if candidate.playsOnce { found = candidate }
            } else if last > current.performance.time {
                found = candidate
            }
        }
        return found?.performance
    }

    /// The average wait a day of this level usually has, for when the park posts none.
    static func usualWait(_ crowd: CrowdLevel?) -> Int {
        switch crowd {
        case .veryQuiet: 15
        case .quiet: 25
        case .busy: 40
        case .veryBusy: 55
        case nil: 35
        }
    }

    // MARK: Why this one

    /// What the first option has over every other. Each has to be clear: a line a minute
    /// shorter, or a drive a minute quicker, is no reason to choose a park. Nothing is
    /// claimed over a park whose waits, drive or forecast aren't known.
    static func strengths(in options: [Option]) -> [Strength] {
        guard let best = options.first, options.count > 1 else { return [] }
        let others = options.dropFirst()
        return Strength.allCases.filter { strength in
            switch strength {
            case .shortestLines:
                guard let wait = best.averageWait else { return false }
                return others.allSatisfy { other in other.averageWait.map { $0 >= wait + 5 } ?? false }
            case .lightestCrowd:
                // Said only while there are no waits to go by, which say it better.
                guard best.averageWait == nil, let crowd = best.crowd else { return false }
                return others.allSatisfy { other in other.crowd.map { $0 > crowd } ?? false }
            case .shortestDrive:
                guard let drive = best.drive else { return false }
                return others.allSatisfy { other in other.drive.map { $0 >= drive + 300 } ?? false }
            case .onlyShow:
                return best.show != nil && others.allSatisfy { $0.show == nil }
            case .driest:
                guard let rain = best.rain, rain.isEmpty else { return false }
                return others.allSatisfy { other in other.rain.map { !$0.isEmpty } ?? false }
            case .openLatest:
                return others.allSatisfy { best.closes >= $0.closes.addingTimeInterval(1800) }
            }
        }
    }
}

extension LocalDay {
    /// The moment a clock in `timeZone` shows this many minutes after midnight, right on
    /// the days the clocks change too.
    func time(minuteOfDay: Int, in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: year, month: month, day: day, hour: minuteOfDay / 60, minute: minuteOfDay % 60)
        return calendar.date(from: components) ?? start(in: timeZone).addingTimeInterval(TimeInterval(minuteOfDay * 60))
    }
}

// MARK: - In words

extension TonightsPick {
    /// What sets the pick apart, to finish "Of your parks tonight, EPCOT has": "the shortest
    /// lines and the shortest drive". Nil when nothing does.
    public var reason: String? {
        let phrases = strengths.prefix(3).map { strength in
            switch strength {
            case .shortestLines: "the shortest lines"
            case .lightestCrowd: "the lightest crowd"
            case .shortestDrive: "the shortest drive"
            case .onlyShow: "the only night show you can still make"
            case .driest: "the best chance of staying dry"
            case .openLatest: "the latest closing time"
            }
        }
        guard let last = phrases.last else { return nil }
        return phrases.count == 1 ? last : phrases.dropLast().joined(separator: ", ") + " and " + last
    }
}

extension SpokenAnswers {
    /// "EPCOT looks best tonight. Of your parks, it has the shortest lines..." The pick,
    /// how it is there, when to leave, and the park that comes next. With `fromHome` it says
    /// that the drive starts there, for a device that may be somewhere else.
    public static func tonight(_ pick: TonightsPick, fromHome: Bool = false) -> String {
        guard let best = pick.best else {
            // A park that closes too soon means it is late. Otherwise the hours or the
            // drives are what's missing.
            let isLate = pick.passedOver.contains { park in
                if case .closesTooSoon = park.drawback { return true }
                return false
            }
            return isLate
                ? "It's too late for a park tonight. None of yours has enough of the evening left to be worth the drive."
                : "I couldn't work out tonight's parks right now. Try again in a minute."
        }
        let zone = best.timeZone
        let name = spokenName(ParkDayFinder.shortName(best.park.name))
        var sentences = ["\(name) looks best tonight."]
        if let reason = pick.reason {
            sentences.append("Of your parks, it has \(reason).")
        }
        var facts: [String] = []
        if let wait = best.averageWait {
            facts.append("rides are averaging a \(wait) minute wait")
        } else if let crowd = best.crowd {
            facts.append("it should be \(crowd.label.lowercased())")
        }
        if let drive = best.drive {
            facts.append("it's about a \(DriveText.spokenLength(drive)) drive\(fromHome ? " from home" : "")")
        }
        if !facts.isEmpty {
            let line = facts.joined(separator: ", and ")
            sentences.append(line.prefix(1).uppercased() + line.dropFirst() + ".")
        }
        if let rain = best.rain?.first {
            sentences.append("Rain is likely from \(SpokenTime.text(rain.start, in: zone)) to \(SpokenTime.text(rain.end, in: zone)).")
        }
        // The clock on the wall at home, or at the park with no drive to go by.
        let deadline = best.leaveBy.map { "Leave \(fromHome ? "home " : "")by \(SpokenTime.text($0, in: zone))" }
            ?? "Be there by \(SpokenTime.text(best.arriveBy, in: zone))"
        if let show = best.show {
            sentences.append("\(deadline) to make \(spokenName(show.name)) at \(SpokenTime.text(show.time, in: zone)).")
        } else {
            sentences.append("\(deadline) to have two hours before it closes at \(SpokenTime.text(best.closes, in: zone)).")
        }
        if pick.options.count > 1 {
            sentences.append("\(spokenName(ParkDayFinder.shortName(pick.options[1].park.name))) comes next.")
        }
        return sentences.joined(separator: " ")
    }

    /// For the briefing on a free morning at the weekend: "If you're thinking of a park
    /// tonight, EPCOT looks best. It should be quiet, and Luminous is at 9 PM."
    static func tonightPreview(_ option: TonightsPick.Option) -> String {
        let zone = option.timeZone
        let name = spokenName(ParkDayFinder.shortName(option.park.name))
        var facts: [String] = []
        if let crowd = option.crowd {
            facts.append("it should be \(crowd.label.lowercased())")
        }
        if let show = option.show {
            facts.append("\(spokenName(show.name)) is at \(SpokenTime.text(show.time, in: zone))")
        } else {
            facts.append("it's open until \(SpokenTime.text(option.closes, in: zone))")
        }
        let line = facts.joined(separator: ", and ")
        return "If you're thinking of a park tonight, \(name) looks best. \(line.prefix(1).uppercased() + line.dropFirst())."
    }
}
