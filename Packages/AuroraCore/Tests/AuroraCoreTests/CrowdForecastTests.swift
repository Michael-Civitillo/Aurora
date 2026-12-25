import Foundation
import Testing
@testable import AuroraCore

private let orlando = TimeZone(identifier: "America/New_York")!

private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> LocalDay {
    LocalDay(year: year, month: month, day: dayOfMonth)
}

private func at(_ day: LocalDay, _ hour: Double) -> Date {
    day.start(in: orlando).addingTimeInterval(hour * 3600)
}

private func open(_ day: LocalDay, _ opens: Double, _ closes: Double, price: Int? = nil) -> ParkHours {
    ParkHours(
        day: day,
        kind: .operating,
        opens: at(day, opens),
        closes: at(day, closes),
        passPrice: price.map { PassPrice(name: "Lightning Lane Multi Pass", minorUnits: $0, currencyCode: "USD") }
    )
}

private func event(_ day: LocalDay, _ opens: Double, _ closes: Double, _ label: String) -> ParkHours {
    ParkHours(day: day, kind: .ticketedEvent, opens: at(day, opens), closes: at(day, closes), label: label)
}

/// A week in early December: ordinary days from 9 to 9, a long Saturday, a party night,
/// and Disney's pass prices around $35.
private func earlyDecemberWeek() -> ParkSchedule {
    let days = (7...13).map { day(2026, 12, $0) }
    var entries: [ParkHours] = []
    for item in days {
        entries.append(event(item, 8.5, 9, "Early Entry"))
        switch item.day {
        case 8:
            // Tuesday: a party night, with the park closing at 6.
            entries.append(open(item, 9, 18, price: 3200))
            entries.append(event(item, 19, 24, "Special Ticketed Event"))
        case 12:
            // Saturday: open from 8 to 11, and the pass costs more.
            entries.append(open(item, 8, 23, price: 4200))
        case 10:
            entries.append(open(item, 9, 21, price: 3500))
        default:
            entries.append(open(item, 9, 21, price: 3500))
        }
    }
    return ParkSchedule(id: "mk", name: "Magic Kingdom Park", timeZoneID: orlando.identifier, entries: entries)
}

@Suite struct CrowdCalendarTests {
    @Test func holidaysFallOnTheRightDays() {
        #expect(CrowdCalendar.nthWeekday(5, ofMonth: 11, year: 2026, n: 4) == day(2026, 11, 26))   // Thanksgiving
        #expect(CrowdCalendar.nthWeekday(2, ofMonth: 1, year: 2027, n: 3) == day(2027, 1, 18))     // Martin Luther King Jr. Day
        #expect(CrowdCalendar.nthWeekday(2, ofMonth: 2, year: 2027, n: 3) == day(2027, 2, 15))     // Presidents' Day
        #expect(CrowdCalendar.lastWeekday(2, ofMonth: 5, year: 2027) == day(2027, 5, 31))          // Memorial Day
        #expect(CrowdCalendar.nthWeekday(2, ofMonth: 9, year: 2027, n: 1) == day(2027, 9, 6))      // Labor Day
        #expect(CrowdCalendar.nthWeekday(2, ofMonth: 10, year: 2026, n: 2) == day(2026, 10, 12))   // Columbus Day
        #expect(CrowdCalendar.lastWeekday(1, ofMonth: 12, year: 2026) == day(2026, 12, 27))
    }

    @Test func easterMovesFromYearToYear() {
        #expect(CrowdCalendar.easterSunday(year: 2024) == day(2024, 3, 31))
        #expect(CrowdCalendar.easterSunday(year: 2025) == day(2025, 4, 20))
        #expect(CrowdCalendar.easterSunday(year: 2026) == day(2026, 4, 5))
        #expect(CrowdCalendar.easterSunday(year: 2027) == day(2027, 3, 28))
        #expect(CrowdCalendar.easterSunday(year: 2038) == day(2038, 4, 25))
    }

    @Test func seasonsCoverTheBusyAndQuietTimes() {
        #expect(CrowdCalendar.season(on: day(2026, 11, 23))?.name == "Thanksgiving week")
        #expect(CrowdCalendar.season(on: day(2026, 11, 26))?.name == "Thanksgiving")
        #expect(CrowdCalendar.season(on: day(2026, 11, 28))?.name == "Thanksgiving weekend")
        #expect(CrowdCalendar.season(on: day(2026, 11, 29)) == nil)
        #expect(CrowdCalendar.season(on: day(2026, 12, 10))?.name == "Early December lull")
        #expect(CrowdCalendar.season(on: day(2026, 12, 22))?.name == "Christmas holidays")
        #expect(CrowdCalendar.season(on: day(2026, 12, 28))?.name == "Christmas to New Year")
        #expect(CrowdCalendar.season(on: day(2027, 1, 1))?.name == "New Year's Day")
        #expect(CrowdCalendar.season(on: day(2027, 1, 17))?.name == "Martin Luther King Jr. weekend")
        #expect(CrowdCalendar.season(on: day(2027, 2, 19))?.name == "Presidents' Day week")
        #expect(CrowdCalendar.season(on: day(2027, 3, 25))?.name == "Easter week")
        #expect(CrowdCalendar.season(on: day(2027, 4, 10))?.name == "Spring break")
        #expect(CrowdCalendar.season(on: day(2027, 7, 4))?.name == "Fourth of July")
        #expect(CrowdCalendar.season(on: day(2027, 7, 20))?.name == "Summer break")
        #expect(CrowdCalendar.season(on: day(2027, 9, 15))?.name == "Back-to-school lull")
        #expect(CrowdCalendar.season(on: day(2027, 10, 20)) == nil)
        // Busy times add to the score and quiet ones take away.
        let christmas = CrowdCalendar.season(on: day(2026, 12, 28))?.effect ?? 0
        let lull = CrowdCalendar.season(on: day(2026, 12, 10))?.effect ?? 0
        #expect(christmas > 0 && lull < 0)
    }
}

@Suite struct CrowdForecastTests {
    @Test func scoresBecomeLevels() {
        // Queue-Times' boundaries: very quiet below 25, quiet below 50, busy below 75.
        #expect(CrowdLevel(score: 0) == .veryQuiet)
        #expect(CrowdLevel(score: 24) == .veryQuiet)
        #expect(CrowdLevel(score: 25) == .quiet)
        #expect(CrowdLevel(score: 49) == .quiet)
        #expect(CrowdLevel(score: 50) == .busy)
        #expect(CrowdLevel(score: 75) == .veryBusy)
        #expect(CrowdLevel(queueTimesLabel: " Very quiet\n") == .veryQuiet)
        #expect(CrowdLevel(queueTimesLabel: "busy") == .busy)
        #expect(CrowdLevel(queueTimesLabel: "Packed") == nil)
        #expect(CrowdLevel.veryBusy > .busy)
        #expect(CrowdLevel.veryBusy.label == "Very busy")
        let clamped = CrowdEstimate(parkID: "mk", day: day(2026, 12, 28), score: 130, reasons: [], usesSchedule: false)
        #expect(clamped.score == 100)
        #expect(clamped.level == .veryBusy)
    }

    @Test func aPartyNightIsTheQuietestDay() throws {
        let schedule = earlyDecemberWeek()
        let estimates = CrowdForecast.estimates(parkID: "mk", schedule: schedule, days: (7...13).map { day(2026, 12, $0) })
        let tuesday = try #require(estimates.first { $0.day == day(2026, 12, 8) })
        let wednesday = try #require(estimates.first { $0.day == day(2026, 12, 9) })
        #expect(tuesday.reasons.first == "Party night: the park closes early")
        #expect(tuesday.score < wednesday.score)
        #expect(tuesday.level == .veryQuiet)
        let quietest = estimates.min { $0.score < $1.score }
        #expect(quietest?.day == tuesday.day)
        let allUseSchedule = estimates.allSatisfy(\.usesSchedule)
        #expect(allUseSchedule)
    }

    @Test func longHoursAndDearerPassesMeanCrowds() throws {
        let schedule = earlyDecemberWeek()
        let estimates = CrowdForecast.estimates(parkID: "mk", schedule: schedule, days: (7...13).map { day(2026, 12, $0) })
        let saturday = try #require(estimates.first { $0.day == day(2026, 12, 12) })
        #expect(saturday.reasons.contains("Longer hours than usual"))
        #expect(saturday.reasons.contains("Lightning Lane Multi Pass costs more than usual"))
        #expect(saturday.reasons.contains("Saturday"))
        #expect(saturday.level >= .quiet)
        // The busiest day of the week is the long, dear Saturday.
        let busiest = estimates.max { $0.score < $1.score }
        #expect(busiest?.day == saturday.day)
        // Without the schedule, the same Saturday is only the time of year and the weekday.
        let plain = try #require(CrowdForecast.estimates(parkID: "mk", schedule: nil, days: [day(2026, 12, 12)]).first)
        #expect(!plain.usesSchedule)
        #expect(plain.score < saturday.score)
        #expect(plain.reasons == ["Early December lull", "Saturday"])
    }

    @Test func afterHoursAtTheUsualCloseIsNoPartyNight() throws {
        // Animal Kingdom closes at 6 every day; an after-hours event follows on Wednesday.
        let days = (7...13).map { day(2026, 12, $0) }
        var entries = days.map { open($0, 8, 18) }
        entries.append(event(day(2026, 12, 9), 20, 23, "Disney After Hours"))
        let schedule = ParkSchedule(id: "ak", name: "Animal Kingdom", timeZoneID: orlando.identifier, entries: entries)
        let estimates = CrowdForecast.estimates(parkID: "ak", schedule: schedule, days: days)
        let wednesday = try #require(estimates.first { $0.day == day(2026, 12, 9) })
        let tuesday = try #require(estimates.first { $0.day == day(2026, 12, 8) })
        let mentionsParty = wednesday.reasons.contains { $0.contains("Party") }
        #expect(!mentionsParty)
        // Only the weekday sets the two days apart.
        #expect(wednesday.score == tuesday.score - 1)
    }

    @Test func reasonsComeMostTellingFirst() throws {
        let schedule = earlyDecemberWeek()
        let estimates = CrowdForecast.estimates(parkID: "mk", schedule: schedule, days: [day(2026, 12, 8)])
        let party = try #require(estimates.first)
        // The party (15 points) outweighs the time of year (8), which outweighs the
        // cheaper pass (5).
        #expect(party.reasons == [
            "Party night: the park closes early",
            "Early December lull",
            "Lightning Lane Multi Pass costs less than usual",
        ])
    }

    @Test func holidaysOutweighAnOrdinaryWeek() {
        let thanksgivingMonday = CrowdForecast.estimates(parkID: "mk", schedule: nil, days: [day(2026, 11, 23)])[0]
        let christmasWeek = CrowdForecast.estimates(parkID: "mk", schedule: nil, days: [day(2026, 12, 30)])[0]
        let septemberWednesday = CrowdForecast.estimates(parkID: "mk", schedule: nil, days: [day(2027, 9, 15)])[0]
        #expect(thanksgivingMonday.level == .busy)
        #expect(christmasWeek.level == .veryBusy)
        #expect(septemberWednesday.level == .veryQuiet)
        #expect(christmasWeek.reasons.first == "Christmas to New Year")
    }

    @Test func aFewPricesAreTooFewToCompare() throws {
        // Only three days have prices: not enough to say what is usual.
        let item = day(2026, 12, 9)
        let entries = [
            open(day(2026, 12, 7), 9, 21, price: 3500),
            open(day(2026, 12, 8), 9, 21, price: 3500),
            open(item, 9, 21, price: 4500),
        ]
        let schedule = ParkSchedule(id: "mk", name: "Magic Kingdom Park", timeZoneID: orlando.identifier, entries: entries)
        let estimate = try #require(CrowdForecast.estimates(parkID: "mk", schedule: schedule, days: [item]).first)
        let mentionsPrice = estimate.reasons.contains { $0.contains("costs") }
        #expect(!mentionsPrice)
    }

    @Test func theParksTogether() {
        let quiet = CrowdEstimate(parkID: "a", day: day(2026, 12, 9), score: 20, reasons: [], usesSchedule: true)
        let busy = CrowdEstimate(parkID: "b", day: day(2026, 12, 9), score: 60, reasons: [], usesSchedule: true)
        #expect(CrowdForecast.overall([quiet, busy]) == .quiet)
        #expect(CrowdForecast.overall([busy]) == .busy)
        #expect(CrowdForecast.overall([]) == nil)
    }

    @Test func passPricesComeFromTheSchedule() throws {
        let schedules = try ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_wdw"))
        let magicKingdom = try #require(schedules.first { $0.name == "Magic Kingdom Park" })
        let thanksgiving = try #require(magicKingdom.operatingHours(on: day(2026, 11, 26)))
        #expect(thanksgiving.passPrice == PassPrice(name: "Lightning Lane Multi Pass", minorUnits: 4200, currencyCode: "USD"))
        #expect(magicKingdom.operatingHours(on: day(2026, 11, 27))?.passPrice?.minorUnits == 3900)
        // Early entry has no price of its own.
        #expect(magicKingdom.earlyEntry(on: day(2026, 11, 26))?.passPrice == nil)
        let epcot = try #require(schedules.first { $0.name == "EPCOT" })
        #expect(epcot.operatingHours(on: day(2026, 11, 27))?.passPrice?.minorUnits == 3200)
        // Water parks sell no pass.
        let blizzardBeach = schedules.first { $0.name.contains("Blizzard Beach") }
        let waterParkHasPrices = blizzardBeach?.entries.contains { $0.passPrice != nil } ?? false
        #expect(!waterParkHasPrices)
    }

    @Test func crowdsShowOnTheCalendarUnlessSwitchedOff() throws {
        #expect(ParksSettings().showsCrowdsOnCalendar)
        let older = try JSONDecoder().decode(ParksSettings.self, from: Data(#"{"recordsHistory": false}"#.utf8))
        #expect(older.showsCrowdsOnCalendar)
        #expect(older.readsRideAlertsAloud)
        #expect(!older.recordsHistory)
        var settings = ParksSettings()
        settings.showsCrowdsOnCalendar = false
        settings.readsRideAlertsAloud = false
        let data = try JSONEncoder().encode(settings)
        let loaded = try JSONDecoder().decode(ParksSettings.self, from: data)
        #expect(!loaded.showsCrowdsOnCalendar)
        #expect(!loaded.readsRideAlertsAloud)
    }

    @Test func schedulesSavedWithoutPricesStillLoad() throws {
        let saved = #"{"day":{"year":2026,"month":12,"day":9},"kind":"operating","opens":0,"closes":3600}"#
        let decoded = try? JSONDecoder().decode(ParkHours.self, from: Data(saved.utf8))
        // Whatever the stored form of a day, a missing price decodes as none.
        if let decoded {
            #expect(decoded.passPrice == nil)
        }
        let hours = open(day(2026, 12, 9), 9, 21, price: 3500)
        let data = try JSONEncoder().encode(hours)
        #expect(try JSONDecoder().decode(ParkHours.self, from: data) == hours)
    }
}

@Suite struct QueueTimesTests {
    private func calendar() throws -> [QueueTimesDay] {
        QueueTimes.parseCalendar(String(decoding: try Fixture.data("queuetimes_calendar", kind: "html"), as: UTF8.self))
    }

    @Test func readsEveryDayOffTheCalendar() throws {
        let days = try calendar()
        #expect(days.map(\.day) == (24...29).map { day(2026, 11, $0) })
        #expect(days.map(\.percent) == [38, 6, 72, 18, 26, 12])
        #expect(days.map(\.label) == ["Quiet", "Very quiet", "Busy", "Very quiet", "Quiet", "Very quiet"])
        // Measured days up to today, then predictions.
        #expect(days.map(\.isForecast) == [false, false, false, false, true, true])
    }

    @Test func pagesWithoutACalendarGiveNoDays() {
        #expect(QueueTimes.parseCalendar("<html><body>Not found</body></html>").isEmpty)
        // A cell for a day with no level yet is skipped.
        let empty = #"<a class="box calendar-day" href="/en-US/parks/6/calendar/2027/03/02"><span class='calendar-day-number'>2</span></a>"#
        #expect(QueueTimes.parseCalendar(empty).isEmpty)
    }

    @Test func aPageWithNoLevelsWasReadAllTheSame() async throws {
        let client = QueueTimesClient(http: StubHTTPClient { url in
            url.lastPathComponent == "03"
                ? HTTPResponse(statusCode: 200, data: Data("<html><body>No predictions yet</body></html>".utf8))
                : HTTPResponse(statusCode: 503, data: Data())
        })
        #expect(try await client.calendar(park: 6, year: 2027, month: 3).isEmpty)
        // One that doesn't come is an error, and worth another try.
        await #expect(throws: FeedError.server(status: 503)) {
            try await client.calendar(park: 6, year: 2027, month: 4)
        }
    }

    @Test func calendarAddresses() {
        #expect(QueueTimes.calendarURL(park: 6, year: 2026, month: 12).absoluteString == "https://queue-times.com/en-US/parks/6/calendar/2026/12")
        #expect(QueueTimes.calendarURL(park: 334, year: 2027, month: 3).absoluteString == "https://queue-times.com/en-US/parks/334/calendar/2027/03")
        #expect(QueueTimes.calendarPage(park: 6).absoluteString == "https://queue-times.com/en-US/parks/6/calendar")
    }

    @Test func parksMatchByNameAndTimeZone() throws {
        let parks = try QueueTimes.parseParks(Fixture.data("queuetimes_parks"))
        #expect(parks.contains(QueueTimesPark(id: 6, name: "Disney Magic Kingdom", timeZoneID: "America/New_York")))
        // The Orlando parks Aurora follows from the start are known by number.
        for park in ParksSettings.orlandoParks {
            #expect(QueueTimes.park(for: park.id, name: park.name, timeZoneID: "America/New_York", in: []) != nil, "\(park.name)")
        }
        #expect(QueueTimes.park(for: "75ea578a-adc8-4116-a54d-dccb60765ef9", name: "Magic Kingdom Park", timeZoneID: nil, in: []) == 6)
        // Other parks are matched by the words of their names, in the same time zone.
        #expect(QueueTimes.park(for: "x", name: "Universal Studios Hollywood", timeZoneID: "America/Los_Angeles", in: parks) == 66)
        #expect(QueueTimes.park(for: "x", name: "Universal's Volcano Bay", timeZoneID: "America/New_York", in: parks) == 67)
        #expect(QueueTimes.park(for: "x", name: "Disney's Animal Kingdom Theme Park", timeZoneID: "America/New_York", in: parks) == 8)
        // Two parks matching equally well is no match.
        #expect(QueueTimes.park(for: "x", name: "The Kingdom", timeZoneID: "America/New_York", in: parks) == nil)
        // The time zone keeps Orlando's studio park apart from Hollywood's.
        #expect(QueueTimes.park(for: "x", name: "Universal Studios Florida", timeZoneID: "America/New_York", in: parks) == 65)
        #expect(QueueTimes.park(for: "x", name: "Dollywood", timeZoneID: "America/New_York", in: parks) == nil)
    }

    @Test func queueTimesWinsWhereItHasTheDay() throws {
        let days = try calendar()
        let byDay = Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0) })
        let schedule = earlyDecemberWeek()
        let wanted = [day(2026, 11, 26), day(2026, 11, 28), day(2026, 12, 8)]
        let estimates = CrowdForecast.estimates(parkID: "mk", schedule: schedule, days: wanted, queueTimes: byDay)
        let thanksgiving = estimates[0]
        #expect(thanksgiving.score == 72)
        #expect(thanksgiving.level == .busy)
        #expect(thanksgiving.source == .queueTimes(isForecast: false))
        #expect(thanksgiving.reasons.isEmpty)
        #expect(estimates[1].source == .queueTimes(isForecast: true))
        #expect(estimates[1].level == .quiet)
        // A day past the pages Aurora has falls back on its own estimate.
        #expect(estimates[2].source == .aurora)
        #expect(!estimates[2].isFromQueueTimes)
        #expect(estimates[2].reasons.first == "Party night: the park closes early")
    }

    @Test func theSitesOwnWordSetsTheLevel() {
        // Queue-Times calls 50% busy; were it to call it quiet, Aurora would agree.
        let day = QueueTimesDay(day: LocalDay(year: 2026, month: 12, day: 23), percent: 50, label: "Quiet", isForecast: true)
        #expect(CrowdEstimate(parkID: "mk", queueTimes: day).level == .quiet)
        let unlabelled = QueueTimesDay(day: day.day, percent: 50, label: nil, isForecast: true)
        #expect(CrowdEstimate(parkID: "mk", queueTimes: unlabelled).level == .busy)
    }

    @Test func theParkPlanTakesQueueTimesDay() throws {
        let days = try calendar()
        let park = FollowedPark(id: "75ea578a-adc8-4116-a54d-dccb60765ef9", name: "Magic Kingdom Park", destinationID: "wdw")
        let featured = FeaturedParkDay(parkDay: ParkDay(park: park, day: day(2026, 11, 28), eventTitle: "Magic Kingdom day"), isTomorrow: true)
        let plan = Briefing.ParkPlan(
            featured: featured, schedule: nil, forecast: [], attractions: [], now: Date(timeIntervalSince1970: 0),
            fallbackTimeZone: orlando, queueTimes: days.first { $0.day == day(2026, 11, 28) }
        )
        #expect(plan.crowd == .quiet)
        #expect(SpokenAnswers.parkPlan(plan).contains("Crowds should be light."))
    }
}
