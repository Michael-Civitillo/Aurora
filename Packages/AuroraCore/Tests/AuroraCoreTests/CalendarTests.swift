import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)

/// A timed event from `start` to `end`, in hours after midnight in Orlando on 26 November 2026.
private func timed(_ title: String, from start: Double, to end: Double) -> AgendaEvent {
    AgendaEvent(
        id: title,
        title: title,
        start: instant(nov26Orlando + start * 3600),
        end: instant(nov26Orlando + end * 3600),
        calendarID: "family"
    )
}

@Suite struct CalendarDayPartTests {
    @Test func aMultiDayEventSaysHowItFallsOnEachDay() {
        // Thursday 3 PM to Saturday 5 PM.
        let visit = timed("Grandparents visit", from: 15, to: 65)
        #expect(Agenda.part(of: visit, on: thanksgiving, timeZone: newYork) == .starts)
        #expect(Agenda.part(of: visit, on: thanksgiving.adding(days: 1), timeZone: newYork) == .continues)
        #expect(Agenda.part(of: visit, on: thanksgiving.adding(days: 2), timeZone: newYork) == .ends)
    }

    @Test func anEventWithinOneDayIsWhole() {
        #expect(Agenda.part(of: timed("Soccer", from: 9, to: 10), on: thanksgiving, timeZone: newYork) == .whole)
        // Ending exactly at midnight keeps it on its own day.
        #expect(Agenda.part(of: timed("Movie night", from: 20, to: 24), on: thanksgiving, timeZone: newYork) == .whole)
        #expect(Agenda.part(of: timed("Reminder", from: 12, to: 12), on: thanksgiving, timeZone: newYork) == .whole)
    }

    @Test func anEventEndingAtMidnightFillsItsLastDay() {
        // Thursday 3 PM to midnight at the end of Friday.
        let trip = timed("Trip", from: 15, to: 48)
        #expect(Agenda.part(of: trip, on: thanksgiving, timeZone: newYork) == .starts)
        #expect(Agenda.part(of: trip, on: thanksgiving.adding(days: 1), timeZone: newYork) == .continues)
        // Overnight, Thursday 7 PM to Friday 10 AM.
        let sleepover = timed("Sleepover", from: 19, to: 34)
        #expect(Agenda.part(of: sleepover, on: thanksgiving.adding(days: 1), timeZone: newYork) == .ends)
    }
}

@Suite struct FamilyDayMidnightTests {
    @Test func anEventWithNoLengthAtMidnightIsDrawn() {
        let trash = timed("Trash night", from: 0, to: 0)
        let day = Agenda.days(events: [trash], from: thanksgiving, count: 1, timeZone: newYork)[0]
        #expect(day.events.map(\.title) == ["Trash night"])
        let placed = FamilyDay.place(day.events, on: thanksgiving, timeZone: newYork)
        #expect(placed.map(\.event.title) == ["Trash night"])
        #expect(placed.map(\.startHour) == [0])
        #expect(placed.map(\.endHour) == [0.25])
    }

    @Test func theDayBeforeStillEndsAtMidnight() {
        // These end as the day starts, so they belong to the day before.
        let late = timed("Late show", from: -2, to: 0)
        #expect(FamilyDay.place([late], on: thanksgiving, timeZone: newYork).isEmpty)
        #expect(Agenda.days(events: [late], from: thanksgiving, count: 1, timeZone: newYork)[0].events.isEmpty)
        // A moment with no length at the next midnight belongs to the next day.
        #expect(FamilyDay.place([timed("Tomorrow", from: 24, to: 24)], on: thanksgiving, timeZone: newYork).isEmpty)
    }
}
