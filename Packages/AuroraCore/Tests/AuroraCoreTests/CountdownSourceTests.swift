import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)

private func allDay(_ id: String, _ title: String, day offset: Int, days: Int = 1) -> AgendaEvent {
    let start = instant(nov26Orlando + Double(offset) * 86_400)
    return AgendaEvent(
        id: id, title: title, start: start,
        end: start.addingTimeInterval(Double(days) * 86_400 - 1),
        isAllDay: true, calendarID: "c", color: PaletteColor.coral.rgb
    )
}

/// Countdowns from whole calendars, from events picked one at a time, and made in Aurora.
@Suite struct CountdownSourceTests {
    @Test func aCountdownMadeInAuroraCountsDown() {
        let id = UUID()
        let trip = LocalCountdown(id: id, title: "Beach week", emoji: "🏖️", firstDay: thanksgiving.adding(days: 10), lastDay: thanksgiving.adding(days: 14), color: .ocean)
        let countdown = Countdowns.make(from: [trip], on: thanksgiving)[0]
        #expect(countdown.id == "local-\(id.uuidString)")
        #expect(countdown.title == "Beach week")
        #expect(countdown.emoji == "🏖️")
        #expect(countdown.firstDay == thanksgiving.adding(days: 10))
        #expect(countdown.lastDay == thanksgiving.adding(days: 14))
        #expect(countdown.color == PaletteColor.ocean.rgb)
        #expect(countdown.origin == .local(id))
        #expect(countdown.origin.localID == id)
        #expect(countdown.origin.pickedEventID == nil)
        #expect(Countdowns.sentence(for: countdown, on: thanksgiving, unit: .sleeps) == "10 sleeps until Beach week")
    }

    @Test func aLeadingEmojiInTheNameBecomesThePicture() {
        let typed = LocalCountdown(title: "🎄 Christmas", firstDay: LocalDay(year: 2026, month: 12, day: 25))
        let countdown = Countdowns.make(from: [typed], on: thanksgiving)[0]
        #expect(countdown.emoji == "🎄")
        #expect(countdown.title == "Christmas")
        // A chosen picture wins, and the name is kept as typed.
        let chosen = LocalCountdown(title: "🎄 Christmas", emoji: "🎅", firstDay: LocalDay(year: 2026, month: 12, day: 25))
        #expect(Countdowns.make(from: [chosen], on: thanksgiving)[0].emoji == "🎅")
        let blank = LocalCountdown(title: "Christmas", emoji: "", firstDay: LocalDay(year: 2026, month: 12, day: 25))
        #expect(Countdowns.make(from: [blank], on: thanksgiving)[0].emoji == nil)
    }

    @Test func theEndIsNeverBeforeTheStart() {
        let odd = LocalCountdown(title: "Trip", firstDay: thanksgiving, lastDay: thanksgiving.adding(days: -3))
        #expect(odd.lastDay == thanksgiving)
        #expect(odd.length == 1)
    }

    @Test func aYearlyCountdownComesRoundAgain() {
        // Mia's birthday was made on her birthday in 2025.
        let birthday = LocalCountdown(title: "Mia's birthday", firstDay: LocalDay(year: 2025, month: 12, day: 3), repeatsYearly: true)
        #expect(birthday.nextTime(from: thanksgiving).first == LocalDay(year: 2026, month: 12, day: 3))
        #expect(birthday.nextTime(from: LocalDay(year: 2026, month: 12, day: 3)).first == LocalDay(year: 2026, month: 12, day: 3))
        #expect(birthday.nextTime(from: LocalDay(year: 2026, month: 12, day: 4)).first == LocalDay(year: 2027, month: 12, day: 3))
        #expect(!birthday.isFinished(on: LocalDay(year: 2030, month: 1, day: 1)))

        // A yearly countdown never comes before its first time.
        let later = LocalCountdown(title: "Reunion", firstDay: LocalDay(year: 2028, month: 7, day: 4), repeatsYearly: true)
        #expect(later.nextTime(from: thanksgiving).first == LocalDay(year: 2028, month: 7, day: 4))

        // A one-off keeps its days, even once they have passed.
        let once = LocalCountdown(title: "Recital", firstDay: LocalDay(year: 2026, month: 5, day: 1))
        #expect(once.nextTime(from: thanksgiving).first == LocalDay(year: 2026, month: 5, day: 1))
        #expect(once.isFinished(on: thanksgiving))
        #expect(Countdowns.upcoming(Countdowns.make(from: [once], on: thanksgiving), on: thanksgiving).isEmpty)
    }

    @Test func aYearlyTripOverNewYearIsStillUnderWay() {
        let trip = LocalCountdown(title: "Ski trip", firstDay: LocalDay(year: 2025, month: 12, day: 30), lastDay: LocalDay(year: 2026, month: 1, day: 2), repeatsYearly: true)
        let newYearsDay = LocalDay(year: 2027, month: 1, day: 1)
        let days = trip.nextTime(from: newYearsDay)
        #expect(days.first == LocalDay(year: 2026, month: 12, day: 30))
        #expect(days.last == LocalDay(year: 2027, month: 1, day: 2))
        let countdown = Countdowns.make(from: [trip], on: newYearsDay)[0]
        #expect(Countdowns.status(of: countdown, on: newYearsDay) == .happening(day: 3, of: 4))
    }

    @Test func aLeapDayFallsOnTheLastDayOfFebruaryInOtherYears() {
        let leap = LocalCountdown(title: "Leap day party", firstDay: LocalDay(year: 2024, month: 2, day: 29), repeatsYearly: true)
        #expect(leap.nextTime(from: thanksgiving).first == LocalDay(year: 2027, month: 2, day: 28))
        #expect(leap.nextTime(from: LocalDay(year: 2027, month: 12, day: 1)).first == LocalDay(year: 2028, month: 2, day: 29))
    }

    @Test func pickedEventsAreMarkedAsPicked() {
        let events = [allDay("trip|1", "🎢 Epic Universe", day: 16, days: 2), allDay("party|2", "Party", day: 11)]
        let countdowns = Countdowns.make(from: events, timeZone: newYork) { event in
            .pickedEvent(event.id == "trip|1" ? "trip-event" : "party-event")
        }
        #expect(countdowns.map(\.origin) == [.pickedEvent("trip-event"), .pickedEvent("party-event")])
        #expect(countdowns[0].origin.pickedEventID == "trip-event")
        #expect(countdowns[0].origin.localID == nil)
        #expect(countdowns[0].title == "Epic Universe")
        #expect(Countdowns.make(from: events, timeZone: newYork).allSatisfy { $0.origin == .countdownCalendar })
    }

    @Test func allThreeSourcesShowTogetherSoonestFirst() {
        let fromCalendar = Countdowns.make(from: [allDay("christmas|1", "🎄 Christmas", day: 29)], timeZone: newYork)
        let picked = Countdowns.make(from: [allDay("trip|2", "Epic Universe", day: 16)], timeZone: newYork) { _ in .pickedEvent("trip") }
        let local = Countdowns.make(from: [LocalCountdown(title: "Last day of school", firstDay: thanksgiving.adding(days: 22))], on: thanksgiving)
        let all = Countdowns.upcoming(fromCalendar + picked + local, on: thanksgiving)
        #expect(all.map(\.title) == ["Epic Universe", "Last day of school", "Christmas"])
    }

    @Test func anEventInACountdownCalendarThatWasAlsoPickedShowsOnce() {
        let event = allDay("trip|1", "Epic Universe", day: 16)
        let fromCalendar = Countdowns.make(from: [event], timeZone: newYork)
        let picked = Countdowns.make(from: [event], timeZone: newYork) { _ in .pickedEvent("trip") }
        // Whichever order they arrive in, the calendar's copy is the one kept.
        #expect(Countdowns.upcoming(fromCalendar + picked, on: thanksgiving).map(\.origin) == [.countdownCalendar])
        #expect(Countdowns.upcoming(picked + fromCalendar, on: thanksgiving).map(\.origin) == [.countdownCalendar])
    }

    @Test func settingsKnowWhereCountdownsComeFrom() {
        var settings = CountdownSettings()
        #expect(!settings.hasSources)
        #expect(!settings.usesCalendar)
        settings.localCountdowns = [LocalCountdown(title: "Trip", firstDay: thanksgiving)]
        #expect(settings.hasSources)
        #expect(!settings.usesCalendar)
        settings.pickedEventIDs = ["event"]
        #expect(settings.usesCalendar)
        settings = CountdownSettings(calendarIDs: ["countdowns"])
        #expect(settings.hasSources)
        #expect(settings.usesCalendar)
    }

    @Test func savingAndDeletingClearsOutFinishedOnes() {
        let past = LocalCountdown(title: "Recital", firstDay: thanksgiving.adding(days: -10))
        let yearly = LocalCountdown(title: "Birthday", firstDay: thanksgiving.adding(days: -400), repeatsYearly: true)
        let underWay = LocalCountdown(title: "Long weekend", firstDay: thanksgiving.adding(days: -1), lastDay: thanksgiving.adding(days: 2))
        var settings = CountdownSettings(localCountdowns: [past, yearly, underWay])

        var trip = LocalCountdown(title: "Trip", firstDay: thanksgiving.adding(days: 30))
        settings.save(trip, today: thanksgiving)
        #expect(settings.localCountdowns.map(\.title) == ["Birthday", "Long weekend", "Trip"])

        trip.title = "Beach trip"
        settings.save(trip, today: thanksgiving)
        #expect(settings.localCountdowns.map(\.title) == ["Birthday", "Long weekend", "Beach trip"])

        settings.deleteLocalCountdown(id: yearly.id, today: thanksgiving)
        #expect(settings.localCountdowns.map(\.title) == ["Long weekend", "Beach trip"])
    }

    @Test func filesFromBeforeThisStillLoad() throws {
        let old = #"{"countdowns":{"calendarIDs":["countdowns"],"unit":"days"}}"#
        let settings = try JSONDecoder().decode(HubSettings.self, from: Data(old.utf8))
        #expect(settings.countdowns.calendarIDs == ["countdowns"])
        #expect(settings.countdowns.unit == .days)
        #expect(settings.countdowns.pickedEventIDs.isEmpty)
        #expect(settings.countdowns.localCountdowns.isEmpty)
    }

    @Test func oneUnreadableCountdownLeavesTheRest() throws {
        let json = #"""
        {"localCountdowns":[
            {"title":"Trip","firstDay":"2026-12-20"},
            {"title":"No date"},
            {"title":"Bad date","firstDay":"soon"},
            {"id":"6F9619FF-8B86-4011-B42D-00C04FC964FF","title":"Birthday","emoji":"🎂","firstDay":"2026-12-03","repeatsYearly":true,"color":"grape"}
        ]}
        """#
        let settings = try JSONDecoder().decode(CountdownSettings.self, from: Data(json.utf8))
        #expect(settings.localCountdowns.map(\.title) == ["Trip", "Birthday"])
        let trip = settings.localCountdowns[0]
        #expect(trip.lastDay == trip.firstDay)
        #expect(!trip.repeatsYearly)
        #expect(trip.color == .sunshine)
        let birthday = settings.localCountdowns[1]
        #expect(birthday.id == UUID(uuidString: "6F9619FF-8B86-4011-B42D-00C04FC964FF"))
        #expect(birthday.emoji == "🎂")
        #expect(birthday.repeatsYearly)
        #expect(birthday.color == .grape)
    }

    @Test func everythingSurvivesASaveAndLoad() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora-tests-\(UUID().uuidString)")
            .appendingPathComponent("settings.json")
        let store = SettingsStore(fileURL: file)
        var settings = HubSettings()
        settings.countdowns = CountdownSettings(
            calendarIDs: ["countdowns"],
            pickedEventIDs: ["family-calendar:trip"],
            localCountdowns: [
                LocalCountdown(title: "Beach week", emoji: "🏖️", firstDay: thanksgiving.adding(days: 40), lastDay: thanksgiving.adding(days: 44), color: .ocean),
                LocalCountdown(title: "Mia's birthday", firstDay: LocalDay(year: 2025, month: 12, day: 3), repeatsYearly: true),
            ],
            unit: .days
        )
        try store.save(settings)
        #expect(store.load() == settings)
    }
}
