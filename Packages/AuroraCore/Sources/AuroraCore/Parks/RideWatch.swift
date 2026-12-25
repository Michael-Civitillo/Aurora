import Foundation

/// The ride alerts on one device: those still waiting, and those that have gone off.
///
/// The app and its widget keep this in the folder they share, since either can be the one
/// to find that an alert's moment has come: the app every two minutes while it is open,
/// and now and then in the background, and the widget whenever iOS lets it refresh.
public struct RideWatch: Hashable, Codable, Sendable {
    /// The alerts still waiting, one a ride, in the order they were set.
    public private(set) var waiting: [WaitAlert]
    /// The alerts that went off on this device. Each is kept until its day is over, so
    /// that none goes off twice.
    public private(set) var fired: [FiredWaitAlert]
    /// The ones among them the family has put away, by id, which the board leaves out.
    public private(set) var putAwayIDs: Set<String>
    /// When the waits were last held up against the alerts.
    public private(set) var checkedAt: Date?

    public init(waiting: [WaitAlert] = [], fired: [FiredWaitAlert] = [], putAwayIDs: Set<String> = [], checkedAt: Date? = nil) {
        self.waiting = waiting
        self.fired = fired
        self.putAwayIDs = putAwayIDs
        self.checkedAt = checkedAt
    }

    enum CodingKeys: String, CodingKey {
        case waiting, fired, putAwayIDs, checkedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // One alert that cannot be read is left out, rather than losing them all.
        waiting = container.value(.waiting, default: [Lossy<WaitAlert>]()).compactMap(\.value)
        fired = container.value(.fired, default: [Lossy<FiredWaitAlert>]()).compactMap(\.value)
        putAwayIDs = container.value(.putAwayIDs, default: [])
        checkedAt = container.value(.checkedAt, default: nil)
    }

    // MARK: Setting and stopping

    /// Waits on a ride, in place of any alert it had.
    public mutating func set(_ alert: WaitAlert) {
        waiting = WaitAlerts.setting(alert, in: waiting)
    }

    public mutating func stop(rideID: String) {
        waiting.removeAll { $0.rideID == rideID }
    }

    // MARK: Going off

    /// The alerts whose moment has come, by the rides as the feed has them now. They keep
    /// waiting until `wentOff` is told that the family has heard.
    public func due(rides: [LiveAttraction], now: Date) -> [FiredWaitAlert] {
        WaitAlerts.check(waiting, rides: rides, now: now).fired
    }

    /// The family has been told, so the alert is done.
    public mutating func wentOff(_ alert: FiredWaitAlert) {
        waiting.removeAll { $0 == alert.alert }
        fired.append(alert)
    }

    public mutating func checked(at now: Date) {
        checkedAt = now
    }

    /// Whether the app is checking the alerts itself, as it does every two minutes while it
    /// is open. The widget leaves them alone then, so the family isn't told twice.
    public func isWatched(at now: Date) -> Bool {
        guard let checkedAt else { return false }
        return (0..<300).contains(now.timeIntervalSince(checkedAt))
    }

    /// Lets go of the alerts whose day is over, and puts away the news the board has shown
    /// long enough.
    public mutating func tidy(at now: Date) {
        waiting.removeAll { now >= $0.expires }
        fired.removeAll { now >= $0.alert.expires && !$0.isShown(at: now) }
        putAwayIDs = Set(fired.filter { putAwayIDs.contains($0.id) || !$0.isShown(at: now) }.map(\.id))
    }

    /// Lines the alerts up with the ones the family's devices share. One that went off here
    /// stays done, though it may still be waiting on a device that hasn't seen the wait.
    public mutating func takeUp(_ shared: [WaitAlert], now: Date) {
        waiting = shared.filter { alert in
            now < alert.expires && !fired.contains { $0.alert.rideID == alert.rideID && $0.alert.setAt == alert.setAt }
        }
    }

    // MARK: On the board

    /// The news that still belongs on the board, newest first.
    public func shown(at now: Date) -> [FiredWaitAlert] {
        fired.filter { $0.isShown(at: now) && !putAwayIDs.contains($0.id) }.reversed()
    }

    public mutating func putAway(_ alert: FiredWaitAlert) {
        putAwayIDs.insert(alert.id)
    }

    // MARK: Fetching

    /// The resorts whose waits the alerts need. One whose resort isn't known could be at
    /// any the family follows.
    public func destinationIDs(followed: [String]) -> [String] {
        var seen = Set<String>()
        return waiting
            .flatMap { alert in alert.destinationID.map { [$0] } ?? followed }
            .filter { seen.insert($0).inserted }
    }
}

extension JSONFile where Value == RideWatch {
    /// Holds fresh waits up against the alerts on disk while Aurora isn't on screen, and
    /// writes down which went off. An alert the family couldn't be told about, as with
    /// notifications switched off, keeps waiting for the app.
    ///
    /// The file is read here, after the waits were fetched, because the other of the app
    /// and its widget may have changed it meanwhile.
    ///
    /// - Parameter tell: Tells the family, and says whether that worked.
    public func check(_ rides: [LiveAttraction], now: Date, tell: @Sendable (FiredWaitAlert) async -> Bool) async {
        guard var watch = load() else { return }
        watch.tidy(at: now)
        guard !watch.waiting.isEmpty, !watch.isWatched(at: now) else { return }
        for alert in watch.due(rides: rides, now: now) {
            if await tell(alert) { watch.wentOff(alert) }
        }
        try? save(watch)
    }
}

extension WaitAlerts {
    /// The line under an alert's news in a notification: "Hollywood Studios. 25 minute wait
    /// as of 3:42 PM."
    public static func notice(_ fired: FiredWaitAlert, time: String) -> String {
        let wait = switch fired.wait {
        case 0?: "No wait as of \(time)."
        case let minutes?: "\(minutes) minute wait as of \(time)."
        case nil: "As of \(time)."
        }
        return fired.alert.parkName.map { "\(ParkDayFinder.shortName($0)). \(wait)" } ?? wait
    }
}
