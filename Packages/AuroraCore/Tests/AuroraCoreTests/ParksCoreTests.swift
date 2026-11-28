import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)
private let epicUniverse = "12dbb85b-265f-44e6-bccf-f1faa17211fc"
private let islandsOfAdventure = "267615cc-8943-4c2a-ae2c-5da728ca591f"
private let universalStudios = "eb3f4560-2383-4a36-9152-6b3e5ed6bc57"

/// The time on the clock in Orlando, also on the days the clocks change.
private func wallClock(_ day: LocalDay, _ hour: Int, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = newYork
    return calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))!
}

/// Universal's feed on Thanksgiving as it would read at `now`: only the times still to come.
private func universalFeed(at now: Date) throws -> [LiveAttraction] {
    let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(0))
    return live.attractions.map { attraction in
        var left = attraction
        left.showtimes = attraction.showtimes.filter { $0.start >= now }
        return left
    }
}

@Suite struct ShowLineupEveningTests {
    @Test func afterTheLastShowTheTimesHaveBeenPosted() throws {
        let opens = wallClock(thanksgiving, 9)
        let evening = wallClock(thanksgiving, 18, 45)
        let feed = try universalFeed(at: evening)
        // Islands of Adventure's last show was at 6:40, so no times are left.
        #expect(!ShowSchedule.lineup(in: feed, parkID: islandsOfAdventure, on: thanksgiving, timeZone: newYork).hasPostedTimes)
        let lineup = ShowSchedule.lineup(in: feed, parkID: islandsOfAdventure, on: thanksgiving, timeZone: newYork, opens: opens, now: evening)
        #expect(lineup.hasPostedTimes)
        #expect(lineup.isEmpty)
        #expect(SpokenAnswers.parkShows(parkName: "Universal Islands of Adventure", lineup: lineup, now: evening, timeZone: newYork)
            == "There are no parades or fireworks listed at Islands of Adventure today.")
    }

    @Test func beforeOpeningTheTimesMayStillCome() {
        let shows = [LiveAttraction(id: "raptor", name: "Raptor Encounter", kind: .show, parkID: islandsOfAdventure, status: .operating)]
        let early = ShowSchedule.lineup(
            in: shows, parkID: islandsOfAdventure, on: thanksgiving, timeZone: newYork,
            opens: wallClock(thanksgiving, 9), now: wallClock(thanksgiving, 7)
        )
        #expect(!early.hasPostedTimes)
        // Tomorrow's lineup, asked for this evening, has nothing posted yet either.
        let tomorrow = thanksgiving.adding(days: 1)
        let ahead = ShowSchedule.lineup(
            in: shows, parkID: islandsOfAdventure, on: tomorrow, timeZone: newYork,
            opens: wallClock(tomorrow, 9), now: wallClock(thanksgiving, 20)
        )
        #expect(!ahead.hasPostedTimes)
    }
}

@Suite struct ShowtimeLogTests {
    @Test func showsThatPlayAllDayStayOutOfTheEvening() throws {
        let afternoon = wallClock(thanksgiving, 15, 17)
        let evening = wallClock(thanksgiving, 18, 15)
        var log = ShowtimeLog()
        log.record(try universalFeed(at: afternoon), at: afternoon)
        let feed = try universalFeed(at: evening)
        // From the feed alone, a show every 20 minutes looks like an evening show by now.
        let unaided = ShowSchedule.lineup(in: feed, parkID: islandsOfAdventure, on: thanksgiving, timeZone: newYork)
        #expect(unaided.regular.map(\.name) == ["Raptor Encounter"])
        log.record(feed, at: evening)
        let restored = log.restoring(feed, at: evening)
        for park in [islandsOfAdventure, universalStudios] {
            #expect(ShowSchedule.lineup(in: restored, parkID: park, on: thanksgiving, timeZone: newYork).isEmpty)
        }
        let tonight = ShowSchedule.lineup(in: restored, parkID: epicUniverse, on: thanksgiving, timeZone: newYork)
        #expect(tonight.regular.map(\.name) == ["Universal Celestial Goodnight"])
        let headliners = ShowSchedule.headliners(in: restored, parkID: epicUniverse, on: thanksgiving, timeZone: newYork)
        #expect(headliners.map(\.name) == ["Universal Celestial Goodnight"])
    }

    @Test func afterTheLastShowItsTimeIsStillKnown() throws {
        let afternoon = wallClock(thanksgiving, 15, 17)
        let late = wallClock(thanksgiving, 21, 45)
        var log = ShowtimeLog()
        log.record(try universalFeed(at: afternoon), at: afternoon)
        let feed = try universalFeed(at: late)
        log.record(feed, at: late)
        let lineup = ShowSchedule.lineup(in: log.restoring(feed, at: late), parkID: epicUniverse, on: thanksgiving, timeZone: newYork)
        #expect(lineup.hasPostedTimes)
        #expect(lineup.regular.map(\.name) == ["Universal Celestial Goodnight"])
        #expect(SpokenAnswers.parkShows(parkName: "Universal Epic Universe", lineup: lineup, now: late, timeZone: newYork)
            == "Epic Universe's parades and fireworks are over for today.")
    }

    @Test func timesStillToComeAreTheFeeds() {
        func show(_ hours: [Double]) -> LiveAttraction {
            LiveAttraction(id: "night", name: "Night Show", kind: .show, parkID: "park", status: .operating,
                           showtimes: hours.map { TimeSpan(start: instant(nov26Orlando + $0 * 3600), label: "Performance Time") })
        }
        var log = ShowtimeLog()
        log.record([show([12, 20, 21])], at: instant(nov26Orlando + 11 * 3600))
        // By 6 PM, the noon show has played and the 8 PM one has been cancelled.
        let restored = log.restoring([show([21])], at: instant(nov26Orlando + 18 * 3600))
        #expect(restored.map { $0.showtimes.map(\.start) } == [[12, 21].map { instant(nov26Orlando + $0 * 3600) }])
        // Times more than a day old are forgotten.
        log.record([], at: instant(nov26Orlando + 46 * 3600))
        #expect(log.times.isEmpty)
    }
}

@Suite struct PartySeasonCrowdTests {
    @Test func partyNightsStillCloseEarlyWhenMostNightsArePartyNights() {
        // Four nights a week close at 6 for a party from 7 to midnight; the rest are open
        // from 9 to 11.
        let days = (0..<30).map { LocalDay(year: 2027, month: 10, day: 1).adding(days: $0) }
        let isParty = { (day: LocalDay) in LocalDay(year: 2027, month: 10, day: 1).days(until: day) % 7 < 4 }
        let hour = { (day: LocalDay, hour: Double) in day.start(in: newYork).addingTimeInterval(hour * 3600) }
        var entries: [ParkHours] = []
        for day in days {
            if isParty(day) {
                entries.append(ParkHours(day: day, kind: .operating, opens: hour(day, 9), closes: hour(day, 18)))
                entries.append(ParkHours(day: day, kind: .ticketedEvent, opens: hour(day, 19), closes: hour(day, 24), label: "Special Ticketed Event"))
            } else {
                entries.append(ParkHours(day: day, kind: .operating, opens: hour(day, 9), closes: hour(day, 23)))
            }
        }
        #expect(days.filter(isParty).count > 15)
        let schedule = ParkSchedule(id: "mk", name: "Magic Kingdom Park", timeZoneID: newYork.identifier, entries: entries)
        let estimates = CrowdForecast.estimates(parkID: "mk", schedule: schedule, days: days)
        for estimate in estimates {
            #expect(estimate.reasons.contains("Party night: the park closes early") == isParty(estimate.day))
            #expect(!estimate.reasons.contains("Longer hours than usual"))
            #expect(!estimate.reasons.contains("Shorter hours than usual"))
        }
    }
}

@Suite struct OvernightParkVisitTests {
    private let friday = LocalDay(year: 2026, month: 10, day: 9)
    private var saturday: LocalDay { friday.adding(days: 1) }

    private func timed(_ title: String, from start: Date, to end: Date) -> AgendaEvent {
        AgendaEvent(id: title, title: title, start: start, end: end, calendarID: "family")
    }

    private func parkName(on day: LocalDay, _ events: [AgendaEvent]) -> String? {
        ParkDayFinder.parkDay(on: day, events: events, parks: ParksSettings.orlandoParks, timeZone: newYork)?.park.name
    }

    @Test func aNightThatEndsAfterMidnightIsOneParkDay() throws {
        let night = timed("Universal Studios HHN", from: wallClock(friday, 18, 30), to: wallClock(saturday, 2))
        #expect(parkName(on: friday, [night]) == "Universal Studios Florida")
        #expect(parkName(on: saturday, [night]) == nil)
        // At 7 PM the regular day has ended at 5, but the family is still at the park.
        let closing = wallClock(friday, 17)
        let evening = try #require(ParkDayFinder.featured(
            at: wallClock(friday, 19), events: [night], parks: ParksSettings.orlandoParks, timeZone: newYork, closing: { _ in closing }
        ))
        #expect(evening.parkDay.day == friday)
        #expect(!evening.isTomorrow)
        #expect(ParkDayFinder.featured(at: wallClock(saturday, 12), events: [night], parks: ParksSettings.orlandoParks, timeZone: newYork) == nil)
    }

    @Test func aTimedTripCountsOnEveryDayItFills() {
        let trip = timed("Epic Universe trip", from: wallClock(friday, 8), to: wallClock(saturday, 22))
        #expect(parkName(on: friday, [trip]) == "Universal Epic Universe")
        #expect(parkName(on: saturday, [trip]) == "Universal Epic Universe")
        // A short visit still doesn't count.
        let dinner = timed("Magic Kingdom dinner", from: wallClock(friday, 22), to: wallClock(saturday, 0, 30))
        #expect(parkName(on: friday, [dinner]) == nil)
    }

    @Test func aLatePartyCountsDownToOneDay() {
        let party = timed("🎃 Halloween party", from: wallClock(friday, 20), to: wallClock(saturday, 1))
        let trip = timed("Beach trip", from: wallClock(friday, 8), to: wallClock(saturday, 22))
        let countdowns = Countdowns.make(from: [party, trip], timeZone: newYork)
        #expect(countdowns[0].lastDay == friday)
        #expect(Countdowns.phrase(for: Countdowns.status(of: countdowns[0], on: friday), unit: .days) == CountdownPhrase(value: "Today!", label: ""))
        #expect(Countdowns.status(of: countdowns[0], on: saturday) == .over)
        #expect(countdowns[1].lastDay == saturday)
    }
}

@Suite struct WaitHistoryClockChangeTests {
    private let ride = LiveAttraction(id: "ride", name: "Ride", kind: .ride, parkID: "park", status: .operating, standbyWait: 30)

    private func history(recordedAt times: [Date]) -> WaitHistory {
        var history = WaitHistory()
        for time in times {
            history.record([ride], at: time, timeZone: newYork)
        }
        return history
    }

    @Test func learnedHoursKeepTheirClockTimeWhenTheClocksChange() {
        let springForward = LocalDay(year: 2027, month: 3, day: 14)
        let fallBack = LocalDay(year: 2027, month: 11, day: 7)
        let ordinary = LocalDay(year: 2027, month: 3, day: 21)
        // All three are Sundays, so they share the weekend hours.
        let history = history(recordedAt: [wallClock(springForward, 14, 10), wallClock(springForward, 14, 25), wallClock(springForward, 14, 40)])
        for day in [springForward, fallBack, ordinary] {
            let points = history.typicalWaits(rideID: "ride", on: day, timeZone: newYork)
            #expect(points == [WaitForecastPoint(time: wallClock(day, 14), waitMinutes: 30)])
        }
    }

    @Test func anHourTheClocksSkipIsLeftOut() {
        let sunday = LocalDay(year: 2027, month: 3, day: 7)
        let springForward = LocalDay(year: 2027, month: 3, day: 14)
        let history = history(recordedAt: [wallClock(sunday, 2, 10), wallClock(sunday, 3, 10)])
        let points = history.typicalWaits(rideID: "ride", on: springForward, timeZone: newYork, minimumSamples: 1)
        #expect(points.map(\.time) == [wallClock(springForward, 3)])
        #expect(history.typicalWaits(rideID: "ride", on: sunday, timeZone: newYork, minimumSamples: 1).map(\.time)
            == [wallClock(sunday, 2), wallClock(sunday, 3)])
    }
}

@Suite struct LateCloseHoursTests {
    private let newYearsEve = LocalDay(year: 2026, month: 12, day: 31)
    private var newYear: LocalDay { newYearsEve.adding(days: 1) }

    private var schedule: ParkSchedule {
        ParkSchedule(id: "mk", name: "Magic Kingdom Park", timeZoneID: newYork.identifier, entries: [
            ParkHours(day: newYearsEve, kind: .operating, opens: wallClock(newYearsEve, 9), closes: wallClock(newYear, 1)),
            ParkHours(day: newYear, kind: .operating, opens: wallClock(newYear, 9), closes: wallClock(newYear, 23)),
        ])
    }

    @Test func afterMidnightLastNightsHoursStillCount() {
        let halfPastMidnight = wallClock(newYear, 0, 30)
        #expect(schedule.currentOperatingHours(at: halfPastMidnight)?.day == newYearsEve)
        #expect(SpokenAnswers.parkHours(parkName: "Magic Kingdom Park", schedule: schedule, now: halfPastMidnight)
            == "Magic Kingdom Park is open until 1 AM.")
        // Once it has closed, the new day's hours take over.
        let later = wallClock(newYear, 1, 30)
        #expect(schedule.currentOperatingHours(at: later)?.day == newYear)
        #expect(SpokenAnswers.parkHours(parkName: "Magic Kingdom Park", schedule: schedule, now: later)
            == "Magic Kingdom Park opens at 9 AM today and closes at 11 PM.")
        #expect(schedule.currentOperatingHours(at: wallClock(newYear, 23, 30))?.day == newYear)
        let closed = SpokenAnswers.parkHours(parkName: "Magic Kingdom Park", schedule: schedule, now: wallClock(newYear, 23, 30))
        #expect(closed == "Magic Kingdom Park has closed for today.")
    }
}
