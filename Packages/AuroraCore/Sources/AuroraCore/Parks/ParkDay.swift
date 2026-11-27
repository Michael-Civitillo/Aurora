import Foundation

/// A day the family has planned at a park, found in their calendar.
public struct ParkDay: Hashable, Sendable {
    public var park: FollowedPark
    public var day: LocalDay
    /// The calendar event that named the park, such as "Magic Kingdom day".
    public var eventTitle: String

    public init(park: FollowedPark, day: LocalDay, eventTitle: String) {
        self.park = park
        self.day = day
        self.eventTitle = eventTitle
    }
}

/// Finds park visits in calendar events by the names people actually write.
public enum ParkDayFinder {
    /// Names a park goes by, longest first: "Disney's Hollywood Studios" is also
    /// "Hollywood Studios", and "Magic Kingdom Park" is also "Magic Kingdom".
    /// Shortened names keep at least two words, so "Studios" alone matches nothing.
    public static func aliases(for parkName: String) -> [String] {
        let full = RideDirectory.normalize(parkName)
        guard !full.isEmpty else { return [] }
        var names: Set<String> = [full]
        for prefix in ["disneys ", "disney ", "universal "] where full.hasPrefix(prefix) {
            names.insert(String(full.dropFirst(prefix.count)))
        }
        for name in names {
            for suffix in [" theme park", " water park", " park", " florida"] where name.hasSuffix(suffix) {
                names.insert(String(name.dropLast(suffix.count)))
            }
        }
        return names
            .filter { $0 == full || ($0.split(separator: " ").count >= 2 && $0.count >= 5) }
            .sorted { ($0.count, $0) > ($1.count, $1) }
    }

    /// A park's everyday name, for speech and headings: "Magic Kingdom" rather than
    /// "Magic Kingdom Park", "Hollywood Studios" rather than "Disney's Hollywood Studios".
    public static func shortName(_ parkName: String) -> String {
        var name = parkName.trimmingCharacters(in: .whitespaces)
        for prefix in ["Disney's ", "Disney\u{2019}s "] where name.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        if name.hasPrefix("Universal "), !name.dropFirst("Universal ".count).hasPrefix("Studios") {
            name = String(name.dropFirst("Universal ".count))
        }
        for suffix in [" Theme Park", " Water Park", " Park", " Florida"] where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        return name.isEmpty ? parkName : name
    }

    /// The followed park a title names. When it names several, the one mentioned first wins.
    public static func park(mentionedIn title: String, among parks: [FollowedPark]) -> FollowedPark? {
        let text = " " + RideDirectory.normalize(title) + " "
        var best: (position: Int, length: Int, park: FollowedPark)?
        for park in parks {
            for alias in aliases(for: park.name) {
                guard let range = text.range(of: " " + alias + " ") else { continue }
                let position = text.distance(from: text.startIndex, to: range.lowerBound)
                if best == nil || position < best!.position || (position == best!.position && alias.count > best!.length) {
                    best = (position, alias.count, park)
                }
            }
        }
        return best?.park
    }

    /// The park visit planned for `day`. Only all-day events and events of three hours
    /// or more count, so "Book Magic Kingdom dining" is not mistaken for a park day.
    public static func parkDay(on day: LocalDay, events: [AgendaEvent], parks: [FollowedPark], timeZone: TimeZone) -> ParkDay? {
        events
            .filter { event in
                let span = Agenda.daySpan(of: event, timeZone: timeZone)
                return span.first <= day && day <= span.last
                    && (event.isAllDay || event.end.timeIntervalSince(event.start) >= 3 * 3600)
            }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title) }
            .lazy
            .compactMap { event in
                park(mentionedIn: event.title, among: parks).map { ParkDay(park: $0, day: day, eventTitle: event.title) }
            }
            .first
    }
}

/// The park day the hub features right now.
public struct FeaturedParkDay: Hashable, Sendable {
    public var parkDay: ParkDay
    /// True for the evening-before preview.
    public var isTomorrow: Bool

    public init(parkDay: ParkDay, isTomorrow: Bool) {
        self.parkDay = parkDay
        self.isTomorrow = isTomorrow
    }
}

extension ParkDayFinder {
    /// The evening preview of tomorrow's park day starts at 5 PM.
    public static let previewStartMinute = 17 * 60

    /// The park day to feature at `now`. Today's visit is featured all day, unless the
    /// park has closed for the night and tomorrow is a park day too. From 5 PM, the
    /// evening before a visit gets a preview of it.
    ///
    /// `closing` gives the closing time of a day's park, when its hours are known.
    public static func featured(
        at now: Date,
        events: [AgendaEvent],
        parks: [FollowedPark],
        timeZone: TimeZone,
        closing: (ParkDay) -> Date? = { _ in nil }
    ) -> FeaturedParkDay? {
        let today = LocalDay(now, in: timeZone)
        let isEvening = NightSchedule.minuteOfDay(for: now, in: timeZone) >= previewStartMinute
        let tomorrow = isEvening ? parkDay(on: today.adding(days: 1), events: events, parks: parks, timeZone: timeZone) : nil
        if let current = parkDay(on: today, events: events, parks: parks, timeZone: timeZone) {
            let hasClosed = closing(current).map { now >= $0 } ?? false
            if hasClosed, let tomorrow {
                return FeaturedParkDay(parkDay: tomorrow, isTomorrow: true)
            }
            return FeaturedParkDay(parkDay: current, isTomorrow: false)
        }
        return tomorrow.map { FeaturedParkDay(parkDay: $0, isTomorrow: true) }
    }
}

/// A performance worth planning a day around.
public struct Performance: Hashable, Sendable {
    public var name: String
    public var time: Date

    public init(name: String, time: Date) {
        self.name = name
        self.time = time
    }
}

public enum ShowSchedule {
    /// The day's headline shows in a park: parades, and evening shows that play once or
    /// twice, such as fireworks. Character meets and the street performers who play all
    /// day are left out.
    public static func headliners(in attractions: [LiveAttraction], parkID: String, on day: LocalDay, timeZone: TimeZone) -> [Performance] {
        var performances: [Performance] = []
        for show in attractions where show.kind == .show && show.parkID == parkID {
            let name = show.name.trimmingCharacters(in: .whitespaces)
            guard !name.lowercased().hasPrefix("meet ") else { continue }
            let times = show.showtimes
                .filter { ($0.label ?? "").lowercased() != "operating" && LocalDay($0.start, in: timeZone) == day }
                .map(\.start)
            guard !times.isEmpty else { continue }
            let isParade = name.lowercased().contains("parade")
            let isEveningShow = times.count <= 2
                && times.allSatisfy { NightSchedule.minuteOfDay(for: $0, in: timeZone) >= 18 * 60 }
            guard isParade || isEveningShow else { continue }
            performances += times.map { Performance(name: name, time: $0) }
        }
        return performances.sorted { ($0.time, $0.name) < ($1.time, $1.name) }
    }
}

/// One show and every time it plays that day.
public struct ShowTimes: Hashable, Sendable {
    public var name: String
    public var times: [Date]

    public init(name: String, times: [Date]) {
        self.name = name
        self.times = times
    }
}

extension ShowSchedule {
    /// Performances gathered by show, in order of each show's first performance, so a
    /// parade that runs twice reads as one line with two times.
    public static func grouped(_ performances: [Performance]) -> [ShowTimes] {
        var names: [String] = []
        var times: [String: [Date]] = [:]
        for performance in performances.sorted(by: { ($0.time, $0.name) < ($1.time, $1.name) }) {
            if times[performance.name] == nil {
                names.append(performance.name)
            }
            times[performance.name, default: []].append(performance.time)
        }
        return names.map { ShowTimes(name: $0, times: times[$0] ?? []) }
    }
}

/// Where a park is, for its own weather forecast.
public struct ParkLocation: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var timeZoneID: String?

    public init(id: String, name: String, latitude: Double, longitude: Double, timeZoneID: String?) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.timeZoneID = timeZoneID
    }

    /// The park as a weather place.
    public var place: Place {
        Place(id: "park-\(id)", name: name, latitude: latitude, longitude: longitude, timeZoneID: timeZoneID)
    }
}

extension ThemeParksWiki {
    /// Parses an `entity/{id}` response.
    public static func parseLocation(_ data: Data) throws -> ParkLocation {
        let dto = try JSONDecoder().decodeFeed(EntityDTO.self, from: data)
        guard let latitude = dto.location?.latitude?.value, let longitude = dto.location?.longitude?.value else {
            throw FeedError.unreadable("The park has no location.")
        }
        return ParkLocation(id: dto.id, name: dto.name, latitude: latitude, longitude: longitude, timeZoneID: dto.timezone)
    }
}

extension ThemeParksWikiClient {
    /// Where a park is and its time zone.
    public func location(ofPark id: String) async throws -> ParkLocation {
        let data = try await http.get(baseURL.appendingPathComponent("entity").appendingPathComponent(id)).successBody()
        return try ThemeParksWiki.parseLocation(data)
    }
}

private struct EntityDTO: Decodable {
    let id: String
    let name: String
    let timezone: String?
    let location: Location?

    struct Location: Decodable {
        let latitude: LenientNumber?
        let longitude: LenientNumber?
    }
}
