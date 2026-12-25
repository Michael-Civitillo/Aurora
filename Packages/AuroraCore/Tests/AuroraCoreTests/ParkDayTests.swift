import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)
private let orlandoParks = ParksSettings.orlandoParks
private let magicKingdom = "75ea578a-adc8-4116-a54d-dccb60765ef9"

private func event(_ title: String, day offset: Int = 0, hour: Double? = nil, hours: Double = 10, days: Int = 1) -> AgendaEvent {
    let dayStart = nov26Orlando + Double(offset) * 86_400
    if let hour {
        let start = instant(dayStart + hour * 3600)
        return AgendaEvent(id: title, title: title, start: start, end: start.addingTimeInterval(hours * 3600), calendarID: "family")
    }
    return AgendaEvent(
        id: title, title: title, start: instant(dayStart),
        end: instant(dayStart + Double(days) * 86_400 - 1), isAllDay: true, calendarID: "family"
    )
}

@Suite struct ParkDayFinderTests {
    @Test func parksAnswerToTheirEverydayNames() {
        #expect(ParkDayFinder.aliases(for: "Magic Kingdom Park") == ["magic kingdom park", "magic kingdom"])
        #expect(ParkDayFinder.aliases(for: "Disney's Hollywood Studios") == ["disneys hollywood studios", "hollywood studios"])
        #expect(ParkDayFinder.aliases(for: "Universal Studios Florida").contains("universal studios"))
        #expect(!ParkDayFinder.aliases(for: "Universal Studios Florida").contains("studios"))
        #expect(ParkDayFinder.aliases(for: "Universal Epic Universe") == ["universal epic universe", "epic universe"])
        #expect(ParkDayFinder.aliases(for: "Disney's Animal Kingdom Theme Park").contains("animal kingdom"))
        #expect(ParkDayFinder.aliases(for: "EPCOT") == ["epcot"])
    }

    @Test func shortNamesForSpeechAndHeadings() {
        #expect(ParkDayFinder.shortName("Magic Kingdom Park") == "Magic Kingdom")
        #expect(ParkDayFinder.shortName("Disney's Hollywood Studios") == "Hollywood Studios")
        #expect(ParkDayFinder.shortName("Disney's Animal Kingdom Theme Park") == "Animal Kingdom")
        #expect(ParkDayFinder.shortName("Disney's Typhoon Lagoon Water Park") == "Typhoon Lagoon")
        #expect(ParkDayFinder.shortName("Universal Studios Florida") == "Universal Studios")
        #expect(ParkDayFinder.shortName("Universal Islands of Adventure") == "Islands of Adventure")
        #expect(ParkDayFinder.shortName("Universal Epic Universe") == "Epic Universe")
        #expect(ParkDayFinder.shortName("EPCOT") == "EPCOT")
    }

    @Test func titlesNameTheirPark() {
        func named(_ title: String) -> String? { ParkDayFinder.park(mentionedIn: title, among: orlandoParks)?.name }
        #expect(named("Magic Kingdom day") == "Magic Kingdom Park")
        #expect(named("🎢 Epic Universe") == "Universal Epic Universe")
        #expect(named("Hollywood Studios with Grandma") == "Disney's Hollywood Studios")
        #expect(named("Universal Studios!") == "Universal Studios Florida")
        #expect(named("Animal Kingdom + dinner at Tusker House") == "Disney's Animal Kingdom Theme Park")
        #expect(named("EPCOT, then Magic Kingdom") == "EPCOT")
        #expect(named("Magic Kingdom, then EPCOT") == "Magic Kingdom Park")
        #expect(named("Islands of Adventure") == "Universal Islands of Adventure")
        #expect(named("Universal day") == nil)
        #expect(named("Studios day") == nil)
        #expect(named("The kingdom of magic") == nil)
    }

    @Test func onlyRealVisitsCount() {
        let events = [
            event("Book Magic Kingdom dining", hour: 10, hours: 0.5),
            event("Soccer practice", hour: 15, hours: 1),
            event("Magic Kingdom day", day: 2, hour: 9, hours: 10),
            event("🎢 Epic Universe", day: 16, days: 2),
        ]
        func park(on offset: Int) -> String? {
            ParkDayFinder.parkDay(on: thanksgiving.adding(days: offset), events: events, parks: orlandoParks, timeZone: newYork)?.park.name
        }
        #expect(park(on: 0) == nil)
        #expect(park(on: 2) == "Magic Kingdom Park")
        #expect(park(on: 16) == "Universal Epic Universe")
        #expect(park(on: 17) == "Universal Epic Universe")
        #expect(park(on: 18) == nil)
        let found = ParkDayFinder.parkDay(on: thanksgiving.adding(days: 2), events: events, parks: orlandoParks, timeZone: newYork)
        #expect(found?.eventTitle == "Magic Kingdom day")
        #expect(found?.day == thanksgiving.adding(days: 2))
    }
}

@Suite struct ShowScheduleTests {
    @Test func headlinersAreParadesAndEveningShows() throws {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0))
        let kingdom = ShowSchedule.headliners(in: live.attractions, parkID: magicKingdom, on: thanksgiving, timeZone: newYork)
        #expect(kingdom == [
            Performance(name: "Frozen Holiday Surprise", time: instant(nov26Orlando + 18.25 * 3600)),
            Performance(name: "Happily Ever After", time: instant(nov26Orlando + 20 * 3600)),
        ])
        let studios = ShowSchedule.headliners(in: live.attractions, parkID: "288747d1-8b4f-4a64-867e-ea7c9b27bad8", on: thanksgiving, timeZone: newYork)
        #expect(studios.map(\.name) == ["Fantasmic!"])
        let animalKingdom = ShowSchedule.headliners(in: live.attractions, parkID: "1c84a229-8862-4648-9c71-378ddd2c7693", on: thanksgiving, timeZone: newYork)
        #expect(animalKingdom.map(\.name) == ["Tree of Life Awakenings"])
        #expect(ShowSchedule.headliners(in: live.attractions, parkID: magicKingdom, on: thanksgiving.adding(days: 1), timeZone: newYork).isEmpty)
    }

    @Test func daytimeParadesCount() {
        let parade = LiveAttraction(
            id: "p", name: "Festival of Fantasy Parade", kind: .show, parkID: "park", status: .operating,
            showtimes: [TimeSpan(start: instant(nov26Orlando + 12 * 3600), label: "Performance Time"),
                        TimeSpan(start: instant(nov26Orlando + 15 * 3600), label: "Performance Time")]
        )
        let band = LiveAttraction(
            id: "b", name: "Street band", kind: .show, parkID: "park", status: .operating,
            showtimes: [TimeSpan(start: instant(nov26Orlando + 13 * 3600), label: "Performance Time")]
        )
        let found = ShowSchedule.headliners(in: [parade, band], parkID: "park", on: thanksgiving, timeZone: newYork)
        #expect(found.map(\.name) == ["Festival of Fantasy Parade", "Festival of Fantasy Parade"])
    }
}

@Suite struct ParkLocationTests {
    @Test func aParkKnowsWhereItIs() throws {
        let location = try ThemeParksWiki.parseLocation(Fixture.data("themeparks_entity_park"))
        #expect(location.id == magicKingdom)
        #expect(location.name == "Magic Kingdom Park")
        #expect(abs(location.latitude - 28.4160036778) < 0.000001)
        #expect(abs(location.longitude + 81.5811902834) < 0.000001)
        #expect(location.timeZoneID == "America/New_York")
        #expect(location.place.id == "park-\(magicKingdom)")
        #expect(location.place.timeZoneID == "America/New_York")
        #expect(throws: FeedError.self) { try ThemeParksWiki.parseLocation(Data(#"{"id":"x","name":"Nowhere"}"#.utf8)) }
    }

    @Test func theClientAsksForTheParkEntity() async throws {
        let body = try Fixture.data("themeparks_entity_park")
        let http = StubHTTPClient { _ in HTTPResponse(statusCode: 200, data: body) }
        let location = try await ThemeParksWikiClient(http: http).location(ofPark: magicKingdom)
        #expect(location.name == "Magic Kingdom Park")
        #expect(http.urls.map(\.absoluteString) == ["https://api.themeparks.wiki/v1/entity/\(magicKingdom)"])
    }
}

@Suite struct RainOutlookTests {
    private func hours(_ chances: [Int?], from hour: Double) -> [HourlyWeather] {
        chances.enumerated().map { offset, chance in
            HourlyWeather(time: instant(nov26Orlando + (hour + Double(offset)) * 3600), temperatureC: 20, precipitationChance: chance, condition: .rain, isDay: true)
        }
    }

    @Test func wetHoursJoinIntoWindows() {
        let hourly = hours([10, 20, 60, 70, 40, 55, 80, nil, 10], from: 12)
        let windows = RainOutlook.windows(in: hourly, from: instant(nov26Orlando + 8 * 3600), to: instant(nov26Orlando + 23 * 3600))
        #expect(windows == [
            RainWindow(start: instant(nov26Orlando + 14 * 3600), end: instant(nov26Orlando + 16 * 3600), peakChance: 70),
            RainWindow(start: instant(nov26Orlando + 17 * 3600), end: instant(nov26Orlando + 19 * 3600), peakChance: 80),
        ])
        // Only the part of the day that matters: a park closing at 3 PM never sees the later rain.
        let early = RainOutlook.windows(in: hourly, from: instant(nov26Orlando + 8 * 3600), to: instant(nov26Orlando + 15 * 3600))
        #expect(early == [RainWindow(start: instant(nov26Orlando + 14 * 3600), end: instant(nov26Orlando + 15 * 3600), peakChance: 60)])
        #expect(RainOutlook.windows(in: hourly, from: instant(0), to: instant(nov26Orlando + 23 * 3600), threshold: 90).isEmpty)
    }

    @Test func aDryDayIsMoreThanOneWithNoRainLikely() {
        /// Hours from 1 PM on.
        func sky(_ chances: [Int?], _ condition: WeatherCondition) -> [HourlyWeather] {
            chances.enumerated().map { offset, chance in
                HourlyWeather(time: instant(nov26Orlando + Double(13 + offset) * 3600), temperatureC: 30, precipitationChance: chance, condition: condition, isDay: true)
            }
        }
        let opens = instant(nov26Orlando + 9 * 3600)
        let closes = instant(nov26Orlando + 22 * 3600)
        // Storms all afternoon, with rain not quite likely in any one hour of it.
        let stormy = sky([45, 45, 45, 45], .thunderstorm)
        #expect(RainOutlook.windows(in: stormy, from: opens, to: closes).isEmpty)
        #expect(RainOutlook.staysDry(in: stormy, from: opens, to: closes) == false)
        #expect(RainOutlook.staysDry(in: sky([5, 45, 5], .partlyCloudy), from: opens, to: closes) == false)
        #expect(RainOutlook.staysDry(in: sky([nil], .showers), from: opens, to: closes) == false)
        // A slight chance is as good as it gets on many a day in Florida.
        #expect(RainOutlook.staysDry(in: sky([0, 19, nil], .partlyCloudy), from: opens, to: closes) == true)
        // Rain after the park closes doesn't count, and a forecast that doesn't reach the
        // hours that matter says nothing about them.
        let early = sky([5, 5], .clear) + sky([nil, nil, 90], .heavyRain).suffix(1)
        #expect(RainOutlook.staysDry(in: early, from: opens, to: instant(nov26Orlando + 15 * 3600)) == true)
        #expect(RainOutlook.staysDry(in: stormy, from: opens, to: instant(nov26Orlando + 13 * 3600)) == nil)
        #expect(RainOutlook.staysDry(in: stormy, from: instant(nov26Orlando + 17 * 3600), to: closes) == nil)
        #expect(RainOutlook.staysDry(in: [], from: opens, to: closes) == nil)
    }

    @Test func aRainyForecastDayFromTheFixture() throws {
        let report = try OpenMeteo.parseForecast(Fixture.data("openmeteo_forecast_documented"), place: .orlando, fetchedAt: instant(0))
        let friday = nov26Orlando + 86_400
        let windows = RainOutlook.windows(in: report.hourly, from: instant(friday + 9 * 3600), to: instant(friday + 21 * 3600))
        #expect(windows == [RainWindow(start: instant(friday + 9 * 3600), end: instant(friday + 21 * 3600), peakChance: 70)])
    }
}

@Suite struct WaitHistoryTests {
    private func disney() throws -> [LiveAttraction] {
        try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0)).attractions
    }

    @Test func waitsAreRecordedOncePerQuarterHour() throws {
        var history = WaitHistory()
        let attractions = try disney()
        let threeThirty = instant(nov26Orlando + 15.5 * 3600)
        let first = history.record(attractions, at: threeThirty, timeZone: newYork)
        let tenMinutesLater = history.record(attractions, at: threeThirty.addingTimeInterval(600), timeZone: newYork)
        let nextQuarter = history.record(attractions, at: threeThirty.addingTimeInterval(900), timeZone: newYork)
        #expect(first)
        #expect(!tenMinutesLater)
        #expect(nextQuarter)
        #expect(history.dayCount == 1)

        let tron = try #require(attractions.first { $0.name == "TRON Lightcycle / Run" })
        let cell = try #require(history.rides[tron.id]?.weekday[15])
        #expect(cell == WaitHistory.Cell(count: 2, total: 210))
        #expect(history.rides[tron.id]?.weekend[15] == WaitHistory.Cell())
        // Rides that are down or closed post no wait and are not recorded.
        let toyStory = try #require(attractions.first { $0.name == "Toy Story Mania!" })
        #expect(history.rides[toyStory.id] == nil)
    }

    @Test func aClockThatRanAheadHoldsNothingUp() throws {
        var history = WaitHistory()
        let attractions = try disney()
        let now = instant(nov26Orlando + 15.5 * 3600)
        // A sample from next year, and then the clock was put right.
        history.record(attractions, at: now.addingTimeInterval(365 * 86_400), timeZone: newYork)
        let putRight = history.record(attractions, at: now, timeZone: newYork)
        let sameQuarter = history.record(attractions, at: now.addingTimeInterval(60), timeZone: newYork)
        let nextQuarter = history.record(attractions, at: now.addingTimeInterval(900), timeZone: newYork)
        #expect(putRight)
        #expect(!sameQuarter)
        #expect(nextQuarter)
    }

    @Test func typicalWaitsNeedEnoughSamples() throws {
        var history = WaitHistory()
        let attractions = try disney()
        let tron = try #require(attractions.first { $0.name == "TRON Lightcycle / Run" })
        for quarter in 0..<3 {
            history.record(attractions, at: instant(nov26Orlando + 15 * 3600 + Double(quarter) * 900), timeZone: newYork)
        }
        let typical = history.typicalWaits(rideID: tron.id, on: thanksgiving, timeZone: newYork)
        #expect(typical == [WaitForecastPoint(time: instant(nov26Orlando + 15 * 3600), waitMinutes: 105)])
        #expect(history.typicalWaits(rideID: tron.id, on: thanksgiving, timeZone: newYork, minimumSamples: 4).isEmpty)
        // Saturday is a weekend day, and nothing has been seen on a weekend yet.
        #expect(history.typicalWaits(rideID: tron.id, on: thanksgiving.adding(days: 2), timeZone: newYork).isEmpty)
        #expect(history.typicalWaits(rideID: "unknown", on: thanksgiving, timeZone: newYork).isEmpty)
    }

    @Test func weekendsAreKeptApart() throws {
        var history = WaitHistory()
        let attractions = try disney()
        let saturdayNoon = instant(nov26Orlando + 2 * 86_400 + 12 * 3600)
        history.record(attractions, at: saturdayNoon, timeZone: newYork)
        let tron = try #require(attractions.first { $0.name == "TRON Lightcycle / Run" })
        #expect(history.rides[tron.id]?.weekend[12].count == 1)
        #expect(history.rides[tron.id]?.weekday[12].count == 0)
        #expect(WaitHistory.isWeekend(thanksgiving.adding(days: 2)))
        #expect(WaitHistory.isWeekend(thanksgiving.adding(days: 3)))
        #expect(!WaitHistory.isWeekend(thanksgiving))
    }

    @Test func historyGivesBestTimesWhereTheFeedHasNone() {
        var history = WaitHistory()
        func ride(_ wait: Int) -> LiveAttraction {
            LiveAttraction(id: "stardust", name: "Stardust Racers", kind: .ride, parkID: "epic", status: .operating, hasStandbyQueue: true, standbyWait: wait)
        }
        // The Wednesday to Friday of the week before: afternoons at 60 minutes, evenings at 20.
        for day in -8 ... -6 {
            for (hour, wait) in [(15.0, 60), (20.0, 20)] {
                for quarter in 0..<4 {
                    let time = nov26Orlando + Double(day) * 86_400 + hour * 3600 + Double(quarter) * 900
                    history.record([ride(wait)], at: instant(time), timeZone: newYork)
                }
            }
        }
        #expect(history.dayCount == 3)
        var today = ride(60)
        today.forecast = history.typicalWaits(rideID: "stardust", on: thanksgiving, timeZone: newYork)
        #expect(today.forecast.map(\.waitMinutes) == [60, 20])
        let best = RideForecast.suggestion(for: today, now: instant(nov26Orlando + 15.5 * 3600), closing: instant(nov26Orlando + 22 * 3600))
        #expect(best == WaitForecastPoint(time: instant(nov26Orlando + 20 * 3600), waitMinutes: 20))
    }

    @Test func historySurvivesASave() throws {
        var history = WaitHistory()
        history.record(try disney(), at: instant(nov26Orlando + 12 * 3600), timeZone: newYork)
        let file = JSONFile<WaitHistory>(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora-tests-\(UUID().uuidString)")
            .appendingPathComponent("wait-history.json"))
        try file.save(history)
        #expect(file.load() == history)
        #expect(!history.rides.isEmpty)
    }
}

@Suite struct BriefingTests {
    private let sevenFifteen = instant(nov26Orlando + 7.25 * 3600)

    private func hours(_ opens: Double, _ closes: Double, kind: ParkHours.Kind = .operating) -> ParkHours {
        ParkHours(day: thanksgiving, kind: kind, opens: instant(nov26Orlando + opens * 3600), closes: instant(nov26Orlando + closes * 3600))
    }

    @Test func aFullMorning() {
        let briefing = Briefing(
            now: sevenFifteen,
            timeZone: newYork,
            units: .us,
            weather: Briefing.Weather(placeName: "Orlando", currentC: 20, condition: .partlyCloudy, highC: 26, tip: "Bring an umbrella."),
            alert: WeatherAlert(id: "a", event: "Heat Advisory", severity: .moderate,
                                onset: sevenFifteen.addingTimeInterval(-3600), ends: sevenFifteen.addingTimeInterval(10 * 3600)),
            events: [
                event("Breakfast", hour: 6.5, hours: 0.5),
                event("Pajama day at school"),
                event("School drop-off", hour: 8.25, hours: 0.5),
                event("Soccer practice", hour: 15.5, hours: 1),
            ],
            park: Briefing.ParkPlan(
                parkName: "Magic Kingdom Park",
                hours: hours(8, 23),
                earlyEntry: hours(7.5, 8, kind: .ticketedEvent),
                rain: [RainWindow(start: instant(nov26Orlando + 15 * 3600), end: instant(nov26Orlando + 17 * 3600), peakChance: 60)],
                headliners: [Performance(name: "Happily Ever After", time: instant(nov26Orlando + 20 * 3600))],
                timeZone: newYork
            ),
            dinner: event("🌮 Taco night"),
            countdown: Countdown(id: "c", title: "Sam turns 9", emoji: "🎂", firstDay: thanksgiving.adding(days: 11)),
            countdownUnit: .sleeps
        )
        #expect(SpokenAnswers.briefing(briefing) == [
            "Good morning! It's Thursday, November 26.",
            "In Orlando it's 68 degrees and partly cloudy, with a high of 79. Bring an umbrella.",
            "There's a Heat Advisory until 5:15 PM.",
            "It's Magic Kingdom day! It's open from 8 AM to 11 PM, with early entry at 7:30 AM. Rain is likely from 3 PM to 5 PM. Happily Ever After is at 8 PM.",
            "On the calendar: Pajama day at school, School drop-off at 8:15 AM and Soccer practice at 3:30 PM.",
            "Dinner tonight is Taco night.",
            "11 sleeps until Sam turns 9!",
        ].joined(separator: " "))
    }

    @Test func aQuietDay() {
        let briefing = Briefing(now: sevenFifteen, timeZone: newYork, events: [])
        #expect(SpokenAnswers.briefing(briefing) == "Good morning! It's Thursday, November 26. There's nothing else on the calendar today.")
    }

    @Test func aBusyDayIsShortened() {
        let busy = (0..<7).map { event("Event \($0)", hour: 9 + Double($0), hours: 0.5) }
        let text = SpokenAnswers.briefing(Briefing(now: sevenFifteen, timeZone: newYork, events: busy))
        #expect(text.hasSuffix("On the calendar: Event 0 at 9 AM, Event 1 at 10 AM, Event 2 at 11 AM, Event 3 at noon, Event 4 at 1 PM, and 2 more."))
        let single = SpokenAnswers.briefing(Briefing(now: sevenFifteen, timeZone: newYork, events: [event("Dentist", hour: 9, hours: 1)]))
        #expect(single.hasSuffix("On the calendar: Dentist at 9 AM."))
    }

    @Test func tomorrowsParkPreview() {
        let plan = Briefing.ParkPlan(parkName: "Universal Epic Universe", isTomorrow: true, timeZone: newYork)
        #expect(SpokenAnswers.parkPlan(plan) == "Tomorrow is Epic Universe day! There are no hours posted yet.")
    }

    @Test func paradesPlayMoreThanOnce() {
        let parade = { (hour: Double) in Performance(name: "Festival of Fantasy Parade", time: instant(nov26Orlando + hour * 3600)) }
        let shows = [parade(15), Performance(name: "Happily Ever After", time: instant(nov26Orlando + 20 * 3600)), parade(12),
                     Performance(name: "Late show", time: instant(nov26Orlando + 22 * 3600))]
        #expect(SpokenAnswers.showsSentence(shows, timeZone: newYork) == "Festival of Fantasy Parade is at noon and 3 PM, and Happily Ever After is at 8 PM.")
        #expect(SpokenAnswers.showsSentence([], timeZone: newYork) == nil)
    }

    @Test func spokenDates() {
        #expect(SpokenTime.date(thanksgiving) == "Thursday, November 26")
        #expect(SpokenTime.date(LocalDay(year: 2027, month: 1, day: 1)) == "Friday, January 1")
    }

    @Test func theBriefingPlaysOnceInItsHour() {
        let settings = BriefingSettings(speaksAloud: true, minuteOfDay: 7 * 60 + 15)
        func due(_ hour: Double, day offset: Int = 0, last: LocalDay? = nil, settings: BriefingSettings = settings) -> Bool {
            BriefingSchedule.isDue(now: instant(nov26Orlando + Double(offset) * 86_400 + hour * 3600), timeZone: newYork, settings: settings, lastPlayed: last)
        }
        #expect(due(7.25))
        #expect(due(7.5))
        #expect(!due(7.1))
        #expect(!due(8.3))
        #expect(!due(7.5, last: thanksgiving))
        #expect(due(7.5, day: 1, last: thanksgiving))
        var weekdays = settings
        weekdays.weekdaysOnly = true
        #expect(due(7.5, settings: weekdays))
        #expect(!due(7.5, day: 2, settings: weekdays))
        var off = settings
        off.speaksAloud = false
        #expect(!due(7.5, settings: off))
    }

    @Test func newSettingsDefaultsAndOldFiles() throws {
        let settings = HubSettings()
        #expect(!settings.briefing.speaksAloud)
        #expect(settings.briefing.minuteOfDay == 435)
        #expect(settings.parks.recordsHistory)
        let old = try JSONDecoder().decode(HubSettings.self, from: Data(#"{"parks":{"sort":"name"},"briefing":{"minuteOfDay":5000}}"#.utf8))
        #expect(old.parks.recordsHistory)
        #expect(old.parks.sort == .name)
        #expect(old.briefing.minuteOfDay == 1439)
    }
}

@Suite struct ParkDayPlanTests {
    private let schedules: [ParkSchedule] = (try? ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_wdw"))) ?? []

    private func featured(_ title: String, day offset: Int = 0, at hour: Double, closing: Double? = nil) -> FeaturedParkDay? {
        let events = [
            event(title, day: offset, hour: 9, hours: 10),
            event("🎢 Epic Universe", day: 1),
        ]
        return ParkDayFinder.featured(
            at: instant(nov26Orlando + hour * 3600), events: events, parks: orlandoParks, timeZone: newYork,
            closing: { _ in closing.map { instant(nov26Orlando + $0 * 3600) } }
        )
    }

    @Test func todaysParkDayIsFeaturedAllDay() {
        #expect(featured("Magic Kingdom day", at: 6)?.parkDay.park.name == "Magic Kingdom Park")
        #expect(featured("Magic Kingdom day", at: 6)?.isTomorrow == false)
        // Still at the park at 9 PM, so tomorrow's trip waits.
        #expect(featured("Magic Kingdom day", at: 21, closing: 23)?.isTomorrow == false)
        // Once the park has closed for the night, tomorrow's trip takes over.
        let after = featured("Magic Kingdom day", at: 23.5, closing: 23)
        #expect(after?.isTomorrow == true)
        #expect(after?.parkDay.park.name == "Universal Epic Universe")
    }

    @Test func theEveningBeforeGetsAPreview() {
        #expect(featured("Soccer practice", at: 16.9) == nil)
        let preview = featured("Soccer practice", at: 17)
        #expect(preview?.isTomorrow == true)
        #expect(preview?.parkDay.day == thanksgiving.adding(days: 1))
        #expect(featured("Soccer practice", day: 2, at: 20) != nil)
        #expect(featured("Soccer practice", day: 2, at: 20)?.parkDay.park.name == "Universal Epic Universe")
        let quiet = ParkDayFinder.featured(at: instant(nov26Orlando + 20 * 3600), events: [], parks: orlandoParks, timeZone: newYork)
        #expect(quiet == nil)
    }

    @Test func earlyEntryIsTheExtraHourBeforeOpening() throws {
        let kingdom = try #require(schedules.first { $0.id == magicKingdom })
        let early = try #require(kingdom.earlyEntry(on: thanksgiving))
        #expect(early.opens == instant(nov26Orlando + 7.5 * 3600))
        // The evening party on Friday is not early entry.
        let friday = try #require(kingdom.earlyEntry(on: thanksgiving.adding(days: 1)))
        #expect(friday.opens == instant(nov26Orlando + 86_400 + 8.5 * 3600))
        let beach = try #require(schedules.first { $0.name == "Disney's Blizzard Beach Water Park" })
        #expect(beach.earlyEntry(on: thanksgiving) == nil)
    }

    @Test func stormsNotLikelyInAnyOneHourAreStillInThePlan() throws {
        let today = try #require(featured("Magic Kingdom day", at: 7))
        let stormy = (13..<20).map { hour in
            HourlyWeather(time: instant(nov26Orlando + Double(hour) * 3600), temperatureC: 31, precipitationChance: 45, condition: .thunderstorm, isDay: true)
        }
        func plan(_ forecast: [HourlyWeather], at hour: Double) -> Briefing.ParkPlan {
            Briefing.ParkPlan(featured: today, schedule: nil, forecast: forecast, attractions: [],
                              now: instant(nov26Orlando + hour * 3600), fallbackTimeZone: newYork)
        }
        let morning = plan(stormy, at: 7)
        #expect(morning.rain.isEmpty)
        #expect(morning.staysDry == false)
        // So the day's tip about storms stands.
        let day = DailyWeather(day: thanksgiving, highC: 31, lowC: 24, precipitationChance: 45, condition: .thunderstorm)
        #expect(WeatherAdvice.tips(for: day, staysDry: morning.staysDry == true).first?.text == "Storms likely. Plan some indoor time.")
        // Nothing is claimed about hours the forecast doesn't reach, as when it is from last week.
        #expect(plan(stormy, at: 20.5).staysDry == nil)
        #expect(plan([], at: 7).staysDry == nil)
    }

    @Test func aPlanForTheDay() throws {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0))
        let kingdom = try #require(schedules.first { $0.id == magicKingdom })
        let today = try #require(featured("Magic Kingdom day", at: 7))
        let rainy = (0..<24).map { hour in
            HourlyWeather(time: instant(nov26Orlando + Double(hour) * 3600), temperatureC: 24,
                          precipitationChance: (15...16).contains(hour) || hour == 6 ? 60 : 10, condition: .rain, isDay: true)
        }
        let plan = Briefing.ParkPlan(featured: today, schedule: kingdom, forecast: rainy, attractions: live.attractions,
                                     now: instant(nov26Orlando + 7 * 3600), fallbackTimeZone: .gmt)
        #expect(plan.parkName == "Magic Kingdom Park")
        #expect(plan.hours?.opens == instant(nov26Orlando + 8 * 3600))
        #expect(plan.earlyEntry?.opens == instant(nov26Orlando + 7.5 * 3600))
        // Rain at 6 AM is before the park opens.
        #expect(plan.rain == [RainWindow(start: instant(nov26Orlando + 15 * 3600), end: instant(nov26Orlando + 17 * 3600), peakChance: 60)])
        #expect(plan.headliners.map(\.name) == ["Frozen Holiday Surprise", "Happily Ever After"])
        // Thanksgiving, with longer hours than the park's other day in the schedule.
        #expect(plan.crowd == .busy)
        #expect(SpokenAnswers.parkPlan(plan) == "It's Magic Kingdom day! It's open from 8 AM to 11 PM, with early entry at 7:30 AM. Expect a busy day. Rain is likely from 3 PM to 5 PM. Frozen Holiday Surprise is at 6:15 PM, and Happily Ever After is at 8 PM.")

        // Later on, shows that have started drop off.
        let evening = Briefing.ParkPlan(featured: today, schedule: kingdom, forecast: rainy, attractions: live.attractions,
                                        now: instant(nov26Orlando + 19 * 3600), fallbackTimeZone: .gmt)
        #expect(evening.headliners.map(\.name) == ["Happily Ever After"])
        #expect(evening.rain.isEmpty)

        // Tomorrow's show times are not known yet, and without hours a typical day is assumed.
        let preview = FeaturedParkDay(parkDay: ParkDay(park: today.parkDay.park, day: thanksgiving.adding(days: 1), eventTitle: "x"), isTomorrow: true)
        let tomorrow = Briefing.ParkPlan(featured: preview, schedule: nil, forecast: [], attractions: live.attractions,
                                         now: instant(nov26Orlando + 19 * 3600), fallbackTimeZone: newYork)
        #expect(tomorrow.headliners.isEmpty)
        #expect(tomorrow.hours == nil)
        // The crowd still comes from the time of year: the Friday after Thanksgiving.
        #expect(tomorrow.crowd == .quiet)
        #expect(SpokenAnswers.parkPlan(tomorrow) == "Tomorrow is Magic Kingdom day! There are no hours posted yet. Crowds should be light.")
    }
}

@Suite struct PartyNightTests {
    @Test func showsAfterClosingAreForTicketedEvents() throws {
        let schedules = try ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_wdw"))
        let kingdom = try #require(schedules.first { $0.id == magicKingdom })
        let friday = nov26Orlando + 86_400
        func show(_ name: String, at hours: Double...) -> LiveAttraction {
            LiveAttraction(id: name, name: name, kind: .show, parkID: magicKingdom, status: .operating,
                           showtimes: hours.map { TimeSpan(start: instant(friday + $0 * 3600), label: "Performance Time") })
        }
        // On the Friday, the park closes at 6 PM for a party.
        let attractions = [
            show("Festival of Fantasy Parade", at: 12, 14),
            show("Party Parade", at: 20.5, 23),
            show("Party Fireworks", at: 22),
        ]
        let park = try #require(ParksSettings.orlandoParks.first { $0.id == magicKingdom })
        let featured = FeaturedParkDay(parkDay: ParkDay(park: park, day: thanksgiving.adding(days: 1), eventTitle: "Magic Kingdom day"), isTomorrow: false)
        let plan = Briefing.ParkPlan(featured: featured, schedule: kingdom, forecast: [], attractions: attractions,
                                     now: instant(friday + 7 * 3600), fallbackTimeZone: .gmt)
        #expect(plan.hours?.closes == instant(friday + 18 * 3600))
        #expect(plan.headliners.map(\.name) == ["Festival of Fantasy Parade", "Festival of Fantasy Parade"])
        #expect(SpokenAnswers.parkPlan(plan).hasSuffix("Festival of Fantasy Parade is at noon and 2 PM."))
    }

    @Test func performancesGroupByShow() {
        let at = { (hour: Double) in instant(nov26Orlando + hour * 3600) }
        let grouped = ShowSchedule.grouped([
            Performance(name: "B", time: at(20)), Performance(name: "A", time: at(15)),
            Performance(name: "B", time: at(18)), Performance(name: "A", time: at(12)),
        ])
        #expect(grouped == [ShowTimes(name: "A", times: [at(12), at(15)]), ShowTimes(name: "B", times: [at(18), at(20)])])
        #expect(ShowSchedule.grouped([]).isEmpty)
    }
}

@Suite struct WaitHistoryMoreTests {
    @Test func oneSampleCoversEveryResort() throws {
        let disney = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0))
        var universal = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(0))
        universal.timeZoneID = "America/Los_Angeles"
        var history = WaitHistory()
        let threePM = instant(nov26Orlando + 15 * 3600)
        let recorded = history.record([disney, universal], at: threePM)
        let again = history.record([disney, universal], at: threePM.addingTimeInterval(60))
        #expect(recorded)
        #expect(!again)
        let disneyRide = try #require(disney.attractions.first { $0.currentWait != nil })
        let universalRide = try #require(universal.attractions.first { $0.currentWait != nil })
        #expect(history.rides[disneyRide.id]?.weekday[15].count == 1)
        // Noon on the west coast.
        #expect(history.rides[universalRide.id]?.weekday[12].count == 1)
    }

    @Test func demoHistoryLooksLikeAParkDay() throws {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(0))
        let history = WaitHistory.sample(for: live.attractions, today: thanksgiving)
        #expect(history.dayCount == 21)
        #expect(history.days.contains(thanksgiving.adding(days: -1)))
        #expect(!history.days.contains(thanksgiving))
        let rides = live.attractions.filter { $0.kind == .ride }
        #expect(rides.allSatisfy { history.rides[$0.id] != nil })
        let ride = try #require(rides.first)
        let typical = history.typicalWaits(rideID: ride.id, on: thanksgiving, timeZone: newYork)
        #expect(typical.count == 15)
        let byHour = Dictionary(uniqueKeysWithValues: typical.map { (NightSchedule.minuteOfDay(for: $0.time, in: newYork) / 60, $0.waitMinutes) })
        #expect(byHour[12]! > byHour[8]!)
        #expect(byHour[12]! > byHour[22]!)
        let saturday = history.typicalWaits(rideID: ride.id, on: thanksgiving.adding(days: 2), timeZone: newYork)
        #expect(saturday.map(\.waitMinutes).reduce(0, +) > typical.map(\.waitMinutes).reduce(0, +))
        #expect(WaitHistory.sample(for: live.attractions, today: thanksgiving) == history)
    }
}

@Suite struct ShowLineupTests {
    private let friday = nov26Orlando + 86_400

    private func show(_ name: String, park: String = magicKingdom, _ times: [(hour: Double, label: String)]) -> LiveAttraction {
        LiveAttraction(id: name, name: name, kind: .show, parkID: park, status: .operating,
                       showtimes: times.map { TimeSpan(start: instant(friday + $0.hour * 3600), label: $0.label) })
    }

    /// A holiday party night, as the feed reports it.
    private var partyNight: [LiveAttraction] {
        [
            show("Disney Festival of Fantasy Parade", [(14, "Performance Time")]),
            show("Disney Adventure Friends Cavalcade", [(11.1, "Performance Time")]),
            show("Casey's Corner Pianist", [(10.8, "Performance Time"), (12, "Performance Time"), (13.25, "Performance Time")]),
            show("Flag Retreat", [(17, "Performance Time")]),
            show("Frozen Holiday Surprise", [(18.25, "Special Ticketed Event"), (20.25, "Special Ticketed Event")]),
            show("Minnie's Wonderful Christmastime Fireworks at the party", [(22, "Special Ticketed Event")]),
            show("Meet Mickey at Town Square Theater", [(8, "Operating")]),
            show("Happily Ever After", []),
        ]
    }

    @Test func cavalcadesFireworksAndPartyShowsAreHeadliners() {
        let found = ShowSchedule.headliners(in: partyNight, parkID: magicKingdom, on: thanksgiving.adding(days: 1), timeZone: newYork)
        #expect(found.map(\.name) == [
            "Disney Adventure Friends Cavalcade", "Disney Festival of Fantasy Parade",
            "Frozen Holiday Surprise", "Frozen Holiday Surprise", "Minnie's Wonderful Christmastime Fireworks at the party",
        ])
        #expect(found.map(\.isTicketedEvent) == [false, false, true, true, true])
    }

    @Test func partyShowsAreKeptApart() {
        let lineup = ShowSchedule.lineup(in: partyNight, parkID: magicKingdom, on: thanksgiving.adding(days: 1), timeZone: newYork)
        #expect(lineup.hasPostedTimes)
        #expect(lineup.regular.map(\.name) == ["Disney Adventure Friends Cavalcade", "Disney Festival of Fantasy Parade"])
        #expect(lineup.ticketed == [
            ShowTimes(name: "Frozen Holiday Surprise", times: [instant(friday + 18.25 * 3600), instant(friday + 20.25 * 3600)], isTicketedEvent: true),
            ShowTimes(name: "Minnie's Wonderful Christmastime Fireworks at the party", times: [instant(friday + 22 * 3600)], isTicketedEvent: true),
        ])
    }

    @Test func nighttimeShowsAtClosingAreForEveryone() throws {
        // EPCOT closes at 9 PM, and its fireworks start at 9:15.
        let late = [show("Luminous", park: "epcot", [(21.25, "Performance Time")])]
        let lineup = ShowSchedule.lineup(in: late, parkID: "epcot", on: thanksgiving.adding(days: 1), timeZone: newYork)
        #expect(lineup.regular.map(\.name) == ["Luminous"])
        #expect(lineup.ticketed.isEmpty)
        // Without a label, a show within the hours of the park's party belongs to the party.
        let schedules = try ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_wdw"))
        let kingdom = try #require(schedules.first { $0.id == magicKingdom })
        let events = kingdom.ticketedEvents(on: thanksgiving.adding(days: 1))
        #expect(events.map(\.opens) == [instant(friday + 19 * 3600)])
        #expect(kingdom.ticketedEvents(on: thanksgiving).isEmpty)
        let unlabelled = [show("Party Parade", [(20.5, "Performance Time")]), show("Afternoon Parade", [(15, "Performance Time")])]
        let party = ShowSchedule.lineup(in: unlabelled, parkID: magicKingdom, on: thanksgiving.adding(days: 1), timeZone: newYork, ticketedEvents: events)
        #expect(party.regular.map(\.name) == ["Afternoon Parade"])
        #expect(party.ticketed.map(\.name) == ["Party Parade"])
    }

    @Test func aRegularNightFromTheFixture() throws {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(0))
        let lineup = ShowSchedule.lineup(in: live.attractions, parkID: magicKingdom, on: thanksgiving, timeZone: newYork)
        #expect(lineup.regular.map(\.name) == ["Frozen Holiday Surprise", "Happily Ever After"])
        #expect(lineup.ticketed.isEmpty)
        #expect(lineup.hasPostedTimes)
    }

    @Test func universalPostsWhatIsStillToCome() throws {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(0))
        let epic = "12dbb85b-265f-44e6-bccf-f1faa17211fc"
        let today = ShowSchedule.lineup(in: live.attractions, parkID: epic, on: thanksgiving, timeZone: newYork)
        #expect(today.regular.map(\.name) == ["Universal Celestial Goodnight"])
        #expect(today.hasPostedTimes)
        // Until the morning, the new day has no times at all.
        let tomorrow = ShowSchedule.lineup(in: live.attractions, parkID: epic, on: thanksgiving.adding(days: 1), timeZone: newYork)
        #expect(!tomorrow.hasPostedTimes)
        #expect(tomorrow.isEmpty)
        // A park without any shows has nothing to wait for.
        #expect(ShowSchedule.lineup(in: [], parkID: epic, on: thanksgiving, timeZone: newYork).hasPostedTimes)
    }

    @Test func ticketedAndRegularShowingsOfOneShowStayApart() {
        let grouped = ShowSchedule.grouped([
            Performance(name: "Castle Show", time: instant(friday + 17 * 3600)),
            Performance(name: "Castle Show", time: instant(friday + 20 * 3600), isTicketedEvent: true),
        ])
        #expect(grouped.map(\.isTicketedEvent) == [false, true])
    }

    @Test func siriReadsTheLineup() {
        let lineup = ShowSchedule.lineup(in: partyNight, parkID: magicKingdom, on: thanksgiving.adding(days: 1), timeZone: newYork)
        let morning = SpokenAnswers.parkShows(parkName: "Magic Kingdom Park", lineup: lineup, now: instant(friday + 9 * 3600), timeZone: newYork)
        #expect(morning == "Today at Magic Kingdom, Disney Adventure Friends Cavalcade is at 11:06 AM, and Disney Festival of Fantasy Parade is at 2 PM. "
            + "For a separately ticketed event, Frozen Holiday Surprise is at 6:15 PM and 8:15 PM, and Minnie's Wonderful Christmastime Fireworks at the party is at 10 PM.")
        let evening = SpokenAnswers.parkShows(parkName: "Magic Kingdom Park", lineup: lineup, now: instant(friday + 21 * 3600), timeZone: newYork)
        #expect(evening == "Tonight at Magic Kingdom, for a separately ticketed event, Minnie's Wonderful Christmastime Fireworks at the party is at 10 PM.")
        let late = SpokenAnswers.parkShows(parkName: "Magic Kingdom Park", lineup: lineup, now: instant(friday + 23 * 3600), timeZone: newYork)
        #expect(late == "Magic Kingdom's parades and fireworks are over for today.")
        #expect(SpokenAnswers.parkShows(parkName: "Universal Epic Universe", lineup: ShowLineup(hasPostedTimes: false), now: instant(friday), timeZone: newYork)
            == "Epic Universe hasn't posted today's show times yet.")
        #expect(SpokenAnswers.parkShows(parkName: "EPCOT", lineup: ShowLineup(), now: instant(friday), timeZone: newYork)
            == "There are no parades or fireworks listed at EPCOT today.")
    }
}
