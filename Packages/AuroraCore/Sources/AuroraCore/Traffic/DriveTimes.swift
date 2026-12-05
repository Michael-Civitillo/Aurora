import Foundation

/// A drive from home to a park as Apple Maps estimates it right now, with traffic.
public struct DriveEstimate: Hashable, Codable, Sendable {
    public var parkID: String
    public var seconds: TimeInterval
    public var meters: Double
    public var fetchedAt: Date

    public init(parkID: String, seconds: TimeInterval, meters: Double, fetchedAt: Date) {
        self.parkID = parkID
        self.seconds = seconds
        self.meters = meters
        self.fetchedAt = fetchedAt
    }

    /// Whole minutes, never less than one.
    public var minutes: Int {
        max(1, Int((seconds / 60).rounded()))
    }
}

/// How much slower than usual a drive is.
public enum TrafficLevel: String, Codable, Sendable {
    case clear
    case slow
    case heavy

    /// A drive is slow from four minutes and 15% over its usual time, and heavy from ten
    /// minutes and 40% over, so a short hop does not turn red over a minute or two.
    public static func of(seconds: TimeInterval, usual: TimeInterval?) -> TrafficLevel {
        guard let usual, usual > 0 else { return .clear }
        let delay = seconds - usual
        if delay >= max(10 * 60, usual * 0.4) { return .heavy }
        if delay >= max(4 * 60, usual * 0.15) { return .slow }
        return .clear
    }
}

/// The usual drive to each park: the quickest one seen from this home, which is close to
/// the drive with no traffic. It sharpens as the hub watches the roads, and starts over
/// when home moves.
public struct DriveBaseline: Hashable, Codable, Sendable {
    /// Where the drives were measured from, to about a hundred meters.
    public var homeKey: String?
    /// The quickest drive seen, in seconds, by park identifier.
    public var fastest: [String: TimeInterval]

    public init(homeKey: String? = nil, fastest: [String: TimeInterval] = [:]) {
        self.homeKey = homeKey
        self.fastest = fastest
    }

    /// A key for a home's location, the same for anywhere within about a hundred meters.
    public static func key(latitude: Double, longitude: Double) -> String {
        String(format: "%.3f,%.3f", latitude, longitude)
    }

    /// Notes a drive measured from `home`.
    public mutating func record(_ estimate: DriveEstimate, homeKey home: String) {
        if homeKey != home {
            homeKey = home
            fastest = [:]
        }
        guard estimate.seconds > 0 else { return }
        fastest[estimate.parkID] = min(fastest[estimate.parkID] ?? .infinity, estimate.seconds)
    }

    /// The usual drive to a park from `home`, once one has been seen.
    public func usual(for parkID: String, homeKey home: String) -> TimeInterval? {
        homeKey == home ? fastest[parkID] : nil
    }
}

/// Drive times in words.
public enum DriveText {
    /// "24 min" or "1 hr 5 min".
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }

    /// "24 minute" or "1 hour 5 minute", to go before "drive".
    public static func spokenLength(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        guard minutes >= 60 else { return "\(minutes) minute" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) hour" : "\(hours) hour \(rest) minute"
    }

    /// "9 min slower than usual", or nil when the drive is about as quick as usual.
    public static func delay(seconds: TimeInterval, usual: TimeInterval?) -> String? {
        guard let usual, TrafficLevel.of(seconds: seconds, usual: usual) != .clear else { return nil }
        return "\(duration(seconds - usual)) slower than usual"
    }

    /// "18 mi", "29 km" or "0.4 mi". Under ten it keeps a decimal, so a short drive never
    /// reads as none.
    public static func distance(_ meters: Double, in units: UnitSystem) -> String {
        let (value, unit) = switch units {
        case .us: (meters / 1609.344, "mi")
        case .metric: (meters / 1000, "km")
        }
        guard value < 9.95 else { return "\(Int(value.rounded())) \(unit)" }
        return String(format: "%.1f", max(0.1, value)) + " \(unit)"
    }
}

extension SpokenAnswers {
    /// "The drive to Magic Kingdom takes about 24 minutes right now, 9 minutes longer than usual."
    /// With `fromHome` it begins "From home, the drive to", for a device that may be
    /// somewhere else.
    public static func drive(parkName: String, seconds: TimeInterval, usual: TimeInterval?, fromHome: Bool = false) -> String {
        let name = spokenName(ParkDayFinder.shortName(parkName))
        let minutes = max(1, Int((seconds / 60).rounded()))
        var answer = "\(fromHome ? "From home, the" : "The") drive to \(name) takes about \(minutes == 1 ? "a minute" : "\(minutes) minutes") right now"
        if let usual, TrafficLevel.of(seconds: seconds, usual: usual) != .clear {
            let extra = max(1, Int(((seconds - usual) / 60).rounded()))
            answer += ", \(extra) \(extra == 1 ? "minute" : "minutes") longer than usual"
        }
        return answer + "."
    }
}
