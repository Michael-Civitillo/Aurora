import Foundation

/// Reads live waits and park hours from the community-run ThemeParks.wiki API.
///
/// The service is free, needs no key, and is not affiliated with any park operator.
/// It caches responses for about a minute, so polling faster than that gains nothing.
public struct ThemeParksWikiClient: ParksProvider {
    public static let defaultBaseURL = URL(string: "https://api.themeparks.wiki/v1")!

    let http: any HTTPClient
    let baseURL: URL

    public init(http: any HTTPClient = URLSessionHTTPClient(), baseURL: URL = ThemeParksWikiClient.defaultBaseURL) {
        self.http = http
        self.baseURL = baseURL
    }

    public func destinations() async throws -> [ParkDestination] {
        let data = try await http.get(baseURL.appendingPathComponent("destinations")).successBody()
        return try ThemeParksWiki.parseDestinations(data)
    }

    public func live(destinationID: String) async throws -> DestinationLive {
        let data = try await http.get(entityURL(destinationID, "live")).successBody()
        return try ThemeParksWiki.parseLive(data, fetchedAt: Date())
    }

    public func schedules(destinationID: String) async throws -> [ParkSchedule] {
        let data = try await http.get(entityURL(destinationID, "schedule")).successBody()
        return try ThemeParksWiki.parseSchedules(data)
    }

    private func entityURL(_ id: String, _ resource: String) -> URL {
        baseURL.appendingPathComponent("entity").appendingPathComponent(id).appendingPathComponent(resource)
    }
}

/// Turns ThemeParks.wiki JSON into Aurora's models. Kept apart from the network
/// client so recorded responses can be parsed in tests.
public enum ThemeParksWiki {
    public static func parseDestinations(_ data: Data) throws -> [ParkDestination] {
        let dto = try JSONDecoder().decodeFeed(DestinationsDTO.self, from: data)
        return dto.destinations
            .compactMap(\.value)
            .map { destination in
                ParkDestination(
                    id: destination.id,
                    name: destination.name,
                    parks: (destination.parks ?? []).compactMap(\.value).map { ParkReference(id: $0.id, name: $0.name) }
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func parseLive(_ data: Data, fetchedAt: Date) throws -> DestinationLive {
        let dto = try JSONDecoder().decodeFeed(LiveDTO.self, from: data)
        let attractions = (dto.liveData ?? []).compactMap(\.value).map(attraction(from:))
        return DestinationLive(
            destinationID: dto.id,
            name: dto.name,
            timeZoneID: dto.timezone,
            attractions: attractions,
            fetchedAt: fetchedAt
        )
    }

    /// Parses the schedule of a destination (one entry per park) or of a single park.
    public static func parseSchedules(_ data: Data) throws -> [ParkSchedule] {
        let dto = try JSONDecoder().decodeFeed(ScheduleDTO.self, from: data)
        if let parks = dto.parks {
            return parks.compactMap(\.value).map { park in
                ParkSchedule(
                    id: park.id,
                    name: park.name,
                    timeZoneID: park.timezone ?? dto.timezone,
                    entries: hours(from: park.schedule)
                )
            }
        }
        return [ParkSchedule(id: dto.id, name: dto.name, timeZoneID: dto.timezone, entries: hours(from: dto.schedule))]
    }

    // MARK: Mapping

    private static func attraction(from entry: LiveDTO.Entry) -> LiveAttraction {
        let queue = entry.queue
        return LiveAttraction(
            id: entry.id,
            name: entry.name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind(entry.entityType),
            parkID: entry.parkId,
            status: status(entry.status),
            hasStandbyQueue: queue?.standby != nil,
            standbyWait: validWait(queue?.standby?.waitTime),
            singleRiderWait: validWait(queue?.singleRider?.waitTime),
            returnTime: queue?.returnTime.map { returnWindow($0, price: nil) },
            paidReturnTime: queue?.paidReturnTime.map { returnWindow($0, price: $0.price) },
            forecast: (entry.forecast ?? []).compactMap(\.value).compactMap { point in
                guard let time = point.time.flatMap(ISO8601.date(from:)), let wait = validWait(point.waitTime) else { return nil }
                return WaitForecastPoint(time: time, waitMinutes: wait)
            },
            showtimes: (entry.showtimes ?? []).compactMap(\.value).compactMap { span in
                guard let start = span.startTime.flatMap(ISO8601.date(from:)) else { return nil }
                return TimeSpan(start: start, end: span.endTime.flatMap(ISO8601.date(from:)), label: span.type)
            },
            lastUpdated: entry.lastUpdated.flatMap(ISO8601.date(from:))
        )
    }

    /// Waits are whole minutes from zero to a day; anything else is treated as missing.
    private static func validWait(_ number: LenientNumber?) -> Int? {
        guard let minutes = number?.rounded, (0...1440).contains(minutes) else { return nil }
        return minutes
    }

    private static func kind(_ entityType: String?) -> AttractionKind {
        switch entityType?.uppercased() {
        case "ATTRACTION": .ride
        case "SHOW": .show
        case "RESTAURANT": .dining
        default: .other
        }
    }

    private static func status(_ status: String?) -> OperatingStatus {
        switch status?.uppercased() {
        case "OPERATING": .operating
        case "DOWN": .down
        case "CLOSED": .closed
        case "REFURBISHMENT": .refurbishment
        default: .unknown
        }
    }

    private static func returnWindow(_ dto: LiveDTO.ReturnTime, price: LiveDTO.Price?) -> ReturnWindow {
        let state: ReturnWindow.State = switch dto.state?.uppercased() {
        case "AVAILABLE": .available
        case "TEMP_FULL": .temporarilyFull
        case "FINISHED": .finished
        default: .unknown
        }
        return ReturnWindow(
            state: state,
            start: dto.returnStart.flatMap(ISO8601.date(from:)),
            end: dto.returnEnd.flatMap(ISO8601.date(from:)),
            priceMinorUnits: price?.amount?.rounded,
            currencyCode: price?.currency,
            formattedPrice: price?.formatted
        )
    }

    private static func hours(from entries: [Lossy<ScheduleDTO.Entry>]?) -> [ParkHours] {
        (entries ?? []).compactMap(\.value).compactMap { entry in
            guard let day = entry.date.flatMap(LocalDay.init(iso:)),
                  let opens = entry.openingTime.flatMap(ISO8601.date(from:)),
                  let closes = entry.closingTime.flatMap(ISO8601.date(from:))
            else { return nil }
            let kind: ParkHours.Kind = switch entry.type?.uppercased() {
            case "OPERATING": .operating
            case "TICKETED_EVENT": .ticketedEvent
            case "EXTRA_HOURS": .extraHours
            case "INFO": .info
            default: .other
            }
            return ParkHours(
                day: day,
                kind: kind,
                opens: opens,
                closes: closes,
                label: entry.description,
                passPrice: kind == .operating ? passPrice(from: entry.purchases) : nil
            )
        }
    }

    /// The day's price of the park-wide pass for skipping lines: Disney's Lightning Lane
    /// Multi Pass, or a Universal Express pass if the feed lists one. Single-ride passes
    /// and premium passes are left out, since their prices say less about the crowd.
    private static func passPrice(from purchases: [Lossy<ScheduleDTO.Purchase>]?) -> PassPrice? {
        let packages = (purchases ?? []).compactMap(\.value).filter { $0.type?.uppercased() == "PACKAGE" }
        let pass = packages.first { ($0.name ?? "").localizedCaseInsensitiveContains("Multi Pass") }
            ?? packages.first { purchase in
                let name = purchase.name ?? ""
                return name.localizedCaseInsensitiveContains("Express") && !name.localizedCaseInsensitiveContains("Unlimited")
            }
        guard let pass, let name = pass.name, let amount = pass.price?.amount?.rounded, amount > 0 else { return nil }
        return PassPrice(name: name, minorUnits: amount, currencyCode: pass.price?.currency)
    }
}

// MARK: - Wire format

private struct DestinationsDTO: Decodable {
    let destinations: [Lossy<Destination>]

    struct Destination: Decodable {
        let id: String
        let name: String
        let parks: [Lossy<Park>]?
    }

    struct Park: Decodable {
        let id: String
        let name: String
    }
}

private struct LiveDTO: Decodable {
    let id: String
    let name: String
    let timezone: String?
    let liveData: [Lossy<Entry>]?

    struct Entry: Decodable {
        let id: String
        let name: String
        let entityType: String?
        let parkId: String?
        let status: String?
        let lastUpdated: String?
        let queue: Queue?
        let showtimes: [Lossy<Span>]?
        let forecast: [Lossy<Forecast>]?
    }

    struct Queue: Decodable {
        let standby: Wait?
        let singleRider: Wait?
        let returnTime: ReturnTime?
        let paidReturnTime: ReturnTime?

        enum CodingKeys: String, CodingKey {
            case standby = "STANDBY"
            case singleRider = "SINGLE_RIDER"
            case returnTime = "RETURN_TIME"
            case paidReturnTime = "PAID_RETURN_TIME"
        }
    }

    struct Wait: Decodable {
        let waitTime: LenientNumber?
    }

    struct ReturnTime: Decodable {
        let state: String?
        let returnStart: String?
        let returnEnd: String?
        let price: Price?
    }

    struct Price: Decodable {
        let amount: LenientNumber?
        let currency: String?
        let formatted: String?
    }

    struct Span: Decodable {
        let type: String?
        let startTime: String?
        let endTime: String?
    }

    struct Forecast: Decodable {
        let time: String?
        let waitTime: LenientNumber?
    }
}

private struct ScheduleDTO: Decodable {
    let id: String
    let name: String
    let timezone: String?
    let schedule: [Lossy<Entry>]?
    let parks: [Lossy<Park>]?

    struct Park: Decodable {
        let id: String
        let name: String
        let timezone: String?
        let schedule: [Lossy<Entry>]?
    }

    struct Entry: Decodable {
        let date: String?
        let type: String?
        let openingTime: String?
        let closingTime: String?
        let description: String?
        let purchases: [Lossy<Purchase>]?
    }

    struct Purchase: Decodable {
        let name: String?
        let type: String?
        let price: Price?
    }

    struct Price: Decodable {
        let amount: LenientNumber?
        let currency: String?
    }
}
