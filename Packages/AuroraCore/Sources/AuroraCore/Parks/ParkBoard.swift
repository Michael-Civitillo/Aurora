import Foundation

/// How long a wait feels, used to color the board.
public enum WaitBand: String, Codable, Sendable, CaseIterable {
    case walkOn
    case short
    case moderate
    case long
    case extreme
}

/// The minute marks that separate one `WaitBand` from the next. Families can tune them.
public struct WaitBandThresholds: Hashable, Codable, Sendable {
    /// Waits up to this many minutes count as walk-on.
    public var walkOn: Int
    public var short: Int
    public var moderate: Int
    public var long: Int

    public init(walkOn: Int = 10, short: Int = 25, moderate: Int = 45, long: Int = 75) {
        self.walkOn = walkOn
        self.short = short
        self.moderate = moderate
        self.long = long
    }

    enum CodingKeys: String, CodingKey {
        case walkOn, short, moderate, long
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = WaitBandThresholds()
        self = WaitBandThresholds(
            walkOn: container.value(.walkOn, default: defaults.walkOn),
            short: container.value(.short, default: defaults.short),
            moderate: container.value(.moderate, default: defaults.moderate),
            long: container.value(.long, default: defaults.long)
        ).normalized()
    }

    /// The same marks, nudged so each is at least five minutes above the one before
    /// and none exceeds four hours. Saved files that were edited by hand pass through here.
    public func normalized() -> WaitBandThresholds {
        let walkOn = min(max(self.walkOn, 0), 225)
        let short = min(max(self.short, walkOn + 5), 230)
        let moderate = min(max(self.moderate, short + 5), 235)
        let long = min(max(self.long, moderate + 5), 240)
        return WaitBandThresholds(walkOn: walkOn, short: short, moderate: moderate, long: long)
    }

    public func band(forMinutes minutes: Int) -> WaitBand {
        switch minutes {
        case ...walkOn: .walkOn
        case ...short: .short
        case ...moderate: .moderate
        case ...long: .long
        default: .extreme
        }
    }
}

public enum RideSort: String, Codable, Sendable, CaseIterable {
    case longestWait
    case shortestWait
    case name
}

/// Chooses which attractions appear on a board and in what order.
public struct ParkBoardFilter: Hashable, Sendable {
    /// Limit to one park. Nil means every park in the data.
    public var parkID: String?
    /// Include character greetings and other shows that post a wait.
    public var includeShowsWithWaits: Bool
    /// Keep closed and broken-down rides, listed after the running ones.
    public var includeNotOperating: Bool
    public var sort: RideSort

    public init(
        parkID: String? = nil,
        includeShowsWithWaits: Bool = true,
        includeNotOperating: Bool = true,
        sort: RideSort = .longestWait
    ) {
        self.parkID = parkID
        self.includeShowsWithWaits = includeShowsWithWaits
        self.includeNotOperating = includeNotOperating
        self.sort = sort
    }
}

/// A quick read on how busy a park is right now.
public struct ParkPulse: Hashable, Sendable {
    public var parkID: String
    /// Rides that are running and posting a wait.
    public var ridesReporting: Int
    public var ridesDown: Int
    public var averageWait: Int?
    public var longest: LiveAttraction?

    public init(parkID: String, ridesReporting: Int, ridesDown: Int, averageWait: Int?, longest: LiveAttraction?) {
        self.parkID = parkID
        self.ridesReporting = ridesReporting
        self.ridesDown = ridesDown
        self.averageWait = averageWait
        self.longest = longest
    }
}

/// Pure functions that turn raw live data into what the parks screens show.
public enum ParkBoard {
    /// Attractions worth listing on a waits board, filtered and sorted.
    ///
    /// A ride belongs on the board when it has a standby line or is not running.
    /// Walk-through exhibits with no line are left out, as are restaurants.
    public static func rows(from attractions: [LiveAttraction], filter: ParkBoardFilter = ParkBoardFilter()) -> [LiveAttraction] {
        let candidates = attractions.filter { attraction in
            if let parkID = filter.parkID, attraction.parkID != parkID { return false }
            switch attraction.kind {
            case .ride:
                if attraction.status == .operating { return attraction.hasStandbyQueue }
                return filter.includeNotOperating
            case .show:
                return filter.includeShowsWithWaits && attraction.currentWait != nil
            case .dining, .other:
                return false
            }
        }
        return candidates.sorted { precedes($0, $1, sort: filter.sort) }
    }

    /// The attractions with the given identifiers, in board order. Unknown identifiers are skipped.
    public static func favorites(
        from attractions: [LiveAttraction],
        ids: Set<String>,
        sort: RideSort = .longestWait
    ) -> [LiveAttraction] {
        attractions.filter { ids.contains($0.id) }.sorted { precedes($0, $1, sort: sort) }
    }

    public static func pulse(for parkID: String, in attractions: [LiveAttraction]) -> ParkPulse {
        let rides = attractions.filter { $0.parkID == parkID && $0.kind == .ride }
        let reporting = rides.filter { $0.currentWait != nil }
        let waits = reporting.compactMap(\.currentWait)
        let average = waits.isEmpty ? nil : Int((Double(waits.reduce(0, +)) / Double(waits.count)).rounded())
        return ParkPulse(
            parkID: parkID,
            ridesReporting: reporting.count,
            ridesDown: rides.filter { $0.status == .down }.count,
            averageWait: average,
            longest: reporting.max { ($0.currentWait ?? 0, $1.name) < ($1.currentWait ?? 0, $0.name) }
        )
    }

    /// Running rides with a number come first, then running rides without one, then
    /// rides that are down, then closed ones. Ties fall back to the name.
    private static func precedes(_ lhs: LiveAttraction, _ rhs: LiveAttraction, sort: RideSort) -> Bool {
        if sort == .name { return nameOrder(lhs, rhs) }
        let leftRank = rank(lhs), rightRank = rank(rhs)
        if leftRank != rightRank { return leftRank < rightRank }
        if let left = lhs.currentWait, let right = rhs.currentWait, left != right {
            return sort == .longestWait ? left > right : left < right
        }
        return nameOrder(lhs, rhs)
    }

    private static func rank(_ attraction: LiveAttraction) -> Int {
        switch attraction.status {
        case .operating: attraction.standbyWait == nil ? 1 : 0
        case .down: 2
        case .unknown: 3
        case .closed: 4
        case .refurbishment: 5
        }
    }

    private static func nameOrder(_ lhs: LiveAttraction, _ rhs: LiveAttraction) -> Bool {
        switch lhs.name.localizedCaseInsensitiveCompare(rhs.name) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: lhs.id < rhs.id
        }
    }
}

/// The Orlando parks Aurora starts with. Families pick their own in Settings.
public enum ParkCatalog {
    public static let waltDisneyWorld = ParkDestination(
        id: "e957da41-3552-4cf6-b636-5babc5cbc4e5",
        name: "Walt Disney World Resort",
        parks: [
            ParkReference(id: "75ea578a-adc8-4116-a54d-dccb60765ef9", name: "Magic Kingdom Park"),
            ParkReference(id: "47f90d2c-e191-4239-a466-5892ef59a88b", name: "EPCOT"),
            ParkReference(id: "288747d1-8b4f-4a64-867e-ea7c9b27bad8", name: "Disney's Hollywood Studios"),
            ParkReference(id: "1c84a229-8862-4648-9c71-378ddd2c7693", name: "Disney's Animal Kingdom Theme Park"),
        ]
    )

    public static let universalOrlando = ParkDestination(
        id: "89db5d43-c434-4097-b71f-f6869f495a22",
        name: "Universal Orlando Resort",
        parks: [
            ParkReference(id: "eb3f4560-2383-4a36-9152-6b3e5ed6bc57", name: "Universal Studios Florida"),
            ParkReference(id: "267615cc-8943-4c2a-ae2c-5da728ca591f", name: "Universal Islands of Adventure"),
            ParkReference(id: "12dbb85b-265f-44e6-bccf-f1faa17211fc", name: "Universal Epic Universe"),
        ]
    )

    public static let orlando = [waltDisneyWorld, universalOrlando]
}
