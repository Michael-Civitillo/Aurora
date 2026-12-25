import Foundation

/// A ride the family is waiting on: Aurora says so when its wait drops low enough, or when
/// it is running again after being down. Each alert speaks up once, and only on the day it
/// was set, so one set for this evening never goes off at tomorrow's rope drop.
public struct WaitAlert: Identifiable, Hashable, Sendable {
    public enum Trigger: Hashable, Sendable {
        /// The posted wait is this many minutes or less.
        case waitAtMost(Int)
        /// The ride, down when the alert was set, is running again.
        case backUp
    }

    public var rideID: String
    /// The ride's name and its park's, kept so the alert can be shown and said even when
    /// the feed can't be reached.
    public var rideName: String
    public var parkName: String?
    /// The resort the ride belongs to, so its waits can be fetched on their own while
    /// Aurora isn't on screen. Nil when it isn't known.
    public var destinationID: String?
    public var trigger: Trigger
    public var setAt: Date
    /// When the alert lapses unheard: the end of the park's day.
    public var expires: Date

    /// A ride has one alert at a time.
    public var id: String { rideID }

    public init(rideID: String, rideName: String, parkName: String?, destinationID: String? = nil, trigger: Trigger, setAt: Date, expires: Date) {
        self.rideID = rideID
        self.rideName = rideName
        self.parkName = parkName
        self.destinationID = destinationID
        self.trigger = trigger
        self.setAt = setAt
        self.expires = expires
    }
}

extension WaitAlert: Codable {
    private enum CodingKeys: String, CodingKey {
        case rideID, rideName, parkName, destinationID, maxWait, setAt, expires
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rideID = try container.decode(String.self, forKey: .rideID)
        rideName = container.value(.rideName, default: "A ride")
        parkName = container.value(.parkName, default: nil)
        destinationID = container.value(.destinationID, default: nil)
        let maxWait: Int? = container.value(.maxWait, default: nil)
        trigger = maxWait.map { Trigger.waitAtMost(max($0, 0)) } ?? .backUp
        setAt = container.value(.setAt, default: Date.distantPast)
        expires = try container.decode(Date.self, forKey: .expires)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rideID, forKey: .rideID)
        try container.encode(rideName, forKey: .rideName)
        try container.encodeIfPresent(parkName, forKey: .parkName)
        try container.encodeIfPresent(destinationID, forKey: .destinationID)
        if case .waitAtMost(let minutes) = trigger {
            try container.encode(minutes, forKey: .maxWait)
        }
        try container.encode(setAt, forKey: .setAt)
        try container.encode(expires, forKey: .expires)
    }
}

/// An alert whose moment came.
public struct FiredWaitAlert: Identifiable, Hashable, Codable, Sendable {
    public var alert: WaitAlert
    /// The posted wait when it came, if the ride posts one.
    public var wait: Int?
    public var firedAt: Date

    public var id: String {
        "\(alert.rideID)@\(firedAt.timeIntervalSince1970)"
    }

    public init(alert: WaitAlert, wait: Int?, firedAt: Date) {
        self.alert = alert
        self.wait = wait
        self.firedAt = firedAt
    }

    /// Whether it still belongs on the board. Waits change quickly, so after a while the
    /// news is old.
    public func isShown(at now: Date) -> Bool {
        let age = now.timeIntervalSince(firedAt)
        return age >= 0 && age < WaitAlerts.shownFor
    }
}

/// When ride alerts go off, and what they say.
public enum WaitAlerts {
    /// How long an alert that went off stays on the board: half an hour.
    public static let shownFor: TimeInterval = 1800

    /// The waits, in minutes, that alerts are offered at.
    static let marks = [5, 10, 15, 20, 30, 45, 60, 90, 120]

    /// Whether the ride, as the feed has it now, is what the alert is waiting for.
    public static func isMet(_ alert: WaitAlert, by ride: LiveAttraction) -> Bool {
        guard ride.status == .operating else { return false }
        switch alert.trigger {
        case .waitAtMost(let minutes):
            return ride.standbyWait.map { $0 <= minutes } ?? false
        case .backUp:
            return true
        }
    }

    /// Splits the alerts into those whose moment has come, which go off once and are done,
    /// and those still waiting. Alerts past their day are dropped unheard. An alert whose
    /// ride is missing from the feed, as when its park didn't load, keeps waiting.
    public static func check(_ alerts: [WaitAlert], rides: [LiveAttraction], now: Date) -> (fired: [FiredWaitAlert], waiting: [WaitAlert]) {
        guard !alerts.isEmpty else { return ([], []) }
        let ridesByID = Dictionary(rides.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var fired: [FiredWaitAlert] = []
        var waiting: [WaitAlert] = []
        for alert in alerts where now < alert.expires {
            if let ride = ridesByID[alert.rideID], isMet(alert, by: ride) {
                fired.append(FiredWaitAlert(alert: alert, wait: ride.currentWait, firedAt: now))
            } else {
                waiting.append(alert)
            }
        }
        return (fired, waiting)
    }

    /// The waits worth offering for a ride posting `wait` minutes, highest first: up to
    /// three marks clearly below it. A drop of five minutes is only noise in the feed.
    public static func choices(below wait: Int) -> [Int] {
        let ceiling = wait - max(5, Int((Double(wait) * 0.15).rounded()))
        return Array(marks.filter { $0 <= ceiling }.reversed().prefix(3))
    }

    /// What an alert can wait for on this ride now: a shorter wait while it runs with a
    /// posted wait, or running again while it is down. A closed ride can wait to open
    /// while its park still has hours left today.
    ///
    /// - Parameter closes: When the ride's park closes today, if its hours are known.
    public static func options(for ride: LiveAttraction, closes: Date?, now: Date) -> [WaitAlert.Trigger] {
        switch ride.status {
        case .operating:
            guard let wait = ride.standbyWait else { return [] }
            return choices(below: wait).map(WaitAlert.Trigger.waitAtMost)
        case .down:
            return [.backUp]
        case .closed:
            guard let closes, now < closes else { return [] }
            return [.backUp]
        case .refurbishment, .unknown:
            return []
        }
    }

    /// When an alert set at `now` lapses: at the end of the park's day. That is midnight, or
    /// on a night the park stays open later, when it closes.
    public static func expiry(at now: Date, timeZone: TimeZone, closing: Date?) -> Date {
        let today = LocalDay(now, in: timeZone)
        let endOfDay = today.adding(days: 1).start(in: timeZone)
        guard let closing, closing > now else { return endOfDay }
        // Closing in the small hours ends the day before, which an alert set after midnight
        // still belongs to. It would otherwise last through the whole day to come.
        let isEndingYesterday = closing <= today.start(in: timeZone).addingTimeInterval(6 * 3600)
        return closing > endOfDay || isEndingYesterday ? closing : endOfDay
    }

    /// Adds an alert, replacing any the ride had.
    public static func setting(_ alert: WaitAlert, in alerts: [WaitAlert]) -> [WaitAlert] {
        alerts.filter { $0.rideID != alert.rideID } + [alert]
    }

    /// What an alert waits for, in a few words: "30 min or less" or "Back up".
    public static func describe(_ trigger: WaitAlert.Trigger) -> String {
        switch trigger {
        case .waitAtMost(let minutes): "\(minutes) min or less"
        case .backUp: "Back up"
        }
    }

    /// The news, for the board: "Slinky Dog Dash is down to 25 min", "Slinky Dog Dash has
    /// no wait", or "Rise of the Resistance is back up".
    public static func headline(_ fired: FiredWaitAlert) -> String {
        let name = fired.alert.rideName
        switch (fired.alert.trigger, fired.wait) {
        case (.waitAtMost, 0?): return "\(name) has no wait"
        case (.waitAtMost, let wait?): return "\(name) is down to \(wait) min"
        case (.waitAtMost, nil): return "\(name) has a short wait"
        case (.backUp, _): return "\(name) is back up"
        }
    }
}

extension SpokenAnswers {
    /// The alerts that just went off, read aloud: "Slinky Dog Dash at Hollywood Studios is
    /// down to a 25 minute wait." One sentence each.
    public static func waitAlerts(_ fired: [FiredWaitAlert]) -> String {
        fired.map { item in
            let ride = spokenName(item.alert.rideName)
            let name = item.alert.parkName.map { "\(ride) at \(spokenName(ParkDayFinder.shortName($0)))" } ?? ride
            switch (item.alert.trigger, item.wait) {
            case (.waitAtMost, 0?):
                return "\(name) has no wait right now."
            case (.waitAtMost, let wait?):
                return "\(name) is down to a \(wait) minute wait."
            case (.waitAtMost, nil):
                return "\(name) has a short wait right now."
            case (.backUp, let wait?):
                return wait == 0 ? "\(name) is back up, with no wait." : "\(name) is back up, with a \(wait) minute wait."
            case (.backUp, nil):
                return "\(name) is back up and running."
            }
        }
        .joined(separator: " ")
    }
}
