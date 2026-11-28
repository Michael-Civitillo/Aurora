import Foundation

/// A resort that groups one or more parks, such as Walt Disney World.
public struct ParkDestination: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var parks: [ParkReference]

    public init(id: String, name: String, parks: [ParkReference]) {
        self.id = id
        self.name = name
        self.parks = parks
    }
}

/// A park's identifier and name, enough to list it and ask for its data.
public struct ParkReference: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public enum AttractionKind: String, Codable, Sendable, CaseIterable {
    case ride
    case show
    case dining
    case other
}

public enum OperatingStatus: String, Codable, Sendable, CaseIterable {
    case operating
    /// Temporarily stopped and expected back today.
    case down
    case closed
    case refurbishment
    case unknown
}

/// A window in which a guest holding a return time may come back to ride.
public struct ReturnWindow: Hashable, Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case available
        /// Full for now; more may be released later.
        case temporarilyFull
        case finished
        case unknown
    }

    public var state: State
    public var start: Date?
    public var end: Date?
    /// Price in the smallest currency unit (cents) when the return time is sold, as with Lightning Lane Single Pass.
    public var priceMinorUnits: Int?
    public var currencyCode: String?
    public var formattedPrice: String?

    public init(
        state: State,
        start: Date? = nil,
        end: Date? = nil,
        priceMinorUnits: Int? = nil,
        currencyCode: String? = nil,
        formattedPrice: String? = nil
    ) {
        self.state = state
        self.start = start
        self.end = end
        self.priceMinorUnits = priceMinorUnits
        self.currencyCode = currencyCode
        self.formattedPrice = formattedPrice
    }
}

/// A predicted wait for one hour of the current day.
public struct WaitForecastPoint: Hashable, Codable, Sendable {
    public var time: Date
    public var waitMinutes: Int

    public init(time: Date, waitMinutes: Int) {
        self.time = time
        self.waitMinutes = waitMinutes
    }
}

/// A start and optional end, used for showtimes.
public struct TimeSpan: Hashable, Codable, Sendable {
    public var start: Date
    public var end: Date?
    public var label: String?

    public init(start: Date, end: Date? = nil, label: String? = nil) {
        self.start = start
        self.end = end
        self.label = label
    }
}

/// The current state of one ride, show or restaurant.
public struct LiveAttraction: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var kind: AttractionKind
    /// Nil for entries that sit outside any park, such as resort hotels.
    public var parkID: String?
    public var status: OperatingStatus
    /// True when the feed lists a standby line, even if it gives no number for it.
    public var hasStandbyQueue: Bool
    public var standbyWait: Int?
    public var singleRiderWait: Int?
    /// A free return time, such as a virtual queue.
    public var returnTime: ReturnWindow?
    /// A purchased return time, such as Lightning Lane Single Pass.
    public var paidReturnTime: ReturnWindow?
    public var forecast: [WaitForecastPoint]
    public var showtimes: [TimeSpan]
    public var lastUpdated: Date?

    public init(
        id: String,
        name: String,
        kind: AttractionKind,
        parkID: String?,
        status: OperatingStatus,
        hasStandbyQueue: Bool = false,
        standbyWait: Int? = nil,
        singleRiderWait: Int? = nil,
        returnTime: ReturnWindow? = nil,
        paidReturnTime: ReturnWindow? = nil,
        forecast: [WaitForecastPoint] = [],
        showtimes: [TimeSpan] = [],
        lastUpdated: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.parkID = parkID
        self.status = status
        self.hasStandbyQueue = hasStandbyQueue
        self.standbyWait = standbyWait
        self.singleRiderWait = singleRiderWait
        self.returnTime = returnTime
        self.paidReturnTime = paidReturnTime
        self.forecast = forecast
        self.showtimes = showtimes
        self.lastUpdated = lastUpdated
    }

    /// The posted wait, but only while the attraction is running.
    public var currentWait: Int? {
        status == .operating ? standbyWait : nil
    }
}

/// Everything the feed reports for one destination at one moment.
public struct DestinationLive: Hashable, Codable, Sendable {
    public var destinationID: String
    public var name: String
    public var timeZoneID: String?
    public var attractions: [LiveAttraction]
    /// When this device received the data.
    public var fetchedAt: Date

    public init(destinationID: String, name: String, timeZoneID: String?, attractions: [LiveAttraction], fetchedAt: Date) {
        self.destinationID = destinationID
        self.name = name
        self.timeZoneID = timeZoneID
        self.attractions = attractions
        self.fetchedAt = fetchedAt
    }

    public var timeZone: TimeZone {
        timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .gmt
    }
}

/// One line of a park's calendar: regular hours, early entry, or a ticketed event.
public struct ParkHours: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case operating
        case ticketedEvent
        case extraHours
        case info
        case other
    }

    public var day: LocalDay
    public var kind: Kind
    public var opens: Date
    public var closes: Date
    /// The feed's own description, such as "Early Entry".
    public var label: String?
    /// The day's price of the pass for skipping lines, such as Disney's Lightning Lane
    /// Multi Pass. Parks charge more on the days they expect crowds.
    public var passPrice: PassPrice?

    public init(day: LocalDay, kind: Kind, opens: Date, closes: Date, label: String? = nil, passPrice: PassPrice? = nil) {
        self.day = day
        self.kind = kind
        self.opens = opens
        self.closes = closes
        self.label = label
        self.passPrice = passPrice
    }
}

/// What a park charges on one day for its pass to skip lines.
public struct PassPrice: Hashable, Codable, Sendable {
    /// The pass's name, such as "Lightning Lane Multi Pass".
    public var name: String
    /// The price in cents, or the smallest unit of `currencyCode`.
    public var minorUnits: Int
    public var currencyCode: String?

    public init(name: String, minorUnits: Int, currencyCode: String? = nil) {
        self.name = name
        self.minorUnits = minorUnits
        self.currencyCode = currencyCode
    }
}

/// A park's published hours for the coming weeks.
public struct ParkSchedule: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var timeZoneID: String?
    public var entries: [ParkHours]

    public init(id: String, name: String, timeZoneID: String?, entries: [ParkHours]) {
        self.id = id
        self.name = name
        self.timeZoneID = timeZoneID
        self.entries = entries
    }

    public var timeZone: TimeZone {
        timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .gmt
    }

    /// The park's own date at `date`.
    public func parkDay(at date: Date) -> LocalDay {
        LocalDay(date, in: timeZone)
    }

    /// Regular opening hours on `day`, or nil when the park publishes none.
    public func operatingHours(on day: LocalDay) -> ParkHours? {
        entries.first { $0.day == day && $0.kind == .operating }
    }

    /// The regular hours that count as today's at `date`: the ones the park is open in,
    /// which belong to the day before when the park closes after midnight, otherwise the
    /// hours of the park's own date.
    public func currentOperatingHours(at date: Date) -> ParkHours? {
        entries.first { $0.kind == .operating && $0.opens <= date && date < $0.closes }
            ?? operatingHours(on: parkDay(at: date))
    }

    /// Early entry, extended evenings and ticketed events on `day`, earliest first.
    public func extras(on day: LocalDay) -> [ParkHours] {
        entries.filter { $0.day == day && $0.kind != .operating }.sorted { $0.opens < $1.opens }
    }

    /// Early entry on `day`: extra hours that begin before the park opens. Disney lists
    /// it as a ticketed event called "Early Entry", other parks as extra hours.
    public func earlyEntry(on day: LocalDay) -> ParkHours? {
        guard let hours = operatingHours(on: day) else { return nil }
        return extras(on: day).first { extra in
            extra.opens < hours.opens
                && (extra.kind == .extraHours || (extra.label ?? "").localizedCaseInsensitiveContains("early"))
        }
    }

    /// Separately ticketed events on `day`, such as a holiday party. Early entry is not one.
    public func ticketedEvents(on day: LocalDay) -> [ParkHours] {
        let early = earlyEntry(on: day)
        return extras(on: day).filter { $0.kind == .ticketedEvent && $0 != early }
    }

    /// Whether `date` falls inside regular operating hours.
    public func isOpen(at date: Date) -> Bool {
        entries.contains { $0.kind == .operating && $0.opens <= date && date < $0.closes }
    }
}

/// Supplies park data. `ThemeParksWikiClient` is the stock implementation; another
/// feed can be dropped in by conforming to this protocol.
public protocol ParksProvider: Sendable {
    func destinations() async throws -> [ParkDestination]
    func live(destinationID: String) async throws -> DestinationLive
    func schedules(destinationID: String) async throws -> [ParkSchedule]
    /// Where a park is, for its own weather forecast.
    func location(ofPark id: String) async throws -> ParkLocation
}
