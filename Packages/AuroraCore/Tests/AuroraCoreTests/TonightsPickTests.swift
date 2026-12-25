import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)
private let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

/// A moment on the day by Orlando's clock, such as 16.5 for 4:30 PM.
private func at(_ hour: Double) -> Date {
    instant(nov26Orlando + hour * 3600)
}

/// One park's evening. It closes at 9 PM, half an hour away, with a 30 minute average
/// wait, unless a test says otherwise.
private func evening(
    _ name: String,
    closes: Double? = 21,
    wait: Int? = 30,
    crowd: CrowdLevel? = .quiet,
    drive: Double? = 30,
    rainyHours: Set<Int>? = nil,
    shows: [ShowTimes] = [],
    starred: Int = 0,
    zone: TimeZone = newYork
) -> ParkEvening {
    ParkEvening(
        park: FollowedPark(id: name, name: name, destinationID: "resort"),
        hours: closes.map { ParkHours(day: thanksgiving, kind: .operating, opens: at(9), closes: at($0)) },
        averageWait: wait,
        crowd: crowd,
        drive: drive.map { $0 * 60 },
        forecast: rainyHours.map { rainy in
            (0..<24).map { hour in
                HourlyWeather(time: at(Double(hour)), temperatureC: 24, precipitationChance: rainy.contains(hour) ? 80 : 5, condition: .showers, isDay: hour < 18)
            }
        },
        shows: shows,
        starredRidesOpen: starred,
        timeZone: zone
    )
}

private func pick(_ evenings: [ParkEvening], at hour: Double = 16.5, home: TimeZone = newYork) -> TonightsPick {
    TonightsPick.make(from: evenings, at: at(hour), homeTimeZone: home)
}

private func names(_ pick: TonightsPick) -> [String] {
    pick.options.map(\.park.name)
}

private let luminous = ShowTimes(name: "Luminous The Symphony of Us", times: [at(21)])

@Suite struct TonightsPickTests {
    // MARK: Which park

    @Test func theEveningIsWeighedInMinutes() {
        // There at 5:45 PM until 9 PM is 195 minutes, less three 20 minute lines and the
        // half hour home.
        let only = pick([evening("EPCOT", wait: 20)])
        #expect(only.best?.score == 195 - 60 - 30)
        #expect(only.strengths.isEmpty)
    }

    @Test func shorterLinesWin() {
        let found = pick([evening("Busy", wait: 50), evening("Quiet", wait: 20)])
        #expect(names(found) == ["Quiet", "Busy"])
        #expect(found.strengths == [.shortestLines])
    }

    @Test func aShorterDriveWins() {
        let found = pick([evening("Far", drive: 75), evening("Near", drive: 20)])
        #expect(names(found) == ["Near", "Far"])
        #expect(found.strengths == [.shortestDrive])
    }

    @Test func aDryEveningWins() {
        let found = pick([evening("Wet", rainyHours: [18, 19]), evening("Dry", rainyHours: [])])
        #expect(names(found) == ["Dry", "Wet"])
        #expect(found.strengths == [.driest])
        #expect(found.best?.rain == [])
        // Two hours of rain cost an hour.
        #expect(found.options[0].score - found.options[1].score == 60)
        #expect(found.options[1].rain == [RainWindow(start: at(18), end: at(20), peakChance: 80)])
    }

    @Test func rainOverByTheTimeTheyArriveCostsNothing() {
        let found = pick([evening("Early shower", rainyHours: [14, 15, 16]), evening("Dry", rainyHours: [])])
        #expect(names(found) == ["Early shower", "Dry"])
        #expect(found.best?.rain == [])
    }

    @Test func starredRidesTipTheBalance() {
        #expect(names(pick([evening("Plain"), evening("Loved", starred: 2)])) == ["Loved", "Plain"])
        // Past three, more starred rides are no better than three: an evening holds no more.
        let many = pick([evening("Three", starred: 3), evening("Nine", starred: 9)])
        #expect(names(many) == ["Three", "Nine"])
    }

    @Test func evenParksKeepTheFamilysOrder() {
        #expect(names(pick([evening("B"), evening("A"), evening("C")])) == ["B", "A", "C"])
    }

    // MARK: When it gets late

    @Test func aParkOpenLateWinsOnceTheOthersAreClosing() {
        let parks = [evening("EPCOT", wait: 20), evening("Magic Kingdom Park", closes: 23, wait: 40)]
        #expect(names(pick(parks)) == ["EPCOT", "Magic Kingdom Park"])
        // At 6:30 PM the earliest they could be in EPCOT is 7:45, an hour and a quarter before it closes.
        let late = pick(parks, at: 18.5)
        #expect(names(late) == ["Magic Kingdom Park"])
        #expect(late.passedOver.map(\.drawback) == [.closesTooSoon(at(21))])
    }

    @Test func aPartyNightEndsTheEveningEarly() {
        // Day guests leave at 6 PM.
        let found = pick([evening("Magic Kingdom Park", closes: 18, wait: 15), evening("EPCOT", wait: 45)])
        #expect(names(found) == ["EPCOT"])
        #expect(found.passedOver.map(\.id) == ["Magic Kingdom Park"])
    }

    @Test func aNightShowKeepsAParkInPlay() {
        let found = pick([evening("EPCOT", shows: [luminous])], at: 18.5)
        #expect(found.best?.show == Performance(name: "Luminous The Symphony of Us", time: at(21)))
        // Once they could no longer be there for it, the park is out.
        #expect(pick([evening("EPCOT", shows: [luminous])], at: 19.8).best == nil)
    }

    @Test func everyParkIsOutLateAtNight() {
        let found = pick([evening("EPCOT", shows: [luminous]), evening("Magic Kingdom Park", closes: 23)], at: 22.5)
        #expect(found.best == nil)
        #expect(found.passedOver.count == 2)
    }

    // MARK: When to leave

    @Test func leaveInTimeForTheShow() {
        let best = pick([evening("EPCOT", drive: 24, shows: [luminous])]).best
        // 45 minutes to park and walk in before 9 PM, and a 24 minute drive before that,
        // to the five minutes below 7:51.
        #expect(best?.arriveBy == at(20.25))
        #expect(best?.leaveBy == at(19 + 50.0 / 60))
    }

    @Test func leaveInTimeForTwoHoursWithNoShow() {
        let best = pick([evening("Universal Studios Florida", drive: 30)]).best
        #expect(best?.show == nil)
        #expect(best?.arriveBy == at(18.25))
        #expect(best?.leaveBy == at(17.75))
    }

    @Test func withNoDriveThereIsOnlyAnArrival() {
        let best = pick([evening("EPCOT", drive: nil, shows: [luminous])]).best
        #expect(best?.leaveBy == nil)
        #expect(best?.arriveBy == at(20.25))
    }

    // MARK: The show to go for

    @Test func theFinaleComesBeforeAParade() {
        let shows = [
            ShowTimes(name: "Disney Starlight Parade", times: [at(20.75), at(22.5)]),
            ShowTimes(name: "Tree Lighting", times: [at(18.25)]),
            ShowTimes(name: "Happily Ever After", times: [at(20)]),
            ShowTimes(name: "Festival of Fantasy Parade", times: [at(12), at(15)]),
        ]
        func show(from hour: Double) -> String? {
            TonightsPick.nightShow(in: shows, from: at(hour), timeZone: newYork)?.name
        }
        #expect(show(from: 17) == "Happily Ever After")
        // Too late for the fireworks, there is still the last parade.
        #expect(show(from: 20.5) == "Disney Starlight Parade")
        #expect(TonightsPick.nightShow(in: shows, from: at(20.5), timeZone: newYork)?.time == at(22.5))
        #expect(show(from: 23) == nil)
        // A parade in the afternoon is no reason to go in the evening.
        #expect(TonightsPick.nightShow(in: [shows[3]], from: at(11), timeZone: newYork) == nil)
    }

    @Test func aTicketedShowIsNoReasonToGo() {
        let party = ShowTimes(name: "Party Fireworks", times: [at(22)], isTicketedEvent: true)
        #expect(TonightsPick.nightShow(in: [party], from: at(17), timeZone: newYork) == nil)
    }

    // MARK: What isn't known

    @Test func theMorningGoesByTheCrowdsNotTheWaits() {
        // At rope drop a busy park can still have short lines.
        let parks = [evening("Busy", wait: 10, crowd: .busy), evening("Quiet", wait: 25, crowd: .quiet)]
        let morning = pick(parks, at: 9.5)
        #expect(names(morning) == ["Quiet", "Busy"])
        #expect(morning.best?.averageWait == nil)
        #expect(morning.strengths == [.lightestCrowd])
        #expect(names(pick(parks, at: 15)) == ["Busy", "Quiet"])
    }

    @Test func aParkWithNoWaitsGoesByItsCrowds() {
        let found = pick([evening("Busy", wait: nil, crowd: .veryBusy), evening("Quiet", wait: nil, crowd: .veryQuiet)])
        #expect(names(found) == ["Quiet", "Busy"])
        #expect(TonightsPick.usualWait(nil) == 35)
    }

    @Test func aParkFarAwayIsNoEveningOut() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let found = pick([evening("EPCOT", wait: 60), evening("Busch Gardens", wait: 5, drive: 150), evening("Tokyo Disneyland", wait: 5, drive: nil, zone: tokyo)])
        #expect(names(found) == ["EPCOT"])
        #expect(found.passedOver.map(\.drawback) == [.tooFar(9000), .noDrive])
    }

    @Test func aParkWithItsDriveStillToComeIsNeitherFavoredNorLeftOut() {
        let found = pick([evening("Unknown", drive: nil), evening("Near", drive: 20), evening("Far", drive: 60)])
        // It counts as an hour away, like the farthest, and comes before it in the family's order.
        #expect(names(found) == ["Near", "Unknown", "Far"])
        #expect(found.options[1].score == found.options[2].score)
        // Aurora says when to be there, and doesn't make up when to leave.
        #expect(found.options[1].leaveBy == nil)
        #expect(found.options[1].arriveBy == found.options[2].arriveBy)
        #expect(!found.strengths.contains(.shortestDrive))
    }

    @Test func withNoDrivesAParkOnAnotherClockIsFar() {
        let found = pick([evening("EPCOT", drive: nil), evening("Disneyland Park", wait: 5, drive: nil, zone: losAngeles)])
        #expect(names(found) == ["EPCOT"])
        #expect(found.passedOver.map(\.drawback) == [.noDrive])
    }

    @Test func withNoDrivesAParkAFlightAwayIsFarOnTheSameClock() {
        // A family in New York that follows the Orlando parks shares their clock.
        let newYorkCity = Place(name: "New York", latitude: 40.7128, longitude: -74.0060)
        #expect((1_490_000..<1_530_000).contains(newYorkCity.distance(to: .orlando)))
        #expect(Place.orlando.distance(to: .orlando) == 0)
        var epcot = evening("EPCOT", drive: nil)
        epcot.distance = newYorkCity.distance(to: .orlando)
        #expect(pick([epcot]).passedOver.map(\.drawback) == [.noDrive])
        // Half an hour down the road, it is an evening out.
        epcot.distance = 30_000
        #expect(pick([epcot]).best?.park.name == "EPCOT")
        // A drive Apple Maps knows says more than the distance does.
        epcot.distance = 200_000
        epcot.drive = 100 * 60
        #expect(pick([epcot]).best?.park.name == "EPCOT")
    }

    @Test func aParkWithNoHoursIsPassedOver() {
        let found = pick([evening("Closed", closes: nil), evening("EPCOT")])
        #expect(names(found) == ["EPCOT"])
        #expect(found.passedOver.map(\.drawback) == [.noHours])
    }

    @Test func onlyAClearLeadIsAStrength() {
        // A minute here or there is no reason to choose a park.
        let close = pick([evening("A", wait: 28, drive: 28), evening("B", wait: 30, drive: 30)])
        #expect(close.strengths.isEmpty)
        #expect(close.reason == nil)
        // Nothing is claimed over a park whose waits or forecast aren't known.
        let unknown = pick([evening("A", wait: 10, rainyHours: []), evening("B", wait: nil, crowd: .veryBusy)])
        #expect(unknown.best?.park.name == "A")
        #expect(unknown.strengths.isEmpty)
        let clear = pick([evening("A", closes: 23, wait: 20, drive: 20, shows: [luminous]), evening("B", wait: 45, drive: 40)])
        #expect(clear.strengths == [.shortestLines, .shortestDrive, .onlyShow, .openLatest])
        #expect(clear.reason == "the shortest lines, the shortest drive and the only night show you can still make")
    }

    // MARK: When to ask

    @Test func theBoardAsksFromTwoInTheAfternoon() {
        #expect(!TonightsPick.isTimeToAsk(at: at(13.9), in: newYork))
        #expect(TonightsPick.isTimeToAsk(at: at(14), in: newYork))
        #expect(TonightsPick.isTimeToAsk(at: at(23.5), in: newYork))
        #expect(!TonightsPick.isTimeToAsk(at: at(0.5), in: newYork))
    }

    @Test func fiveOClockIsFiveOClockWhenTheClocksChange() {
        let fallBack = LocalDay(year: 2026, month: 11, day: 1)
        #expect(fallBack.time(minuteOfDay: 17 * 60, in: newYork) == fallBack.start(in: newYork).addingTimeInterval(18 * 3600))
        let springForward = LocalDay(year: 2026, month: 3, day: 8)
        #expect(springForward.time(minuteOfDay: 17 * 60, in: newYork) == springForward.start(in: newYork).addingTimeInterval(16 * 3600))
        #expect(thanksgiving.time(minuteOfDay: 14 * 60 + 30, in: newYork) == at(14.5))
    }

    // MARK: From the feeds

    /// The Disney parks' evenings from the recorded feeds, all the same drive away.
    private func recordedEvenings(now: Date) throws -> [ParkEvening] {
        let live = try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: now)
        let schedules = try ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_wdw"))
        return ParkCatalog.waltDisneyWorld.parks.map { park in
            ParkEvening(
                park: FollowedPark(id: park.id, name: park.name, destinationID: live.destinationID),
                schedule: schedules.first { $0.id == park.id },
                attractions: live.attractions,
                drive: 40 * 60,
                now: now,
                fallbackTimeZone: live.timeZone
            )
        }
    }

    @Test func aParksEveningIsReadFromTheFeeds() throws {
        let kingdom = try #require(recordedEvenings(now: at(16.5)).first)
        #expect(kingdom.park.name == "Magic Kingdom Park")
        #expect(kingdom.hours?.closes == at(23))
        #expect(kingdom.averageWait == 43)
        #expect(kingdom.crowd == .busy)
        #expect(kingdom.shows.map(\.name).contains("Happily Ever After"))
        #expect(kingdom.timeZone == newYork)
    }

    @Test func theRecordedEveningHasAPick() throws {
        let found = try TonightsPick.make(from: recordedEvenings(now: at(16.5)), at: at(16.5), homeTimeZone: newYork)
        // Open until 11 PM, with the fireworks. Hollywood Studios has its own show, EPCOT the
        // longest lines, and at Animal Kingdom there is only time for the one at closing.
        #expect(names(found) == ["Magic Kingdom Park", "Disney's Hollywood Studios", "EPCOT", "Disney's Animal Kingdom Theme Park"])
        #expect(found.strengths == [.openLatest])
        #expect(found.best?.show == Performance(name: "Happily Ever After", time: at(20)))
        #expect(found.best?.leaveBy == at(18 + 35.0 / 60))
        #expect(found.passedOver.isEmpty)
    }

    @Test func onAPartyNightTheKingdomIsOut() throws {
        // The next day it closes to day guests at 6 PM for a ticketed party.
        let nextDay = at(24 + 16.5)
        let found = try TonightsPick.make(from: recordedEvenings(now: nextDay), at: nextDay, homeTimeZone: newYork)
        #expect(!names(found).contains("Magic Kingdom Park"))
        let kingdom = found.passedOver.first { $0.park.name == "Magic Kingdom Park" }
        #expect(kingdom?.drawback == .closesTooSoon(at(24 + 18)))
    }

    // MARK: Out loud

    @Test func siriSaysThePickAndWhenToLeave() {
        let found = pick([
            evening("Disney's Hollywood Studios", wait: 40, drive: 27),
            evening("EPCOT", wait: 22, drive: 24, rainyHours: [], shows: [luminous]),
        ])
        #expect(SpokenAnswers.tonight(found) == "EPCOT looks best tonight. Of your parks, it has the shortest lines and the only night show you can still make. Rides are averaging a 22 minute wait, and it's about a 24 minute drive. Leave by 7:50 PM to make Luminous The Symphony of Us at 9 PM. Hollywood Studios comes next.")
    }

    @Test func siriSaysTheDriveIsFromHomeWhereItMayNotBe() {
        let found = pick([evening("EPCOT", wait: 22, drive: 24, rainyHours: [], shows: [luminous])])
        let answer = SpokenAnswers.tonight(found, fromHome: true)
        #expect(answer.contains("it's about a 24 minute drive from home. Leave home by 7:50 PM to make Luminous"))
        // With no drive to go by, there is nothing to say about home.
        let noDrive = pick([evening("EPCOT", drive: nil)])
        #expect(SpokenAnswers.tonight(noDrive, fromHome: true) == SpokenAnswers.tonight(noDrive))
    }

    @Test func siriMentionsRainAndClosing() {
        let found = pick([evening("Universal Epic Universe", wait: nil, crowd: .busy, drive: nil, rainyHours: [18])])
        #expect(SpokenAnswers.tonight(found) == "Epic Universe looks best tonight. It should be busy. Rain is likely from 6 PM to 7 PM. Be there by 6:15 PM to have two hours before it closes at 9 PM.")
    }

    @Test func siriSaysWhenItIsTooLate() {
        #expect(SpokenAnswers.tonight(pick([evening("EPCOT")], at: 22)).hasPrefix("It's too late for a park tonight."))
        #expect(SpokenAnswers.tonight(pick([])).hasPrefix("I couldn't work out tonight's parks"))
        // With no hours to go by, it isn't late: the feed couldn't be reached.
        #expect(SpokenAnswers.tonight(pick([evening("EPCOT", closes: nil)])).hasPrefix("I couldn't work out tonight's parks"))
    }

    @Test func theBriefingMentionsTonightOnAFreeWeekendMorning() {
        let saturday = LocalDay(year: 2026, month: 11, day: 28)
        #expect(Briefing.mentionsTonight(on: saturday, hasParkDay: false))
        #expect(!Briefing.mentionsTonight(on: saturday, hasParkDay: true))
        #expect(!Briefing.mentionsTonight(on: thanksgiving, hasParkDay: false))

        var briefing = Briefing(now: at(7.25), timeZone: newYork)
        briefing.tonight = pick([evening("EPCOT", shows: [luminous])], at: 7.25).best
        #expect(SpokenAnswers.briefing(briefing) == "Good morning! It's Thursday, November 26. If you're thinking of a park tonight, EPCOT looks best. It should be quiet, and Luminous The Symphony of Us is at 9 PM.")
        briefing.tonight = pick([evening("EPCOT", crowd: nil)], at: 7.25).best
        #expect(SpokenAnswers.briefing(briefing).hasSuffix("EPCOT looks best. It's open until 9 PM."))
    }

    // MARK: Settings

    @Test func settingsFromBeforeThePickStillLoad() throws {
        let old = try JSONDecoder().decode(HubSettings.self, from: Data(#"{"parks":{"sort":"name"}}"#.utf8))
        #expect(old.parks.sort == .name)
        #expect(old.parks.tonight == TonightSettings())
        #expect(old.parks.tonight.showsOnBoard)
        #expect(old.parks.parksForTonight == old.parks.parks)
    }

    @Test func aParkLeftOutIsNeverPicked() throws {
        var settings = HubSettings()
        let epic = "12dbb85b-265f-44e6-bccf-f1faa17211fc"
        settings.parks.tonight = TonightSettings(showsOnBoard: false, leftOutParkIDs: [epic])
        let loaded = try JSONDecoder().decode(HubSettings.self, from: JSONEncoder().encode(settings))
        #expect(loaded == settings)
        #expect(!loaded.parks.parksForTonight.map(\.id).contains(epic))
        #expect(loaded.parks.parksForTonight.count == loaded.parks.parks.count - 1)
    }
}
