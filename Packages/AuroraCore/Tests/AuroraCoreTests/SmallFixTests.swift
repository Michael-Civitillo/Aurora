import Foundation
import Testing
@testable import AuroraCore

private let birthday = LocalDay(year: 2026, month: 11, day: 28)

private func meal(_ id: String, hour: Double?) -> AgendaEvent {
    let dayStart = instant(nov26Orlando + 2 * 86_400)
    let start = dayStart.addingTimeInterval((hour ?? 0) * 3600)
    let end = hour == nil ? dayStart.addingTimeInterval(86_399) : start.addingTimeInterval(3600)
    return AgendaEvent(id: id, title: id, start: start, end: end, isAllDay: hour == nil, calendarID: "meals")
}

@Suite struct SmallFixTests {
    @Test func aYearlyCountdownShowsOnlyItsNextTime() {
        // EventKit hands over this year's and next year's birthday when both fall in the window.
        let list = [
            Countdown(id: "mia-birthday|1827201600", title: "Mia's birthday", firstDay: birthday.adding(days: 365)),
            Countdown(id: "mia-birthday|1795665600", title: "Mia's birthday", firstDay: birthday),
            Countdown(id: "christmas|1798174800", title: "Christmas", firstDay: LocalDay(year: 2026, month: 12, day: 25)),
            Countdown(id: "demo-3", title: "Beach week", firstDay: birthday.adding(days: 40)),
        ]
        let dayBefore = Countdowns.upcoming(list, on: birthday.adding(days: -1))
        #expect(dayBefore.map(\.id) == ["mia-birthday|1795665600", "christmas|1798174800", "demo-3"])
        let onTheDay = Countdowns.upcoming(list, on: birthday)
        #expect(onTheDay.map(\.id) == ["mia-birthday|1795665600", "christmas|1798174800", "demo-3"])
        let dayAfter = Countdowns.upcoming(list, on: birthday.adding(days: 1))
        #expect(dayAfter.map(\.id) == ["christmas|1798174800", "demo-3", "mia-birthday|1827201600"])
    }

    @Test func separateEventsWithTheSameNameBothShow() {
        let list = [
            Countdown(id: "swim-a|1", title: "Swim meet", firstDay: birthday.adding(days: 3)),
            Countdown(id: "swim-b|2", title: "Swim meet", firstDay: birthday.adding(days: 30)),
        ]
        #expect(Countdowns.upcoming(list, on: birthday).map(\.id) == ["swim-a|1", "swim-b|2"])
    }

    @Test func dinnerIsNeverABreakfastOrLunch() {
        func day(_ events: [AgendaEvent]) -> AgendaDay {
            Agenda.days(events: events, from: birthday, count: 1, timeZone: newYork)[0]
        }
        let breakfastOnly = day([meal("Pancake breakfast", hour: 9)])
        #expect(MealPlan.dinner(for: breakfastOnly, timeZone: newYork) == nil)
        #expect(MealPlan.headline(for: breakfastOnly, timeZone: newYork)?.id == "Pancake breakfast")

        let lunchAndAllDay = day([meal("Soup", hour: 12), meal("Taco night", hour: nil)])
        #expect(MealPlan.dinner(for: lunchAndAllDay, timeZone: newYork)?.id == "Taco night")

        let timedDinner = day([meal("Pizza night", hour: nil), meal("Grill burgers", hour: 18)])
        #expect(MealPlan.dinner(for: timedDinner, timeZone: newYork)?.id == "Grill burgers")
        #expect(MealPlan.dinner(for: day([]), timeZone: newYork) == nil)
    }

    @Test func hugeNumbersInAFeedAreMissingRatherThanACrash() throws {
        let json = Data(#"[35.4, 1e19, -1e19, "99999999999999999999", 9223372036854775807, "12", "abc", null]"#.utf8)
        let numbers = try JSONDecoder().decode([LenientNumber?].self, from: json)
        #expect(numbers.map { $0?.rounded } == [35, nil, nil, nil, nil, 12, nil, nil])
    }
}
