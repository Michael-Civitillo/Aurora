import Foundation

/// A watch, warning or advisory from the US National Weather Service.
public struct WeatherAlert: Identifiable, Hashable, Codable, Sendable {
    public enum Severity: Int, Codable, Sendable, Comparable, CaseIterable {
        case unknown = 0
        case minor
        case moderate
        case severe
        case extreme

        public init(nws: String?) {
            self = switch nws?.lowercased() {
            case "extreme": .extreme
            case "severe": .severe
            case "moderate": .moderate
            case "minor": .minor
            default: .unknown
            }
        }

        public static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// The kind of hazard, used to pick an icon.
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case tornado, tropical, thunderstorm, flood, heat, winter, wind, fire, fog, marine, general

        public init(event: String) {
            let name = event.lowercased()
            func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
            self = if has("tornado") {
                .tornado
            } else if has("hurricane", "tropical", "typhoon", "storm surge") {
                .tropical
            } else if has("thunderstorm") {
                .thunderstorm
            } else if has("small craft", "marine", "surf", "rip current", "seas", "spray", "gale") {
                .marine
            } else if has("flood") {
                .flood
            } else if has("heat") {
                .heat
            } else if has("winter", "snow", "blizzard", "ice", "freez", "frost", "wind chill", "cold") {
                .winter
            } else if has("wind") {
                .wind
            } else if has("fire", "red flag") {
                .fire
            } else if has("fog") {
                .fog
            } else {
                .general
            }
        }
    }

    public let id: String
    /// The kind of alert, such as "Tornado Warning".
    public var event: String
    public var headline: String?
    public var severity: Severity
    public var urgency: String?
    /// The places the alert covers, as the weather service words it.
    public var area: String?
    public var onset: Date?
    /// When the hazard is expected to end.
    public var ends: Date?
    /// When this message lapses, which can be before the hazard ends.
    public var expires: Date?
    /// True when the weather service gives no end for the hazard, as with a river flood
    /// "until further notice". `expires` is then only when the next update is due.
    public var isUntilFurtherNotice: Bool
    public var details: String?
    public var instruction: String?
    public var sender: String?

    public init(
        id: String,
        event: String,
        headline: String? = nil,
        severity: Severity,
        urgency: String? = nil,
        area: String? = nil,
        onset: Date? = nil,
        ends: Date? = nil,
        expires: Date? = nil,
        isUntilFurtherNotice: Bool = false,
        details: String? = nil,
        instruction: String? = nil,
        sender: String? = nil
    ) {
        self.id = id
        self.event = event
        self.headline = headline
        self.severity = severity
        self.urgency = urgency
        self.area = area
        self.onset = onset
        self.ends = ends
        self.expires = expires
        self.isUntilFurtherNotice = isUntilFurtherNotice
        self.details = details
        self.instruction = instruction
        self.sender = sender
    }

    public var kind: Kind {
        Kind(event: event)
    }

    /// The end of the hazard, or failing that, of this message: how long the alert is kept.
    /// `timing(at:)` gives the end to show, which is not always this.
    public var lastsUntil: Date? {
        ends ?? expires
    }

    public func isActive(at now: Date) -> Bool {
        lastsUntil.map { $0 > now } ?? true
    }

    public func hasStarted(at now: Date) -> Bool {
        onset.map { $0 <= now } ?? true
    }

    /// When the alert applies, relative to `now`. A hazard "until further notice" has no
    /// end to give, so its message's lapse is not shown as one.
    public func timing(at now: Date) -> AlertTiming {
        if let onset, onset > now {
            return .starts(onset)
        }
        if let ends {
            return .until(ends)
        }
        if let expires, !isUntilFurtherNotice {
            return .until(expires)
        }
        return .ongoing
    }
}

public enum AlertTiming: Hashable, Sendable {
    /// Not yet in effect.
    case starts(Date)
    /// In effect now, until the given time.
    case until(Date)
    /// In effect now, with no end given.
    case ongoing
}

/// Reads and sorts alerts from the National Weather Service API (api.weather.gov).
public enum NWSAlerts {
    /// The service covers the United States and its territories.
    public static let coveredCountryCodes: Set<String> = ["US", "PR", "GU", "VI", "AS", "MP", "UM"]

    public static func covers(_ place: Place) -> Bool {
        if let code = place.countryCode {
            return coveredCountryCodes.contains(code.uppercased())
        }
        return place.country == "United States"
    }

    /// Parses an `alerts/active` response. Tests, drafts, cancellations and alerts
    /// whose hazard has passed are left out.
    public static func parse(_ data: Data) throws -> [WeatherAlert] {
        let dto = try JSONDecoder().decodeFeed(AlertsDTO.self, from: data)
        return dto.features.compactMap(\.value?.properties).compactMap { properties -> WeatherAlert? in
            guard let id = properties.id, let event = properties.event,
                  (properties.status ?? "Actual").lowercased() == "actual",
                  (properties.messageType ?? "Alert").lowercased() != "cancel",
                  (properties.urgency ?? "").lowercased() != "past"
            else { return nil }
            return WeatherAlert(
                id: id,
                event: event,
                headline: properties.headline,
                severity: WeatherAlert.Severity(nws: properties.severity),
                urgency: properties.urgency,
                area: properties.areaDesc,
                onset: (properties.onset ?? properties.effective).flatMap(ISO8601.date(from:)),
                ends: properties.ends.flatMap(ISO8601.date(from:)),
                expires: properties.expires.flatMap(ISO8601.date(from:)),
                isUntilFurtherNotice: properties.ends == nil
                    && (properties.parameters?.value?.vtec ?? []).contains(where: hasNoEnd),
                details: properties.description,
                instruction: properties.instruction,
                sender: properties.senderName
            )
        }
    }

    /// True for a VTEC code whose end time is all zeros, the weather service's way of
    /// saying "until further notice", as in "/O.CON.KMLB.FL.W.0003.000000T0000Z-000000T0000Z/".
    static func hasNoEnd(_ vtec: String) -> Bool {
        vtec.contains("-000000T0000Z")
    }

    /// Alerts still in effect or still to come: most severe first, then those already
    /// under way, then the soonest.
    public static func active(_ alerts: [WeatherAlert], at now: Date) -> [WeatherAlert] {
        alerts
            .filter { $0.isActive(at: now) }
            .sorted { lhs, rhs in
                if lhs.severity != rhs.severity { return lhs.severity > rhs.severity }
                let lhsStarted = lhs.hasStarted(at: now), rhsStarted = rhs.hasStarted(at: now)
                if lhsStarted != rhsStarted { return lhsStarted }
                let lhsOnset = lhs.onset ?? .distantPast, rhsOnset = rhs.onset ?? .distantPast
                if lhsOnset != rhsOnset { return lhsOnset < rhsOnset }
                return lhs.event < rhs.event
            }
    }

    /// The alert to show across the top of the home board: the most pressing active
    /// alert rated severe or extreme. Advisories stay on the weather screen.
    public static func bannerAlert(in alerts: [WeatherAlert], at now: Date) -> WeatherAlert? {
        active(alerts, at: now).first { $0.severity >= .severe }
    }
}

/// Fetches active alerts for a place.
public struct NWSAlertsClient: Sendable {
    public static let activeURL = URL(string: "https://api.weather.gov/alerts/active")!

    private let http: any HTTPClient

    public init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// Alerts covering the place, or none for places outside the service's area.
    public func alerts(for place: Place) async throws -> [WeatherAlert] {
        guard NWSAlerts.covers(place) else { return [] }
        let data = try await http.get(Self.request(for: place)).successBody()
        return try NWSAlerts.parse(data)
    }

    static func request(for place: Place) -> URL {
        func coordinate(_ value: Double) -> String {
            String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), value)
        }
        var components = URLComponents(url: activeURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "point", value: "\(coordinate(place.latitude)),\(coordinate(place.longitude))"),
        ]
        return components.url!
    }
}

// MARK: - Wire format

private struct AlertsDTO: Decodable {
    let features: [Lossy<Feature>]

    struct Feature: Decodable {
        let properties: Properties
    }

    struct Properties: Decodable {
        let id: String?
        let event: String?
        let headline: String?
        let severity: String?
        let urgency: String?
        let status: String?
        let messageType: String?
        let areaDesc: String?
        let effective: String?
        let onset: String?
        let ends: String?
        let expires: String?
        let description: String?
        let instruction: String?
        let senderName: String?
        /// Lossy, so odd extra details never cost the alert itself.
        let parameters: Lossy<Parameters>?
    }

    struct Parameters: Decodable {
        let vtec: [String]?

        enum CodingKeys: String, CodingKey {
            case vtec = "VTEC"
        }
    }
}
