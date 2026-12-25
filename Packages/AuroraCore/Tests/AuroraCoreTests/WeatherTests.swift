import Foundation
import Testing
@testable import AuroraCore

private func orlandoReport() throws -> WeatherReport {
    try OpenMeteo.parseForecast(Fixture.data("openmeteo_forecast_documented"), place: .orlando, fetchedAt: instant(nov26Orlando))
}

@Suite struct OpenMeteoParsingTests {
    @Test func currentConditions() throws {
        let current = try #require(try orlandoReport().current)
        #expect(current.time == instant(nov26Orlando + 15 * 3600 + 900))
        #expect(current.temperatureC == 23.6)
        #expect(current.feelsLikeC == 24.9)
        #expect(current.humidityPercent == 58)
        #expect(current.windKph == 12.6)
        #expect(current.gustKph == 27.4)
        #expect(current.condition == .partlyCloudy)
        #expect(current.isDay)
    }

    @Test func hoursAreExactInstants() throws {
        let report = try orlandoReport()
        #expect(report.timeZoneID == "America/New_York")
        #expect(report.hourly.count == 168)
        #expect(report.hourly.first?.time == instant(nov26Orlando))
        #expect(report.hourly[14].temperatureC == 24.0)
        #expect(report.hourly[3].isDay == false)
        #expect(report.hourly[12].isDay == true)

        let quarterPastThree = instant(nov26Orlando + 15 * 3600 + 900)
        let upcoming = report.upcomingHours(from: quarterPastThree, count: 3)
        #expect(upcoming.map(\.time) == [15, 16, 17].map { instant(nov26Orlando + $0 * 3600) })
        #expect(report.upcomingHours(from: quarterPastThree, count: 0).isEmpty)
    }

    @Test func daysCarryTheLocalDate() throws {
        let report = try orlandoReport()
        #expect(report.daily.map(\.day) == (0..<7).map { LocalDay(year: 2026, month: 11, day: 26).adding(days: $0) })
        #expect(report.daily.map(\.condition) == [.partlyCloudy, .rain, .thunderstorm, .overcast, .clear, .mostlyClear, .showers])
        #expect(report.daily[0].highC == 24.0)
        #expect(report.daily[0].lowC == 16.8)
        #expect(report.daily[1].precipitationChance == 70)
        #expect(report.daily[5].precipitationChance == nil)
        #expect(report.daily[0].sunrise == instant(nov26Orlando + 6 * 3600 + 54 * 60))
        #expect(report.daily[0].uvIndexMax == 5.2)

        let lateEvening = instant(nov26Orlando + 23 * 3600)
        #expect(report.today(at: lateEvening)?.day == LocalDay(year: 2026, month: 11, day: 26))
        #expect(report.upcomingDays(from: lateEvening.addingTimeInterval(2 * 3600), count: 3).first?.day == LocalDay(year: 2026, month: 11, day: 27))
    }

    @Test func datesHoldEastOfGreenwichToo() throws {
        // Local midnight on 26 November in Tokyo is 15:00 UTC on the 25th.
        let tokyoMidnight = Int(nov26UTC) - 9 * 3600
        let json = """
        {"utc_offset_seconds":32400,"timezone":"Asia/Tokyo",
         "daily":{"time":[\(tokyoMidnight),\(tokyoMidnight + 86_400)],"weather_code":[0,3],
                  "temperature_2m_max":[14.5,12.0],"temperature_2m_min":[6.0,5.5]}}
        """
        let tokyo = Place(name: "Tokyo", latitude: 35.68, longitude: 139.69)
        let report = try OpenMeteo.parseForecast(Data(json.utf8), place: tokyo, fetchedAt: instant(0))
        #expect(report.daily.map(\.day) == [LocalDay(year: 2026, month: 11, day: 26), LocalDay(year: 2026, month: 11, day: 27)])
        #expect(report.current == nil)
        #expect(report.timeZone.identifier == "Asia/Tokyo")
    }

    @Test func gapsInTheDataAreSkipped() throws {
        let json = """
        {"utc_offset_seconds":0,"timezone":"GMT",
         "hourly":{"time":[3600,7200,10800],"temperature_2m":[10.5,null,12.0],"weather_code":[1,2]}}
        """
        let report = try OpenMeteo.parseForecast(Data(json.utf8), place: .orlando, fetchedAt: instant(0))
        #expect(report.hourly.map(\.temperatureC) == [10.5, 12.0])
        #expect(report.hourly.map(\.condition) == [.mostlyClear, .unknown])
    }

    @Test func anEmptyOrErrorBodyIsUnreadable() {
        #expect(throws: FeedError.self) {
            try OpenMeteo.parseForecast(Data("{}".utf8), place: .orlando, fetchedAt: instant(0))
        }
        #expect(throws: FeedError.self) {
            try OpenMeteo.parseForecast(Data(#"{"error":true,"reason":"Daily API request limit exceeded."}"#.utf8), place: .orlando, fetchedAt: instant(0))
        }
    }

    @Test func placeSearchResults() throws {
        let places = try OpenMeteo.parsePlaces(Fixture.data("openmeteo_places"))
        #expect(places.count == 4)
        let orlando = try #require(places.first)
        #expect(orlando == Place.orlando)
        #expect(orlando.subtitle == "Florida, United States")
        #expect(try OpenMeteo.parsePlaces(Data(#"{"generationtime_ms":0.08}"#.utf8)).isEmpty)
    }
}

@Suite struct OpenMeteoClientTests {
    @Test func theForecastRequestAsksForMetricUnixTimeData() {
        let url = OpenMeteoClient.forecastRequest(for: .orlando).absoluteString
        #expect(url.hasPrefix("https://api.open-meteo.com/v1/forecast?"))
        for expected in ["latitude=28.53834", "longitude=-81.37924", "timeformat=unixtime", "timezone=auto", "temperature_unit=celsius", "forecast_days=7"] {
            #expect(url.contains(expected), "missing \(expected)")
        }
    }

    @Test func fetchesAndParsesAReport() async throws {
        let body = try Fixture.data("openmeteo_forecast_documented")
        let http = StubHTTPClient { _ in HTTPResponse(statusCode: 200, data: body) }
        let report = try await OpenMeteoClient(http: http).report(for: .orlando)
        #expect(report.daily.count == 7)
        #expect(http.urls.count == 1)
    }

    @Test func theDailyLimitSurfacesAsRateLimited() async {
        let limited = OpenMeteoClient(http: StubHTTPClient { _ in
            HTTPResponse(statusCode: 429, data: Data(#"{"error":true,"reason":"Daily API request limit exceeded."}"#.utf8))
        })
        await #expect(throws: FeedError.rateLimited) { try await limited.report(for: .orlando) }
    }

    @Test func shortQueriesNeverReachTheNetwork() async throws {
        let http = StubHTTPClient { _ in HTTPResponse(statusCode: 200, data: Data("{}".utf8)) }
        let client = OpenMeteoClient(http: http)
        #expect(try await client.places(matching: " a ").isEmpty)
        #expect(http.urls.isEmpty)
        _ = try await client.places(matching: "Winter Garden", limit: 3)
        let asked = try #require(http.urls.first?.absoluteString)
        #expect(asked.hasPrefix("https://geocoding-api.open-meteo.com/v1/search?"))
        #expect(asked.contains("name=Winter%20Garden"))
        #expect(asked.contains("count=3"))
    }
}

@Suite struct WeatherPresentationTests {
    @Test func weatherCodesMapToConditions() {
        #expect(WeatherCondition(wmoCode: 0) == .clear)
        #expect(WeatherCondition(wmoCode: 48) == .fog)
        #expect(WeatherCondition(wmoCode: 65) == .heavyRain)
        #expect(WeatherCondition(wmoCode: 95) == .thunderstorm)
        #expect(WeatherCondition(wmoCode: 99) == .thunderstormWithHail)
        #expect(WeatherCondition(wmoCode: 1234) == .unknown)
        #expect(WeatherCondition.clear.symbolName(isDay: true) == "sun.max.fill")
        #expect(WeatherCondition.clear.symbolName(isDay: false) == "moon.stars.fill")
        #expect(WeatherCondition.rain.isWet)
        #expect(!WeatherCondition.overcast.isWet)
        for condition in WeatherCondition.allCases {
            #expect(!condition.label.isEmpty)
            #expect(!condition.symbolName(isDay: true).isEmpty)
        }
    }

    @Test func readingsConvertToTheFamilysUnits() {
        #expect(WeatherFormat.degrees(celsius: 0, in: .us) == 32)
        #expect(WeatherFormat.degrees(celsius: 100, in: .us) == 212)
        #expect(WeatherFormat.temperature(celsius: 23.6, in: .us) == "74°")
        #expect(WeatherFormat.temperature(celsius: 23.6, in: .metric) == "24°")
        #expect(WeatherFormat.temperature(celsius: -0.4, in: .metric) == "0°")
        #expect(WeatherFormat.wind(kph: 12.6, in: .us) == "8 mph")
        #expect(WeatherFormat.wind(kph: 12.6, in: .metric) == "13 km/h")
    }

    @Test func aForecastFromDaysAgoIsNotTonights() {
        let now = instant(nov26Orlando + 18 * 3600)
        func report(hoursAgo: Double) -> WeatherReport {
            WeatherReport(place: .orlando, timeZoneID: nil, fetchedAt: now.addingTimeInterval(-hoursAgo * 3600), current: nil, hourly: [], daily: [])
        }
        // A park's own, from a visit on Saturday, gives way to its neighbor's from just now.
        let (old, new) = (report(hoursAgo: 72), report(hoursAgo: 0.4))
        #expect(WeatherReport.newest(of: [old, new], at: now) == new)
        #expect(WeatherReport.newest(of: [new, report(hoursAgo: 2)], at: now) == new)
        // With nothing newer there is no forecast, rather than one without rain.
        #expect(WeatherReport.newest(of: [old], at: now) == nil)
        #expect(WeatherReport.newest(of: [], at: now) == nil)
    }

    @Test func tipsFitTheDay() throws {
        let days = try orlandoReport().daily
        #expect(WeatherAdvice.tips(for: days[0]).isEmpty)                                    // mild and dry
        #expect(WeatherAdvice.tips(for: days[1]).map(\.text) == ["Bring an umbrella."])      // 70% rain
        #expect(WeatherAdvice.tips(for: days[2]).first?.text == "Storms likely. Plan some indoor time.")
        #expect(WeatherAdvice.tips(for: days[4]).map(\.text) == ["Jacket weather in the morning.", "Strong sun. Sunscreen on."])

        let scorcher = DailyWeather(day: days[0].day, highC: 35, lowC: 26, precipitationChance: 80, condition: .showers, uvIndexMax: 10)
        #expect(WeatherAdvice.tips(for: scorcher).count == 3)
        let freezing = DailyWeather(day: days[0].day, highC: 4, lowC: -3, condition: .clear)
        #expect(WeatherAdvice.tips(for: freezing).map(\.text) == ["Bundle up. It stays cold."])
    }

    @Test func tipsLeaveOutRainThatMissesTheHoursThatMatter() throws {
        let days = try orlandoReport().daily
        // Rain or storms on the day, but none while the park is open.
        #expect(WeatherAdvice.tips(for: days[1], staysDry: true).isEmpty)
        #expect(!WeatherAdvice.tips(for: days[2], staysDry: true).contains { $0.text.contains("Storms") })
        // The rest of the advice stands.
        #expect(WeatherAdvice.tips(for: days[4], staysDry: true) == WeatherAdvice.tips(for: days[4]))
    }
}

/// Tips through the day, which leave out what is over.
@Suite struct TipsForTheRestOfTodayTests {
    /// Thanksgiving in Orlando and the first hours of the day after, from midnight on.
    private func forecast(
        _ temperature: (Int) -> Double,
        wet: ClosedRange<Int>? = nil,
        _ condition: WeatherCondition = .rain,
        uv: Double? = nil
    ) -> WeatherReport {
        let hours = (0..<30).map { hour in
            let isWet = wet?.contains(hour) == true
            return HourlyWeather(
                time: instant(nov26Orlando + Double(hour) * 3600),
                temperatureC: temperature(hour),
                precipitationChance: isWet ? 70 : 5,
                condition: isWet ? condition : .overcast,
                isDay: (7..<18).contains(hour)
            )
        }
        let today = hours.prefix(24)
        let day = DailyWeather(
            day: LocalDay(year: 2026, month: 11, day: 26),
            highC: today.map(\.temperatureC).max() ?? 0,
            lowC: today.map(\.temperatureC).min() ?? 0,
            precipitationChance: today.compactMap(\.precipitationChance).max(),
            condition: today.first { $0.condition.isWet }?.condition ?? .overcast,
            uvIndexMax: uv
        )
        return WeatherReport(place: .orlando, timeZoneID: "America/New_York", fetchedAt: instant(nov26Orlando), current: nil, hourly: hours, daily: [day])
    }

    private func tips(_ report: WeatherReport, at hour: Double) -> [String] {
        WeatherAdvice.tips(for: report, at: instant(nov26Orlando + hour * 3600)).map(\.text)
    }

    @Test func rainThatHasPassedNeedsNoUmbrella() {
        let wetMorning = forecast({ _ in 20 }, wet: 5...8)
        #expect(tips(wetMorning, at: 4) == ["Bring an umbrella."])
        #expect(tips(wetMorning, at: 8.5) == ["Bring an umbrella."])
        #expect(tips(wetMorning, at: 16).isEmpty)
        // The day as a whole still has it.
        #expect(WeatherAdvice.tips(for: wetMorning.daily[0]).map(\.text) == ["Bring an umbrella."])

        let stormyAfternoon = forecast({ _ in 28 }, wet: 14...17, .thunderstorm)
        #expect(tips(stormyAfternoon, at: 9) == ["Storms likely. Plan some indoor time."])
        #expect(tips(stormyAfternoon, at: 20).isEmpty)

        // Rain after midnight is tomorrow's.
        let wetNight = forecast({ _ in 20 }, wet: 25...27)
        #expect(tips(wetNight, at: 20).isEmpty)
    }

    @Test func aJacketIsForTheHoursThatAreCool() {
        let coolDawn = forecast({ $0 < 9 ? 10 : 22 })
        #expect(tips(coolDawn, at: 6.5) == ["Jacket weather in the morning."])
        #expect(tips(coolDawn, at: 13).isEmpty)
        let coolEvening = forecast({ $0 < 19 ? 20 : 11 })
        #expect(tips(coolEvening, at: 13) == ["Jacket weather this evening."])
        #expect(tips(coolEvening, at: 20) == ["Jacket weather this evening."])
        let coolDay = forecast({ _ in 12 })
        #expect(tips(coolDay, at: 8) == ["Jacket weather today."])
        // Ten degrees at midnight and colder by the hour, with no warm part to come.
        let coldFront = forecast({ 10 - Double($0) / 4 })
        #expect(tips(coldFront, at: 16) == ["Bundle up. It stays cold."])
    }

    @Test func heatAndSunAreOverByEvening() {
        let scorcher = forecast({ (11...17).contains($0) ? 34 : 26 }, uv: 10)
        #expect(tips(scorcher, at: 10) == ["Hot one. Pack water.", "Strong sun. Sunscreen on."])
        #expect(tips(scorcher, at: 16.5) == ["Hot one. Pack water."])
        #expect(tips(scorcher, at: 19).isEmpty)
    }

    @Test func withoutItsHoursTheDayItselfStands() {
        var report = forecast({ _ in 20 }, wet: 5...8)
        report.hourly = []
        #expect(tips(report, at: 16) == ["Bring an umbrella."])
        // A forecast from last week says nothing about today.
        #expect(tips(report, at: 24 * 8).isEmpty)
    }
}
