import Foundation

/// One device's part in sharing the family's setup: its own copy, and what to do with what
/// the other devices left in iCloud.
///
/// All of them read and write one value in iCloud's key-value store, which keeps whatever
/// was written last. That loses nothing, because each device keeps a whole copy and puts
/// the two together before it writes.
public struct DeviceSharing: Hashable, Sendable {
    /// Where the shared copy is in the store. Not a backup's key, so neither is taken for
    /// the other.
    public static let storeKey = "shared-setup"

    /// This device, as it signs its changes.
    public let device: String
    /// This device's copy of what is shared.
    public private(set) var setup: SharedSetup

    /// - Parameter setup: This device's copy from last time, or an empty one as it joins.
    public init(device: String, setup: SharedSetup = SharedSetup()) {
        self.device = device
        self.setup = setup
    }

    /// What came of looking at iCloud.
    public struct Outcome: Hashable, Sendable {
        /// This device's settings, with what is shared brought up to date.
        public var settings: HubSettings
        /// The ride alerts the family is waiting on, on any device.
        public var alerts: [WaitAlert]
        /// What to put in iCloud, or nil when it has it all already.
        public var upload: Data?
        /// Set when a newer version of Aurora on another device writes something this one
        /// can't read. This device takes up what it can, and writes nothing: it would leave
        /// that something out, the other device would put it back, and so on for ever.
        public var needsUpdate = false
    }

    /// Puts this device's copy and the one in iCloud together.
    ///
    /// - Parameters:
    ///   - stored: What iCloud has, or nil when it has nothing.
    ///   - waiting: The ride alerts waiting on this device.
    public mutating func exchange(stored: Data?, settings: HubSettings, waiting: [WaitAlert], now: Date) -> Outcome {
        var theirs = SharedSetup()
        var isWhole = true
        if let stored {
            guard let read = Self.decode(stored) else {
                return Outcome(settings: settings, alerts: waiting, upload: nil, needsUpdate: true)
            }
            theirs = read
            isWhole = Self.isWhole(read, in: stored)
        }
        theirs.tidy(at: now)
        setup.add(unknownFrom: settings, waiting: waiting, by: device)
        setup = setup.merged(with: theirs)
        setup.tidy(at: now)
        return Outcome(
            settings: setup.applied(to: settings),
            alerts: setup.liveAlerts(at: now),
            upload: setup == theirs || !isWhole ? nil : try? Self.encode(setup),
            needsUpdate: !isWhole
        )
    }

    // MARK: Changes on this device

    /// Notes what the family changed in Settings here. Returns whether any of it is shared.
    public mutating func note(from old: HubSettings, to new: HubSettings, at now: Date) -> Bool {
        setup.note(from: old, to: new, by: device, at: now)
    }

    public mutating func note(alert: WaitAlert, at now: Date) {
        setup.note(alert: alert, by: device, at: now)
    }

    public mutating func noteStopped(rideID: String, at now: Date) {
        setup.noteStopped(rideID: rideID, by: device, at: now)
    }

    // MARK: In the store

    /// Raised when the shared copy changes in a way older versions would misread.
    static let formatVersion = 1

    private struct Envelope: Codable {
        var version: Int
        var setup: SharedSetup
    }

    static func encode(_ setup: SharedSetup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Envelope(version: formatVersion, setup: setup))
    }

    /// The shared copy as another device wrote it. Nil when it can't be read.
    public static func decode(_ data: Data) -> SharedSetup? {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data), envelope.version <= formatVersion else { return nil }
        return envelope.setup
    }

    /// Whether everything in a stored copy could be read. Reading leaves out what it can't,
    /// such as someone in a color only a newer version has.
    private static func isWhole(_ setup: SharedSetup, in data: Data) -> Bool {
        guard let listed = try? JSONDecoder().decode(Listing.self, from: data).setup else { return false }
        let counts = [listed.stars, listed.parks, listed.leftOutParks, listed.people, listed.alerts].map { $0?.count ?? 0 }
        return counts == [setup.stars.count, setup.parks.count, setup.leftOutParks.count, setup.people.count, setup.alerts.count]
    }

    /// What a stored copy lists, whether or not this version can read it.
    private struct Listing: Decodable {
        struct Thing: Decodable {
            init(from decoder: any Decoder) throws {}
        }

        struct Things: Decodable {
            var stars: [String: Thing]?
            var parks: [String: Thing]?
            var leftOutParks: [String: Thing]?
            var people: [String: Thing]?
            var alerts: [String: Thing]?
        }

        var setup: Things
    }
}
