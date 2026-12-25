import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)

private func allDay(_ id: String, _ title: String, day offset: Int, days: Int = 1, calendar: String = "c") -> AgendaEvent {
    let start = instant(nov26Orlando + Double(offset) * 86_400)
    return AgendaEvent(
        id: id, title: title, start: start,
        end: start.addingTimeInterval(Double(days) * 86_400 - 1),
        isAllDay: true, calendarID: calendar, color: PaletteColor.coral.rgb
    )
}

private func timed(_ id: String, _ title: String, hour: Double, day offset: Int = 0) -> AgendaEvent {
    let start = instant(nov26Orlando + Double(offset) * 86_400 + hour * 3600)
    return AgendaEvent(id: id, title: title, start: start, end: start.addingTimeInterval(3600), calendarID: "meals")
}

@Suite struct CountdownTests {
    @Test func aLeadingEmojiBecomesThePicture() {
        #expect(EmojiTitle.split("🎢 Epic Universe") == ("🎢", "Epic Universe"))
        #expect(EmojiTitle.split("  🎂  Sam turns 9 ") == ("🎂", "Sam turns 9"))
        #expect(EmojiTitle.split("❤️ Valentine's Day") == ("❤️", "Valentine's Day"))
        #expect(EmojiTitle.split("👨‍👩‍👧 Family reunion") == ("👨‍👩‍👧", "Family reunion"))
        #expect(EmojiTitle.split("Epic Universe") == (nil, "Epic Universe"))
        #expect(EmojiTitle.split("1 year anniversary") == (nil, "1 year anniversary"))
        #expect(EmojiTitle.split("#1 fan day") == (nil, "#1 fan day"))
        #expect(EmojiTitle.split("🎄") == (nil, "🎄"))
    }

    @Test func eventsBecomeCountdowns() {
        let countdowns = Countdowns.make(
            from: [allDay("trip", "🎢 Epic Universe", day: 16, days: 2), timed("party", "Birthday party", hour: 14, day: 11)],
            timeZone: newYork
        )
        #expect(countdowns.count == 2)
        #expect(countdowns[0].title == "Epic Universe")
        #expect(countdowns[0].emoji == "🎢")
        #expect(countdowns[0].firstDay == thanksgiving.adding(days: 16))
        #expect(countdowns[0].lastDay == thanksgiving.adding(days: 17))
        #expect(countdowns[0].length == 2)
        #expect(countdowns[0].color == PaletteColor.coral.rgb)
        #expect(countdowns[1].emoji == nil)
        #expect(countdowns[1].firstDay == thanksgiving.adding(days: 11))
        #expect(countdowns[1].length == 1)
    }

    @Test func statusFollowsTheDay() {
        let trip = Countdown(id: "t", title: "Beach week", firstDay: thanksgiving.adding(days: 10), lastDay: thanksgiving.adding(days: 14))
        #expect(Countdowns.status(of: trip, on: thanksgiving) == .upcoming(days: 10))
        #expect(Countdowns.status(of: trip, on: thanksgiving.adding(days: 9)) == .upcoming(days: 1))
        #expect(Countdowns.status(of: trip, on: thanksgiving.adding(days: 10)) == .happening(day: 1, of: 5))
        #expect(Countdowns.status(of: trip, on: thanksgiving.adding(days: 14)) == .happening(day: 5, of: 5))
        #expect(Countdowns.status(of: trip, on: thanksgiving.adding(days: 15)) == .over)
    }

    @Test func phrasesForTilesAndSentences() {
        #expect(Countdowns.phrase(for: .upcoming(days: 12), unit: .sleeps) == CountdownPhrase(value: "12", label: "sleeps"))
        #expect(Countdowns.phrase(for: .upcoming(days: 1), unit: .sleeps) == CountdownPhrase(value: "1", label: "sleep"))
        #expect(Countdowns.phrase(for: .upcoming(days: 1), unit: .days) == CountdownPhrase(value: "1", label: "day"))
        #expect(Countdowns.phrase(for: .upcoming(days: 30), unit: .days) == CountdownPhrase(value: "30", label: "days"))
        #expect(Countdowns.phrase(for: .happening(day: 1, of: 1), unit: .sleeps) == CountdownPhrase(value: "Today!", label: ""))
        #expect(Countdowns.phrase(for: .happening(day: 2, of: 4), unit: .sleeps) == CountdownPhrase(value: "Day 2", label: "of 4"))

        let park = Countdown(id: "p", title: "Epic Universe", firstDay: thanksgiving.adding(days: 12))
        #expect(Countdowns.sentence(for: park, on: thanksgiving, unit: .sleeps) == "12 sleeps until Epic Universe")
        #expect(Countdowns.sentence(for: park, on: thanksgiving.adding(days: 11), unit: .days) == "1 day until Epic Universe")
        #expect(Countdowns.sentence(for: park, on: thanksgiving.adding(days: 12), unit: .sleeps) == "Epic Universe is today!")
        let week = Countdown(id: "w", title: "Beach week", firstDay: thanksgiving, lastDay: thanksgiving.adding(days: 3))
        #expect(Countdowns.sentence(for: week, on: thanksgiving.adding(days: 1), unit: .sleeps) == "Beach week: day 2 of 4")
    }

    @Test func upcomingSkipsFinishedAndFarOffOnes() {
        let list = [
            Countdown(id: "far", title: "Next summer", firstDay: thanksgiving.adding(days: 400)),
            Countdown(id: "past", title: "Halloween", firstDay: thanksgiving.adding(days: -26)),
            Countdown(id: "b", title: "Birthday", firstDay: thanksgiving.adding(days: 11)),
            Countdown(id: "a", title: "Advent starts", firstDay: thanksgiving.adding(days: 11)),
            Countdown(id: "now", title: "Long weekend", firstDay: thanksgiving.adding(days: -1), lastDay: thanksgiving.adding(days: 2)),
        ]
        #expect(Countdowns.upcoming(list, on: thanksgiving).map(\.id) == ["now", "a", "b"])
        #expect(Countdowns.upcoming(list, on: thanksgiving, within: 500).map(\.id) == ["now", "a", "b", "far"])
    }
}

@Suite struct MealPlanTests {
    @Test func mealsAreNamedByTheirTime() {
        #expect(MealPlan.kind(of: timed("b", "Pancakes", hour: 8), timeZone: newYork) == .breakfast)
        #expect(MealPlan.kind(of: timed("l", "Soup", hour: 12.5), timeZone: newYork) == .lunch)
        #expect(MealPlan.kind(of: timed("d", "Tacos", hour: 18), timeZone: newYork) == .dinner)
        #expect(MealPlan.kind(of: allDay("a", "Tacos", day: 0), timeZone: newYork) == nil)
        #expect(MealKind.dinner.label == "Dinner")
    }

    @Test func theHeadlineIsDinner() {
        func headline(_ events: [AgendaEvent]) -> String? {
            let day = Agenda.days(events: events, from: thanksgiving, count: 1, timeZone: newYork)[0]
            return MealPlan.headline(for: day, timeZone: newYork)?.id
        }
        #expect(headline([timed("lunch", "Soup", hour: 12), timed("dinner", "Tacos", hour: 18)]) == "dinner")
        #expect(headline([timed("lunch", "Soup", hour: 12), allDay("plan", "Pizza night", day: 0)]) == "plan")
        #expect(headline([timed("breakfast", "Waffles", hour: 8), timed("lunch", "Soup", hour: 12)]) == "lunch")
        #expect(headline([]) == nil)
    }
}

@Suite struct RideForecastTests {
    private func teaParty() throws -> LiveAttraction {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(nov26UTC))
        return try #require(live.attractions.first { $0.name == "Mad Tea Party" })
    }

    // The recorded forecast runs hourly from 8 AM to 10 PM in Orlando:
    // 10 10 20 20 20 15 20 20 20 20 15 10 10 5 5
    private let halfPastThree = instant(nov26UTC + 20.5 * 3600)
    private let elevenPM = instant(nov26UTC + 28 * 3600)

    @Test func onlyHoursStillAheadCount() throws {
        let upcoming = RideForecast.upcoming(try teaParty().forecast, after: halfPastThree, closing: elevenPM)
        #expect(upcoming.map(\.waitMinutes) == [20, 20, 15, 10, 10, 5, 5])
        #expect(upcoming.first?.time == instant(nov26UTC + 21 * 3600))
        let earlyClose = RideForecast.upcoming(try teaParty().forecast, after: halfPastThree, closing: instant(nov26UTC + 25 * 3600))
        #expect(earlyClose.map(\.waitMinutes) == [20, 20, 15, 10])
    }

    @Test func theBestTimeIsTheEarliestLowest() throws {
        let best = RideForecast.best(in: try teaParty().forecast, after: halfPastThree, closing: elevenPM)
        #expect(best == WaitForecastPoint(time: instant(nov26UTC + 26 * 3600), waitMinutes: 5))   // 9 PM
        #expect(RideForecast.best(in: try teaParty().forecast, after: instant(nov26UTC + 30 * 3600), closing: nil) == nil)
    }

    @Test func aSuggestionMustSaveRealTime() throws {
        var ride = try teaParty()
        #expect(RideForecast.suggestion(for: ride, now: halfPastThree, closing: elevenPM)?.waitMinutes == 5)
        // Closing at 8 PM leaves 7 PM's 10 minutes as the best: still ten minutes saved.
        #expect(RideForecast.suggestion(for: ride, now: halfPastThree, closing: instant(nov26UTC + 25 * 3600))?.waitMinutes == 10)
        ride.standbyWait = 12
        #expect(RideForecast.suggestion(for: ride, now: halfPastThree, closing: elevenPM) == nil)
        ride.standbyWait = 40
        ride.status = .down
        #expect(RideForecast.suggestion(for: ride, now: halfPastThree, closing: elevenPM) == nil)
    }
}

@Suite struct RideDirectoryTests {
    private func directory() throws -> [RideDirectoryEntry] {
        let disney = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0))
        let universal = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(0))
        return RideDirectory.entries(from: [disney, universal], parks: ParksSettings.orlandoParks)
    }

    @Test func ridesInFollowedParksAreListedByName() throws {
        let entries = try directory()
        #expect(entries.map(\.name) == entries.map(\.name).sorted { $0.lowercased() < $1.lowercased() })
        let tron = try #require(entries.first { $0.name == "TRON Lightcycle / Run" })
        #expect(tron.parkName == "Magic Kingdom Park")
        #expect(tron.destinationID == ParkCatalog.waltDisneyWorld.id)
        #expect(entries.contains { $0.name == "Meet Toothless and Friends" })          // a show with a line
        #expect(!entries.contains { $0.name.hasPrefix("Aerophile") })                // outside any park
        #expect(!entries.contains { $0.name.hasPrefix("Rainforest Cafe") })          // a restaurant
        #expect(Set(entries.map(\.id)).count == entries.count)

        let onlyEpic = RideDirectory.entries(
            from: [try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(0))],
            parks: [FollowedPark(id: "12dbb85b-265f-44e6-bccf-f1faa17211fc", name: "Universal Epic Universe", destinationID: "u")]
        )
        #expect(onlyEpic.allSatisfy { $0.parkName == "Universal Epic Universe" })
        #expect(onlyEpic.contains { $0.name == "Stardust Racers" })
    }

    @Test func aResortThatDidNotAnswerKeepsItsRides() throws {
        let saved = try directory()
        let disney = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0))
        var universal = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(0))
        let parks = ParksSettings.orlandoParks
        // Universal's waits couldn't be fetched, and then came with nothing in them.
        #expect(RideDirectory.entries(from: [disney], parks: parks, keeping: saved) == saved)
        universal.attractions = []
        #expect(RideDirectory.entries(from: [disney, universal], parks: parks, keeping: saved) == saved)
        #expect(RideDirectory.entries(from: [disney], parks: parks).count < saved.count)

        // A ride its own resort no longer lists goes, and so do those of a park no longer followed.
        let gone = RideDirectoryEntry(id: "gone", name: "Gone", parkID: parks[0].id, parkName: parks[0].name, destinationID: disney.destinationID)
        #expect(RideDirectory.entries(from: [disney], parks: parks, keeping: saved + [gone]) == saved)
        let disneyParks = parks.filter { $0.destinationID == disney.destinationID }
        #expect(RideDirectory.entries(from: [disney], parks: disneyParks, keeping: saved)
            == RideDirectory.entries(from: [disney], parks: disneyParks))
    }

    @Test func spokenNamesFindTheirRides() throws {
        let entries = try directory()
        func first(_ text: String) -> String? { RideDirectory.search(entries, matching: text).first?.name }
        #expect(first("tron light cycle") == "TRON Lightcycle / Run")
        #expect(first("TRON Lightcycle Run") == "TRON Lightcycle / Run")
        #expect(first("buzz lightyear") == "Buzz Lightyear’s Space Ranger Spin")
        #expect(first("peter pans flight") == "Peter Pan's Flight")
        #expect(first("mario kart") == "Mario Kart™: Bowser's Challenge")
        #expect(first("mine cart madness") == "Mine-Cart Madness™")
        #expect(first("velocicoaster") == "Jurassic World VelociCoaster")
        let potter = RideDirectory.search(entries, matching: "harry potter")
        #expect(potter.count >= 2)
        #expect(potter.allSatisfy { $0.name.hasPrefix("Harry Potter") })
        #expect(RideDirectory.search(entries, matching: "   ").isEmpty)
        #expect(RideDirectory.search(entries, matching: "space mountain zzz").isEmpty)
        #expect(RideDirectory.search(entries, matching: "the", limit: 3).count <= 3)
    }

    @Test func namesAreNormalized() {
        #expect(RideDirectory.normalize("Mine-Cart Madness™") == "mine cart madness")
        #expect(RideDirectory.normalize("Peter Pan’s Flight!") == "peter pans flight")
        #expect(RideDirectory.normalize("  Café  Tu  Tu Tango ") == "cafe tu tu tango")
        #expect(RideDirectory.normalize("TRON Lightcycle / Run") == "tron lightcycle run")
    }
}

@Suite struct WeatherAlertTests {
    private let sixPMEastern = instant(nov26UTC + 23 * 3600)

    @Test func realAlertsParse() throws {
        let alerts = try NWSAlerts.parse(Fixture.data("nws_alerts"))
        #expect(alerts.map(\.event) == [
            "Flood Warning", "Winter Storm Warning", "Coastal Flood Warning",
            "Winter Weather Advisory", "Wind Advisory", "Small Craft Advisory",
        ])
        let flood = try #require(alerts.first)
        #expect(flood.severity == .severe)
        #expect(flood.kind == .flood)
        #expect(flood.area == "St. Marys, MD")
        #expect(flood.onset == instant(nov26UTC + 22 * 3600 + 37 * 60))
        #expect(flood.ends == instant(nov26UTC + 28 * 3600 + 30 * 60))
        #expect(flood.instruction?.hasPrefix("Turn around, don't drown") == true)
        #expect(flood.sender == "NWS Baltimore MD/Washington DC")
        #expect(alerts.map(\.kind) == [.flood, .winter, .flood, .winter, .wind, .marine])
        #expect(alerts.map(\.severity) == [.severe, .severe, .severe, .moderate, .moderate, .minor])
        #expect(try NWSAlerts.parse(Fixture.data("nws_alerts_none")).isEmpty)
    }

    @Test func activeAlertsAreSortedBySeverityThenStart() throws {
        let alerts = try NWSAlerts.parse(Fixture.data("nws_alerts"))
        #expect(NWSAlerts.active(alerts, at: sixPMEastern).map(\.event) == [
            "Winter Storm Warning", "Coastal Flood Warning", "Flood Warning",
            "Winter Weather Advisory", "Wind Advisory", "Small Craft Advisory",
        ])
        #expect(NWSAlerts.bannerAlert(in: alerts, at: sixPMEastern)?.event == "Winter Storm Warning")

        // Two days later only advisories are left, and advisories never take the banner.
        let later = instant(nov26UTC + 56 * 3600)
        #expect(NWSAlerts.active(alerts, at: later).map(\.event) == ["Wind Advisory", "Small Craft Advisory"])
        #expect(NWSAlerts.bannerAlert(in: alerts, at: later) == nil)
    }

    @Test func timingSaysWhenItApplies() throws {
        let alerts = try NWSAlerts.parse(Fixture.data("nws_alerts"))
        let wind = try #require(alerts.first { $0.event == "Wind Advisory" })
        #expect(wind.timing(at: sixPMEastern) == .starts(instant(nov26UTC + 57 * 3600)))
        #expect(alerts[0].timing(at: sixPMEastern) == .until(instant(nov26UTC + 28.5 * 3600)))
        #expect(WeatherAlert(id: "x", event: "Special Weather Statement", severity: .minor).timing(at: sixPMEastern) == .ongoing)
    }

    @Test func testsCancellationsAndPastAlertsAreDropped() throws {
        let json = """
        {"type":"FeatureCollection","features":[
          {"properties":{"id":"a","event":"Tornado Warning","severity":"Extreme","status":"Actual","messageType":"Alert"}},
          {"properties":{"id":"b","event":"Tornado Warning","severity":"Extreme","status":"Test","messageType":"Alert"}},
          {"properties":{"id":"c","event":"Flood Warning","severity":"Severe","status":"Actual","messageType":"Cancel"}},
          {"properties":{"id":"d","event":"Heat Advisory","severity":"Moderate","status":"Actual","urgency":"Past"}},
          {"properties":{"event":"No identifier","severity":"Severe"}},
          {"geometry":null}
        ]}
        """
        let alerts = try NWSAlerts.parse(Data(json.utf8))
        #expect(alerts.map(\.id) == ["a"])
        #expect(alerts[0].severity == .extreme)
        #expect(alerts[0].kind == .tornado)
        #expect(throws: FeedError.self) { try NWSAlerts.parse(Data("{}".utf8)) }
    }

    @Test func hazardsGetTheRightIcon() {
        #expect(WeatherAlert.Kind(event: "Severe Thunderstorm Warning") == .thunderstorm)
        #expect(WeatherAlert.Kind(event: "Tropical Storm Watch") == .tropical)
        #expect(WeatherAlert.Kind(event: "Hurricane Warning") == .tropical)
        #expect(WeatherAlert.Kind(event: "Flash Flood Warning") == .flood)
        #expect(WeatherAlert.Kind(event: "Excessive Heat Warning") == .heat)
        #expect(WeatherAlert.Kind(event: "Freeze Warning") == .winter)
        #expect(WeatherAlert.Kind(event: "High Wind Warning") == .wind)
        #expect(WeatherAlert.Kind(event: "Red Flag Warning") == .fire)
        #expect(WeatherAlert.Kind(event: "Dense Fog Advisory") == .fog)
        #expect(WeatherAlert.Kind(event: "Rip Current Statement") == .marine)
        #expect(WeatherAlert.Kind(event: "Special Weather Statement") == .general)
        #expect(WeatherAlert.Severity.extreme > .severe)
        #expect(WeatherAlert.Severity(nws: "MODERATE") == .moderate)
        #expect(WeatherAlert.Severity(nws: nil) == .unknown)
    }

    @Test func onlyPlacesTheServiceCoversAreAsked() async throws {
        #expect(NWSAlerts.covers(.orlando))
        #expect(NWSAlerts.covers(Place(name: "San Juan", countryCode: "PR", latitude: 18.47, longitude: -66.11)))
        #expect(NWSAlerts.covers(Place(name: "Old save", country: "United States", latitude: 28.5, longitude: -81.4)))
        #expect(!NWSAlerts.covers(Place(name: "London", country: "United Kingdom", countryCode: "GB", latitude: 51.5, longitude: -0.12)))
        #expect(!NWSAlerts.covers(Place(name: "Somewhere", latitude: 0, longitude: 0)))

        let body = try Fixture.data("nws_alerts")
        let http = StubHTTPClient { _ in HTTPResponse(statusCode: 200, data: body) }
        let client = NWSAlertsClient(http: http)
        #expect(try await client.alerts(for: .orlando).count == 6)
        #expect(http.urls.map(\.absoluteString) == ["https://api.weather.gov/alerts/active?point=28.5383,-81.3792"])
        #expect(try await client.alerts(for: Place(name: "London", countryCode: "GB", latitude: 51.5, longitude: -0.12)).isEmpty)
        #expect(http.urls.count == 1)
    }
}

@Suite struct IdleScreenTests {
    @Test func theFrameWaitsForQuietThenFollowsTheClock() {
        let settings = PhotoFrameSettings(startAfterMinutes: 10)
        #expect(IdleSchedule.screen(idleSeconds: 599, isNight: false, settings: settings) == .none)
        #expect(IdleSchedule.screen(idleSeconds: 600, isNight: false, settings: settings) == .photos)
        #expect(IdleSchedule.screen(idleSeconds: 3600, isNight: true, settings: settings) == .nightClock)
        var off = settings
        off.isEnabled = false
        #expect(IdleSchedule.screen(idleSeconds: 3600, isNight: false, settings: off) == .none)
    }

    @Test func aKeyboardLeftOpenHoldsTheFrameOffOnlySoLong() {
        let touched = instant(nov26UTC)
        func idle(after seconds: TimeInterval, keyboard: Bool) -> TimeInterval {
            IdleSchedule.idleSeconds(since: touched, isKeyboardVisible: keyboard, now: touched.addingTimeInterval(seconds))
        }
        #expect(idle(after: 120, keyboard: false) == 120)
        // Someone typing may stop to think for a few minutes, but not all evening.
        #expect(idle(after: 120, keyboard: true) == 0)
        #expect(idle(after: 300, keyboard: true) == 0)
        #expect(idle(after: 3600, keyboard: true) == 3300)
    }

    @Test func driftHoldsStillThenMoves() {
        let start = instant(nov26UTC)
        let first = Drift.position(at: start, every: 60)
        let sameMinute = Drift.position(at: start.addingTimeInterval(59), every: 60)
        #expect(first == sameMinute)
        var positions: [Double] = []
        for minute in 0..<30 {
            let point = Drift.position(at: start.addingTimeInterval(Double(minute) * 60), every: 60)
            #expect((0...1).contains(point.x) && (0...1).contains(point.y))
            positions.append(point.x)
        }
        #expect(Set(positions).count > 20)
    }
}

@Suite struct SpokenAnswerTests {
    @Test func timesReadNaturally() {
        func at(_ hour: Double) -> String { SpokenTime.text(instant(nov26Orlando + hour * 3600), in: newYork) }
        #expect(at(20) == "8 PM")
        #expect(at(20.5) == "8:30 PM")
        #expect(at(12) == "noon")
        #expect(at(0) == "midnight")
        #expect(at(9 + 5.0 / 60) == "9:05 AM")
        #expect(SpokenTime.weekday(thanksgiving) == "Thursday")
    }

    @Test func namesLoseTheirMarks() {
        #expect(SpokenAnswers.spokenName("TRON Lightcycle / Run") == "TRON Lightcycle Run")
        #expect(SpokenAnswers.spokenName("Mario Kart™: Bowser's Challenge") == "Mario Kart: Bowser's Challenge")
    }

    @Test func rideAnswers() throws {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0))
        let teaParty = try #require(live.attractions.first { $0.name == "Mad Tea Party" })
        let toyStory = try #require(live.attractions.first { $0.name == "Toy Story Mania!" })
        let nine = WaitForecastPoint(time: instant(nov26UTC + 26 * 3600), waitMinutes: 5)
        #expect(SpokenAnswers.rideWait(teaParty, suggestion: nine, timeZone: newYork)
            == "Mad Tea Party has a 20 minute wait. It should be down to about 5 minutes around 9 PM.")
        #expect(SpokenAnswers.rideWait(teaParty, suggestion: nil, timeZone: newYork) == "Mad Tea Party has a 20 minute wait.")
        let walkOnLater = WaitForecastPoint(time: instant(nov26UTC + 25 * 3600), waitMinutes: 0)
        #expect(SpokenAnswers.rideWait(teaParty, suggestion: walkOnLater, timeZone: newYork)
            == "Mad Tea Party has a 20 minute wait. It should have no wait around 8 PM.")
        #expect(SpokenAnswers.rideWait(toyStory, suggestion: nil, timeZone: newYork) == "Toy Story Mania! is temporarily down.")
        var walkOn = teaParty
        walkOn.standbyWait = 0
        #expect(SpokenAnswers.rideWait(walkOn, suggestion: nil, timeZone: newYork) == "Mad Tea Party has no wait right now.")

        let tron = try #require(live.attractions.first { $0.name == "TRON Lightcycle / Run" })
        #expect(SpokenAnswers.favoriteWaits([tron, toyStory]) == "TRON Lightcycle Run: 105 minutes. Toy Story Mania! is down.")
        #expect(SpokenAnswers.favoriteWaits([]).hasPrefix("You haven't starred any rides yet."))
        #expect(SpokenAnswers.favoriteWaits([tron, toyStory, teaParty], limit: 1) == "TRON Lightcycle Run: 105 minutes.")
    }

    @Test func parkHourAnswers() throws {
        let schedules = try ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_wdw"))
        let kingdom = try #require(schedules.first { $0.name == "Magic Kingdom Park" })
        let name = "Magic Kingdom Park"
        #expect(SpokenAnswers.parkHours(parkName: name, schedule: kingdom, now: instant(nov26UTC + 12 * 3600))
            == "Magic Kingdom Park opens at 8 AM today and closes at 11 PM.")
        #expect(SpokenAnswers.parkHours(parkName: name, schedule: kingdom, now: instant(nov26UTC + 20 * 3600))
            == "Magic Kingdom Park is open until 11 PM.")
        #expect(SpokenAnswers.parkHours(parkName: name, schedule: kingdom, now: instant(nov26UTC + 28.5 * 3600))
            == "Magic Kingdom Park has closed for today. Tomorrow it's open from 9 AM to 6 PM.")
        let lagoon = try #require(schedules.first { $0.name.contains("Typhoon Lagoon") })
        #expect(SpokenAnswers.parkHours(parkName: lagoon.name, schedule: lagoon, now: instant(nov26UTC + 20 * 3600))
            == "Disney's Typhoon Lagoon Water Park isn't open today.")
        #expect(SpokenAnswers.parkHours(parkName: "EPCOT", schedule: nil, now: instant(0)) == "I couldn't find hours for EPCOT.")
    }

    @Test func dinnerAndCountdownAnswers() {
        #expect(SpokenAnswers.dinner(nil) == "Nothing is planned for dinner tonight.")
        #expect(SpokenAnswers.dinner(allDay("m", "🌮 Taco night", day: 0)) == "For dinner tonight: Taco night.")
        let trip = Countdown(id: "e", title: "Epic Universe", emoji: "🎢", firstDay: thanksgiving.adding(days: 12))
        #expect(SpokenAnswers.countdown(trip, today: thanksgiving, unit: .sleeps) == "12 sleeps until Epic Universe.")
        #expect(SpokenAnswers.countdown(trip, today: thanksgiving.adding(days: 12), unit: .sleeps) == "Epic Universe is today!")
        #expect(SpokenAnswers.countdown(nil, today: thanksgiving, unit: .days) == "There are no countdowns coming up.")
    }
}

@Suite struct NewSettingsTests {
    @Test func newSectionsHaveFriendlyDefaults() {
        let settings = HubSettings()
        #expect(settings.photoFrame.isEnabled)
        #expect(settings.photoFrame.startAfterMinutes == 10)
        #expect(settings.photoFrame.secondsPerPhoto == 15)
        #expect(settings.photoFrame.sources.isEmpty)
        #expect(settings.countdowns.unit == .sleeps)
        #expect(settings.countdowns.calendarIDs.isEmpty)
        #expect(settings.meals.calendarID == nil)
        #expect(settings.weather.showsAlerts)
    }

    @Test func filesFromBeforeTheseFeaturesStillLoad() throws {
        let old = #"{"units":"metric","weather":{"places":[]},"parks":{"favoriteAttractionIDs":["a"]}}"#
        let settings = try JSONDecoder().decode(HubSettings.self, from: Data(old.utf8))
        #expect(settings.units == .metric)
        #expect(settings.weather.places.isEmpty)
        #expect(settings.weather.showsAlerts)
        #expect(settings.photoFrame == PhotoFrameSettings())
        #expect(settings.countdowns == CountdownSettings())
        #expect(settings.meals == MealSettings())
    }

    @Test func photoFrameTimesStayInRange() throws {
        let json = #"{"startAfterMinutes":0,"secondsPerPhoto":1}"#
        let low = try JSONDecoder().decode(PhotoFrameSettings.self, from: Data(json.utf8))
        #expect(low.startAfterMinutes == 1)
        #expect(low.secondsPerPhoto == 5)
        let high = try JSONDecoder().decode(PhotoFrameSettings.self, from: Data(#"{"startAfterMinutes":999,"secondsPerPhoto":9999}"#.utf8))
        #expect(high.startAfterMinutes == 120)
        #expect(high.secondsPerPhoto == 600)
    }

    @Test func everythingSurvivesASaveAndLoad() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora-tests-\(UUID().uuidString)")
            .appendingPathComponent("settings.json")
        let store = SettingsStore(fileURL: file)
        var settings = HubSettings()
        settings.countdowns = CountdownSettings(calendarIDs: ["countdowns"], unit: .days)
        settings.meals = MealSettings(calendarID: "meals")
        settings.photoFrame = PhotoFrameSettings(
            isEnabled: false,
            sources: [.album(id: "album-1", name: "Family"), .onThisDay, .atTheParks, .allPhotos],
            startAfterMinutes: 5,
            secondsPerPhoto: 30,
            shuffles: false,
            skipsScreenshots: false,
            showsWholePhotos: false,
            showsCaptions: false
        )
        settings.weather.showsAlerts = false
        try store.save(settings)
        #expect(store.load() == settings)

        let rides = JSONFile<[RideDirectoryEntry]>(url: file.deletingLastPathComponent().appendingPathComponent("rides.json"))
        #expect(rides.load() == nil)
        let entry = RideDirectoryEntry(id: "r", name: "Slinky Dog Dash", parkID: "p", parkName: "Disney's Hollywood Studios", destinationID: "d")
        try rides.save([entry])
        #expect(rides.load() == [entry])
    }
}

@Suite struct WeightedLayoutTests {
    @Test func heavierTilesGetMoreRoom() {
        let tiles = ["calendar", "weather", "meals", "parks", "countdowns"]
        let weights = [2, 1.6, 1, 2, 1]
        #expect(BoardLayout.columns(for: tiles, weights: weights, columnCount: 3) == [["calendar"], ["weather", "meals"], ["parks", "countdowns"]])
        #expect(BoardLayout.columns(for: tiles, weights: weights, columnCount: 2) == [["calendar", "weather"], ["meals", "parks", "countdowns"]])
        #expect(BoardLayout.columns(for: tiles, weights: weights, columnCount: 1) == [tiles])
        #expect(BoardLayout.columns(for: ["a", "b", "c"], weights: [3, 1, 1], columnCount: 2) == [["a"], ["b", "c"]])
        #expect(BoardLayout.columns(for: ["a", "b", "c"], weights: [1, 1, 3], columnCount: 2) == [["a", "b"], ["c"]])
        #expect(BoardLayout.columns(for: ["a", "b"], weights: [], columnCount: 2) == [["a"], ["b"]])
    }
}
