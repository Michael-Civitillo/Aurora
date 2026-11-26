import Foundation

/// Reads forecasts and looks up places with the Open-Meteo API.
///
/// Open-Meteo needs no key. Its free tier is for non-commercial use and limits each
/// network address to under 10,000 calls a day, which a home hub never approaches.
/// Weather data by Open-Meteo.com, licensed CC BY 4.0.
public struct OpenMeteoClient: WeatherProvider, PlaceSearching {
    public static let forecastURL = URL(string: "https://api.open-meteo.com/v1/forecast")!
    public static let searchURL = URL(string: "https://geocoding-api.open-meteo.com/v1/search")!

    private let http: any HTTPClient

    public init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    public func report(for place: Place) async throws -> WeatherReport {
        let data = try await http.get(Self.forecastRequest(for: place)).successBody()
        return try OpenMeteo.parseForecast(data, place: place, fetchedAt: Date())
    }

    public func places(matching query: String, limit: Int = 8) async throws -> [Place] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        guard var components = URLComponents(url: Self.searchURL, resolvingAgainstBaseURL: false) else {
            throw FeedError.invalidRequest
        }
        components.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: String(min(max(limit, 1), 20))),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components.url else { throw FeedError.invalidRequest }
        let data = try await http.get(url).successBody()
        return try OpenMeteo.parsePlaces(data)
    }

    /// The forecast request: current conditions, hourly values and a week of days,
    /// in metric units with times as Unix seconds.
    static func forecastRequest(for place: Place) -> URL {
        var components = URLComponents(url: forecastURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(
                name: "current",
                value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m,wind_gusts_10m"
            ),
            URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability,weather_code,is_day"),
            URLQueryItem(
                name: "daily",
                value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max"
            ),
            URLQueryItem(name: "temperature_unit", value: "celsius"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
            URLQueryItem(name: "precipitation_unit", value: "mm"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "7"),
        ]
        return components.url!
    }
}

/// Turns Open-Meteo JSON into Aurora's models.
public enum OpenMeteo {
    public static func parseForecast(_ data: Data, place: Place, fetchedAt: Date) throws -> WeatherReport {
        let dto = try JSONDecoder().decodeFeed(ForecastDTO.self, from: data)
        let zoneID = dto.timezone ?? place.timeZoneID

        var current: CurrentWeather?
        if let now = dto.current, let time = now.time?.value, let temperature = now.temperature?.value {
            current = CurrentWeather(
                time: Date(timeIntervalSince1970: time),
                temperatureC: temperature,
                feelsLikeC: now.apparentTemperature?.value,
                humidityPercent: now.humidity?.rounded,
                windKph: now.windSpeed?.value,
                gustKph: now.windGusts?.value,
                precipitationMm: now.precipitation?.value,
                condition: WeatherCondition(wmoCode: now.weatherCode?.rounded ?? -1),
                isDay: (now.isDay?.rounded ?? 1) != 0
            )
        }

        var hourly: [HourlyWeather] = []
        if let hours = dto.hourly {
            for (index, time) in hours.time.enumerated() {
                guard let time = time.value, let temperature = hours.temperature?[safe: index]??.value else { continue }
                hourly.append(HourlyWeather(
                    time: Date(timeIntervalSince1970: time),
                    temperatureC: temperature,
                    precipitationChance: hours.precipitationProbability?[safe: index]??.rounded,
                    condition: WeatherCondition(wmoCode: hours.weatherCode?[safe: index]??.rounded ?? -1),
                    isDay: (hours.isDay?[safe: index]??.rounded ?? 1) != 0
                ))
            }
        }

        var daily: [DailyWeather] = []
        if let days = dto.daily {
            let zone = zoneID.flatMap(TimeZone.init(identifier:))
            for (index, time) in days.time.enumerated() {
                guard let time = time.value,
                      let high = days.temperatureMax?[safe: index]??.value,
                      let low = days.temperatureMin?[safe: index]??.value
                else { continue }
                // Daily timestamps mark local midnight. Adding the UTC offset turns them into
                // the calendar date; the six-hour cushion absorbs daylight-saving shifts.
                let instant = Date(timeIntervalSince1970: time)
                let offset = dto.utcOffsetSeconds?.value ?? Double(zone?.secondsFromGMT(for: instant) ?? 0)
                let day = LocalDay(daysSinceEpoch: Int(((time + offset + 6 * 3600) / 86_400).rounded(.down)))
                daily.append(DailyWeather(
                    day: day,
                    highC: high,
                    lowC: low,
                    precipitationChance: days.precipitationProbabilityMax?[safe: index]??.rounded,
                    condition: WeatherCondition(wmoCode: days.weatherCode?[safe: index]??.rounded ?? -1),
                    sunrise: (days.sunrise?[safe: index]??.value).map(Date.init(timeIntervalSince1970:)),
                    sunset: (days.sunset?[safe: index]??.value).map(Date.init(timeIntervalSince1970:)),
                    uvIndexMax: days.uvIndexMax?[safe: index]??.value
                ))
            }
        }

        guard current != nil || !hourly.isEmpty || !daily.isEmpty else {
            throw FeedError.unreadable("The forecast held no usable values.")
        }
        return WeatherReport(place: place, timeZoneID: zoneID, fetchedAt: fetchedAt, current: current, hourly: hourly, daily: daily)
    }

    public static func parsePlaces(_ data: Data) throws -> [Place] {
        let dto = try JSONDecoder().decodeFeed(SearchDTO.self, from: data)
        return (dto.results ?? []).compactMap(\.value).map { result in
            Place(
                id: "om-\(result.id)",
                name: result.name,
                region: result.admin1,
                country: result.country,
                countryCode: result.countryCode,
                latitude: result.latitude,
                longitude: result.longitude,
                timeZoneID: result.timezone
            )
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Wire format

private struct ForecastDTO: Decodable {
    let utcOffsetSeconds: LenientNumber?
    let timezone: String?
    let current: Current?
    let hourly: Hourly?
    let daily: Daily?

    enum CodingKeys: String, CodingKey {
        case utcOffsetSeconds = "utc_offset_seconds"
        case timezone, current, hourly, daily
    }

    struct Current: Decodable {
        let time: LenientNumber?
        let temperature: LenientNumber?
        let humidity: LenientNumber?
        let apparentTemperature: LenientNumber?
        let isDay: LenientNumber?
        let precipitation: LenientNumber?
        let weatherCode: LenientNumber?
        let windSpeed: LenientNumber?
        let windGusts: LenientNumber?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case humidity = "relative_humidity_2m"
            case apparentTemperature = "apparent_temperature"
            case isDay = "is_day"
            case precipitation
            case weatherCode = "weather_code"
            case windSpeed = "wind_speed_10m"
            case windGusts = "wind_gusts_10m"
        }
    }

    struct Hourly: Decodable {
        let time: [LenientNumber]
        let temperature: [LenientNumber?]?
        let precipitationProbability: [LenientNumber?]?
        let weatherCode: [LenientNumber?]?
        let isDay: [LenientNumber?]?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case precipitationProbability = "precipitation_probability"
            case weatherCode = "weather_code"
            case isDay = "is_day"
        }
    }

    struct Daily: Decodable {
        let time: [LenientNumber]
        let weatherCode: [LenientNumber?]?
        let temperatureMax: [LenientNumber?]?
        let temperatureMin: [LenientNumber?]?
        let precipitationProbabilityMax: [LenientNumber?]?
        let sunrise: [LenientNumber?]?
        let sunset: [LenientNumber?]?
        let uvIndexMax: [LenientNumber?]?

        enum CodingKeys: String, CodingKey {
            case time
            case weatherCode = "weather_code"
            case temperatureMax = "temperature_2m_max"
            case temperatureMin = "temperature_2m_min"
            case precipitationProbabilityMax = "precipitation_probability_max"
            case sunrise, sunset
            case uvIndexMax = "uv_index_max"
        }
    }
}

private struct SearchDTO: Decodable {
    let results: [Lossy<Result>]?

    struct Result: Decodable {
        let id: Int
        let name: String
        let latitude: Double
        let longitude: Double
        let timezone: String?
        let country: String?
        let countryCode: String?
        let admin1: String?

        enum CodingKeys: String, CodingKey {
            case id, name, latitude, longitude, timezone, country, admin1
            case countryCode = "country_code"
        }
    }
}
