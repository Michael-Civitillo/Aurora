import Foundation

/// Somewhere the family wants a forecast for.
public struct Place: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    /// State or province.
    public var region: String?
    public var country: String?
    /// Two-letter country code, such as "US".
    public var countryCode: String?
    public var latitude: Double
    public var longitude: Double
    public var timeZoneID: String?

    public init(
        id: String? = nil,
        name: String,
        region: String? = nil,
        country: String? = nil,
        countryCode: String? = nil,
        latitude: Double,
        longitude: Double,
        timeZoneID: String? = nil
    ) {
        self.id = id ?? "\(latitude),\(longitude)"
        self.name = name
        self.region = region
        self.country = country
        self.countryCode = countryCode
        self.latitude = latitude
        self.longitude = longitude
        self.timeZoneID = timeZoneID
    }

    /// "Florida, United States", or whichever parts are known.
    public var subtitle: String {
        [region, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// How far another place is as the crow flies, in meters, which is near enough on a globe
    /// taken to be round.
    public func distance(to other: Place) -> Double {
        let (here, there) = (latitude * .pi / 180, other.latitude * .pi / 180)
        let across = (other.longitude - longitude) * .pi / 180
        let halfChord = pow(sin((there - here) / 2), 2) + cos(here) * cos(there) * pow(sin(across / 2), 2)
        return 2 * 6_371_000 * asin(min(1, halfChord.squareRoot()))
    }

    public static let orlando = Place(
        id: "om-4167147",
        name: "Orlando",
        region: "Florida",
        country: "United States",
        countryCode: "US",
        latitude: 28.53834,
        longitude: -81.37924,
        timeZoneID: "America/New_York"
    )
}

/// Sky conditions, simplified from the WMO weather codes forecasts use.
public enum WeatherCondition: String, Codable, Sendable, CaseIterable {
    case clear
    case mostlyClear
    case partlyCloudy
    case overcast
    case fog
    case drizzle
    case freezingDrizzle
    case rain
    case heavyRain
    case freezingRain
    case snow
    case heavySnow
    case showers
    case heavyShowers
    case snowShowers
    case thunderstorm
    case thunderstormWithHail
    case unknown

    /// Maps a WMO weather interpretation code (the `weather_code` field) to a condition.
    public init(wmoCode: Int) {
        self = switch wmoCode {
        case 0: .clear
        case 1: .mostlyClear
        case 2: .partlyCloudy
        case 3: .overcast
        case 45, 48: .fog
        case 51, 53, 55: .drizzle
        case 56, 57: .freezingDrizzle
        case 61, 63: .rain
        case 65: .heavyRain
        case 66, 67: .freezingRain
        case 71, 73, 77: .snow
        case 75: .heavySnow
        case 80, 81: .showers
        case 82: .heavyShowers
        case 85, 86: .snowShowers
        case 95: .thunderstorm
        case 96, 99: .thunderstormWithHail
        default: .unknown
        }
    }

    public var label: String {
        switch self {
        case .clear: "Clear"
        case .mostlyClear: "Mostly clear"
        case .partlyCloudy: "Partly cloudy"
        case .overcast: "Cloudy"
        case .fog: "Foggy"
        case .drizzle: "Drizzle"
        case .freezingDrizzle: "Freezing drizzle"
        case .rain: "Rain"
        case .heavyRain: "Heavy rain"
        case .freezingRain: "Freezing rain"
        case .snow: "Snow"
        case .heavySnow: "Heavy snow"
        case .showers: "Showers"
        case .heavyShowers: "Heavy showers"
        case .snowShowers: "Snow showers"
        case .thunderstorm: "Thunderstorms"
        case .thunderstormWithHail: "Thunderstorms with hail"
        case .unknown: "Unknown"
        }
    }

    /// The SF Symbol that pictures this condition.
    public func symbolName(isDay: Bool) -> String {
        switch self {
        case .clear, .mostlyClear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .overcast: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .freezingDrizzle, .freezingRain: "cloud.sleet.fill"
        case .rain: "cloud.rain.fill"
        case .heavyRain, .heavyShowers: "cloud.heavyrain.fill"
        case .snow, .heavySnow, .snowShowers: "cloud.snow.fill"
        case .showers: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case .thunderstorm: "cloud.bolt.rain.fill"
        case .thunderstormWithHail: "cloud.hail.fill"
        case .unknown: "questionmark.circle"
        }
    }

    /// An emoji stand-in, for places that cannot draw symbols.
    public func emoji(isDay: Bool) -> String {
        switch self {
        case .clear, .mostlyClear: isDay ? "☀️" : "🌙"
        case .partlyCloudy: isDay ? "⛅️" : "☁️"
        case .overcast: "☁️"
        case .fog: "🌫️"
        case .drizzle, .showers: "🌦️"
        case .rain, .heavyRain, .heavyShowers, .freezingDrizzle, .freezingRain: "🌧️"
        case .snow, .heavySnow, .snowShowers: "🌨️"
        case .thunderstorm, .thunderstormWithHail: "⛈️"
        case .unknown: "❔"
        }
    }

    /// True when something is falling from the sky.
    public var isWet: Bool {
        switch self {
        case .clear, .mostlyClear, .partlyCloudy, .overcast, .fog, .unknown: false
        default: true
        }
    }
}

/// Conditions right now. Values are metric; `WeatherFormat` converts for display.
public struct CurrentWeather: Hashable, Codable, Sendable {
    public var time: Date
    public var temperatureC: Double
    public var feelsLikeC: Double?
    public var humidityPercent: Int?
    public var windKph: Double?
    public var gustKph: Double?
    public var precipitationMm: Double?
    public var condition: WeatherCondition
    public var isDay: Bool

    public init(
        time: Date,
        temperatureC: Double,
        feelsLikeC: Double? = nil,
        humidityPercent: Int? = nil,
        windKph: Double? = nil,
        gustKph: Double? = nil,
        precipitationMm: Double? = nil,
        condition: WeatherCondition,
        isDay: Bool
    ) {
        self.time = time
        self.temperatureC = temperatureC
        self.feelsLikeC = feelsLikeC
        self.humidityPercent = humidityPercent
        self.windKph = windKph
        self.gustKph = gustKph
        self.precipitationMm = precipitationMm
        self.condition = condition
        self.isDay = isDay
    }
}

public struct HourlyWeather: Identifiable, Hashable, Codable, Sendable {
    public var time: Date
    public var temperatureC: Double
    /// Chance of precipitation, 0 to 100.
    public var precipitationChance: Int?
    public var condition: WeatherCondition
    public var isDay: Bool

    public var id: Date { time }

    public init(time: Date, temperatureC: Double, precipitationChance: Int? = nil, condition: WeatherCondition, isDay: Bool) {
        self.time = time
        self.temperatureC = temperatureC
        self.precipitationChance = precipitationChance
        self.condition = condition
        self.isDay = isDay
    }
}

public struct DailyWeather: Identifiable, Hashable, Codable, Sendable {
    public var day: LocalDay
    public var highC: Double
    public var lowC: Double
    /// Highest chance of precipitation during the day, 0 to 100.
    public var precipitationChance: Int?
    public var condition: WeatherCondition
    public var sunrise: Date?
    public var sunset: Date?
    public var uvIndexMax: Double?

    public var id: LocalDay { day }

    public init(
        day: LocalDay,
        highC: Double,
        lowC: Double,
        precipitationChance: Int? = nil,
        condition: WeatherCondition,
        sunrise: Date? = nil,
        sunset: Date? = nil,
        uvIndexMax: Double? = nil
    ) {
        self.day = day
        self.highC = highC
        self.lowC = lowC
        self.precipitationChance = precipitationChance
        self.condition = condition
        self.sunrise = sunrise
        self.sunset = sunset
        self.uvIndexMax = uvIndexMax
    }
}

/// A forecast for one place, as received at `fetchedAt`.
public struct WeatherReport: Hashable, Codable, Sendable {
    public var place: Place
    public var timeZoneID: String?
    public var fetchedAt: Date
    public var current: CurrentWeather?
    public var hourly: [HourlyWeather]
    public var daily: [DailyWeather]

    public init(
        place: Place,
        timeZoneID: String?,
        fetchedAt: Date,
        current: CurrentWeather?,
        hourly: [HourlyWeather],
        daily: [DailyWeather]
    ) {
        self.place = place
        self.timeZoneID = timeZoneID
        self.fetchedAt = fetchedAt
        self.current = current
        self.hourly = hourly
        self.daily = daily
    }

    /// The place's own time zone, so "today" and "3 PM" mean what they mean there.
    public var timeZone: TimeZone {
        (timeZoneID ?? place.timeZoneID).flatMap(TimeZone.init(identifier:)) ?? .gmt
    }

    /// The hour in progress at `now` and the hours after it.
    public func upcomingHours(from now: Date, count: Int) -> [HourlyWeather] {
        Array(hourly.filter { $0.time > now.addingTimeInterval(-3600) }.prefix(max(0, count)))
    }

    /// Today at the place and the days after it.
    public func upcomingDays(from now: Date, count: Int) -> [DailyWeather] {
        let today = LocalDay(now, in: timeZone)
        return Array(daily.filter { $0.day >= today }.prefix(max(0, count)))
    }

    public func today(at now: Date) -> DailyWeather? {
        let today = LocalDay(now, in: timeZone)
        return daily.first { $0.day == today }
    }

    /// The newest of several forecasts for places near enough to share their weather. Nil when
    /// even that one is older than `age`: a forecast from days ago has no hours left for
    /// tonight, and would pass for one without rain.
    public static func newest(of reports: [WeatherReport], at now: Date, within age: TimeInterval = 3 * 3600) -> WeatherReport? {
        reports
            .filter { now.timeIntervalSince($0.fetchedAt) < age }
            .max { $0.fetchedAt < $1.fetchedAt }
    }
}

public protocol WeatherProvider: Sendable {
    func report(for place: Place) async throws -> WeatherReport
}

public protocol PlaceSearching: Sendable {
    func places(matching query: String, limit: Int) async throws -> [Place]
}

public enum UnitSystem: String, Codable, Sendable, CaseIterable {
    /// Fahrenheit, miles per hour, inches.
    case us
    /// Celsius, kilometres per hour, millimetres.
    case metric
}

/// Converts metric readings to the family's units and formats them.
public enum WeatherFormat {
    public static func degrees(celsius: Double, in units: UnitSystem) -> Int {
        let value = units == .us ? celsius * 9 / 5 + 32 : celsius
        return Int(value.rounded())
    }

    /// "72°"
    public static func temperature(celsius: Double, in units: UnitSystem) -> String {
        "\(degrees(celsius: celsius, in: units))°"
    }

    /// "8 mph" or "13 km/h"
    public static func wind(kph: Double, in units: UnitSystem) -> String {
        switch units {
        case .us: "\(Int((kph * 0.621371).rounded())) mph"
        case .metric: "\(Int(kph.rounded())) km/h"
        }
    }
}

/// A short, friendly nudge for the day, such as "Bring an umbrella".
public struct WeatherTip: Identifiable, Hashable, Sendable {
    public var symbol: String
    public var text: String

    public var id: String { text }

    public init(symbol: String, text: String) {
        self.symbol = symbol
        self.text = text
    }
}

public enum WeatherAdvice {
    /// Cooler than this, in Celsius, and it is jacket weather.
    private static let jacketBelow: Double = 13

    /// Up to three tips for a whole day, most useful first.
    ///
    /// - Parameter staysDry: True when the hours that matter should stay dry, such as those a
    ///   park is open, though the day as a whole has some rain. Rain is left out then. See
    ///   `RainOutlook.staysDry`.
    public static func tips(for day: DailyWeather, staysDry: Bool = false) -> [WeatherTip] {
        // A day is at its coolest around dawn.
        tips(for: day, staysDry: staysDry, jacketTime: "in the morning")
    }

    /// Up to three tips for what is left of today, going by the hours still to come. The day's
    /// own figures run from midnight to midnight, so in the evening they still count the rain
    /// that fell before breakfast, and the sun at noon.
    ///
    /// - Parameter staysDry: As for a whole day.
    public static func tips(for report: WeatherReport, at now: Date, staysDry: Bool = false) -> [WeatherTip] {
        guard var today = report.today(at: now) else { return [] }
        let midnight = today.day.adding(days: 1).start(in: report.timeZone)
        let hours = report.hourly.filter { $0.time.addingTimeInterval(3600) > now && $0.time < midnight }
        guard let next = hours.first else { return tips(for: today, staysDry: staysDry) }
        let temperatures = hours.map(\.temperatureC)
        today.highC = temperatures.max() ?? today.highC
        today.lowC = temperatures.min() ?? today.lowC
        today.precipitationChance = hours.compactMap(\.precipitationChance).max() ?? today.precipitationChance
        today.condition = (hours.first { isStorm($0.condition) } ?? hours.first { $0.condition.isWet } ?? next).condition
        // The sun is at its strongest from about 10 to 4.
        if hourOfDay(now, in: report.timeZone) >= 16 {
            today.uvIndexMax = nil
        }
        return tips(for: today, staysDry: staysDry, jacketTime: jacketTime(in: hours, timeZone: report.timeZone))
    }

    /// When it is jacket weather, of the hours left today.
    private static func jacketTime(in hours: [HourlyWeather], timeZone: TimeZone) -> String {
        guard let cool = hours.first(where: { $0.temperatureC < jacketBelow }) else { return "today" }
        let hour = hourOfDay(cool.time, in: timeZone)
        if hour >= 17 { return "this evening" }
        if hours.allSatisfy({ $0.temperatureC < jacketBelow }) { return "today" }
        return hour < 12 ? "in the morning" : "this evening"
    }

    private static func hourOfDay(_ date: Date, in timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: date)
    }

    private static func isStorm(_ condition: WeatherCondition) -> Bool {
        condition == .thunderstorm || condition == .thunderstormWithHail
    }

    private static func tips(for day: DailyWeather, staysDry: Bool, jacketTime: String) -> [WeatherTip] {
        var tips: [WeatherTip] = []
        if staysDry {
            // Nothing to say about rain.
        } else if isStorm(day.condition) {
            tips.append(WeatherTip(symbol: "cloud.bolt.fill", text: "Storms likely. Plan some indoor time."))
        } else if (day.precipitationChance ?? 0) >= 50 || day.condition.isWet {
            tips.append(WeatherTip(symbol: "umbrella.fill", text: "Bring an umbrella."))
        }
        if day.highC >= 32 {
            tips.append(WeatherTip(symbol: "thermometer.sun.fill", text: "Hot one. Pack water."))
        } else if day.highC < 10 {
            tips.append(WeatherTip(symbol: "thermometer.snowflake", text: "Bundle up. It stays cold."))
        } else if day.lowC < jacketBelow {
            tips.append(WeatherTip(symbol: "thermometer.low", text: "Jacket weather \(jacketTime)."))
        }
        if (day.uvIndexMax ?? 0) >= 6 {
            tips.append(WeatherTip(symbol: "sun.max.fill", text: "Strong sun. Sunscreen on."))
        }
        return Array(tips.prefix(3))
    }
}
