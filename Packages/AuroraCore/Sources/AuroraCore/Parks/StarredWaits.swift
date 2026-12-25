import Foundation

/// What the app leaves for its widget in the folder they share: which rides are starred,
/// and how the family likes waits shown.
public struct WidgetSetup: Hashable, Codable, Sendable {
    /// The starred rides at the parks the family follows, by name.
    public var rides: [RideDirectoryEntry]
    public var thresholds: WaitBandThresholds
    public var sort: RideSort
    public var timeStyle: TimeStyle
    /// Whether ride alerts may go out as notifications.
    public var notifiesRideAlerts: Bool
    /// A park visit on the calendar, whose rides come first that day.
    public var parkDay: LocalDay?
    public var parkID: String?

    public init(
        rides: [RideDirectoryEntry],
        thresholds: WaitBandThresholds = WaitBandThresholds(),
        sort: RideSort = .longestWait,
        timeStyle: TimeStyle = .system,
        notifiesRideAlerts: Bool = true,
        parkDay: LocalDay? = nil,
        parkID: String? = nil
    ) {
        self.rides = rides
        self.thresholds = thresholds
        self.sort = sort
        self.timeStyle = timeStyle
        self.notifiesRideAlerts = notifiesRideAlerts
        self.parkDay = parkDay
        self.parkID = parkID
    }

    enum CodingKeys: String, CodingKey {
        case rides, thresholds, sort, timeStyle, notifiesRideAlerts, parkDay, parkID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rides = container.value(.rides, default: [])
        thresholds = container.value(.thresholds, default: WaitBandThresholds())
        sort = container.value(.sort, default: .longestWait)
        timeStyle = container.value(.timeStyle, default: .system)
        notifiesRideAlerts = container.value(.notifiesRideAlerts, default: true)
        parkDay = container.value(.parkDay, default: nil)
        parkID = container.value(.parkID, default: nil)
    }

    /// The resorts the starred rides belong to, each once.
    public var destinationIDs: [String] {
        var seen = Set<String>()
        return rides.map(\.destinationID).filter { seen.insert($0).inserted }
    }
}

/// The starred rides' waits at one moment, as the widget shows them.
public struct StarredWaits: Hashable, Codable, Sendable {
    public struct Ride: Identifiable, Hashable, Codable, Sendable {
        public let id: String
        public var name: String
        public var parkName: String
        public var status: OperatingStatus
        /// The posted wait, while the ride is running.
        public var wait: Int?

        public init(id: String, name: String, parkName: String, status: OperatingStatus, wait: Int?) {
            self.id = id
            self.name = name
            self.parkName = parkName
            self.status = status
            self.wait = wait
        }
    }

    /// In the order the family sorts rides, the day's park first on a park day.
    public var rides: [Ride]
    public var updatedAt: Date

    public init(rides: [Ride], updatedAt: Date) {
        self.rides = rides
        self.updatedAt = updatedAt
    }

    /// The starred rides as the feed has them now. When a resort couldn't be fetched, its
    /// rides keep the waits they had for half an hour, and then say nothing. With nothing
    /// fetched at all, the last waits stay as they were, with the time they are from.
    ///
    /// - Parameters:
    ///   - live: The resorts that were fetched. The app keeps the last waits of one it can't
    ///     reach any more, and after ten minutes they count as not fetched.
    ///   - homeTimeZone: The clock the calendar's park day is by.
    public static func make(_ setup: WidgetSetup, live: [DestinationLive], previous: StarredWaits?, now: Date, homeTimeZone: TimeZone) -> StarredWaits? {
        let live = live.filter { now.timeIntervalSince($0.fetchedAt) < 600 }
        guard !live.isEmpty else { return previous }
        let fetched = Set(live.map(\.destinationID))
        let attractions = Dictionary(live.flatMap(\.attractions).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let lastKnown = previous.flatMap { last -> [String: Ride]? in
            guard now.timeIntervalSince(last.updatedAt) < 1800 else { return nil }
            return Dictionary(last.rides.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        } ?? [:]
        let parkIDs = Dictionary(setup.rides.map { ($0.id, $0.parkID) }, uniquingKeysWith: { first, _ in first })
        let parkNames = Dictionary(setup.rides.map { ($0.id, $0.parkName) }, uniquingKeysWith: { first, _ in first })

        let rides = setup.rides.map { ride -> LiveAttraction in
            if let attraction = attractions[ride.id] { return attraction }
            let last = fetched.contains(ride.destinationID) ? nil : lastKnown[ride.id]
            return LiveAttraction(id: ride.id, name: ride.name, kind: .ride, parkID: ride.parkID, status: last?.status ?? .unknown, standbyWait: last?.wait)
        }
        let sorted = ParkBoard.favorites(from: rides, ids: Set(rides.map(\.id)), sort: setup.sort)
        let isParkDay = setup.parkDay == LocalDay(now, in: homeTimeZone)
        let isThere = { (ride: LiveAttraction) in isParkDay && parkIDs[ride.id] == setup.parkID }
        let ordered = sorted.filter(isThere) + sorted.filter { !isThere($0) }
        return StarredWaits(
            rides: ordered.map { Ride(id: $0.id, name: $0.name, parkName: parkNames[$0.id] ?? "", status: $0.status, wait: $0.currentWait) },
            updatedAt: now
        )
    }

    /// Whether every ride starred now is among these. One starred since they were fetched
    /// isn't.
    public func covers(_ setup: WidgetSetup) -> Bool {
        Set(setup.rides.map(\.id)).isSubset(of: rides.map(\.id))
    }

    /// These waits without the rides that aren't starred any more.
    public func onlyStarred(in setup: WidgetSetup) -> StarredWaits {
        let starred = Set(setup.rides.map(\.id))
        return StarredWaits(rides: rides.filter { starred.contains($0.id) }, updatedAt: updatedAt)
    }

    /// When the widget should ask again: a quarter of an hour while any of the rides is
    /// running, or due back, and an hour once the parks have closed. iOS gives a widget 40
    /// to 70 refreshes a day, and this asks for about as many.
    public func nextUpdate(after now: Date) -> Date {
        let isOpen = rides.contains { $0.status == .operating || $0.status == .down }
        return now.addingTimeInterval(isOpen ? 900 : 3600)
    }

    /// Whether the waits are too old to go by, such as when iOS put a refresh off.
    public func isOld(at now: Date) -> Bool {
        now.timeIntervalSince(updatedAt) >= Self.oldAfter
    }

    /// Waits change by the minute, so an hour is a long time.
    public static let oldAfter: TimeInterval = 3600
}
