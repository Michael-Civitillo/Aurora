import Foundation
import Testing
@testable import AuroraCore

/// Loads a recorded response from the Fixtures folder.
enum Fixture {
    static func data(_ name: String, kind: String = "json") throws -> Data {
        let base = Bundle.module.resourceURL ?? Bundle.module.bundleURL
        return try Data(contentsOf: base.appendingPathComponent("Fixtures").appendingPathComponent(name + "." + kind))
    }
}

/// Midnight UTC at the start of 2026-11-26, the day the fixtures were recorded.
let nov26UTC: TimeInterval = 1_795_651_200
/// Midnight in Orlando on the same day.
let nov26Orlando: TimeInterval = nov26UTC + 5 * 3600
let newYork = TimeZone(identifier: "America/New_York")!

func instant(_ secondsSinceEpoch: TimeInterval) -> Date {
    Date(timeIntervalSince1970: secondsSinceEpoch)
}

@Suite struct LocalDayTests {
    @Test func civilDatesRoundTrip() {
        #expect(Gregorian.daysFromCivil(year: 1970, month: 1, day: 1) == 0)
        #expect(Gregorian.daysFromCivil(year: 2000, month: 3, day: 1) == 11_017)
        #expect(LocalDay(year: 2026, month: 11, day: 26).daysSinceEpoch == 20_783)
        for days in stride(from: -200_000, through: 200_000, by: 373) {
            let civil = Gregorian.civilFromDays(days)
            #expect(Gregorian.daysFromCivil(year: civil.year, month: civil.month, day: civil.day) == days)
        }
    }

    @Test func weekdayMatchesTheCalendar() {
        #expect(LocalDay(year: 1970, month: 1, day: 1).weekday == 5)     // Thursday
        #expect(LocalDay(year: 2026, month: 11, day: 26).weekday == 5)   // Thanksgiving, a Thursday
        #expect(LocalDay(year: 2026, month: 11, day: 1).weekday == 1)    // Sunday
        #expect(LocalDay(year: 1969, month: 12, day: 27).weekday == 7)   // Saturday, before the epoch
    }

    @Test func addingDaysCrossesMonthsAndLeapDays() {
        #expect(LocalDay(year: 2024, month: 2, day: 28).adding(days: 1) == LocalDay(year: 2024, month: 2, day: 29))
        #expect(LocalDay(year: 2024, month: 2, day: 28).adding(days: 2) == LocalDay(year: 2024, month: 3, day: 1))
        #expect(LocalDay(year: 2026, month: 12, day: 31).adding(days: 1) == LocalDay(year: 2027, month: 1, day: 1))
        #expect(LocalDay(year: 2026, month: 3, day: 1).adding(days: -1) == LocalDay(year: 2026, month: 2, day: 28))
        #expect(LocalDay(year: 2026, month: 11, day: 26).days(until: LocalDay(year: 2026, month: 12, day: 25)) == 29)
    }

    @Test func monthArithmetic() {
        let day = LocalDay(year: 2026, month: 11, day: 26)
        #expect(day.firstOfMonth == LocalDay(year: 2026, month: 11, day: 1))
        #expect(day.firstOfMonth(adding: 2) == LocalDay(year: 2027, month: 1, day: 1))
        #expect(day.firstOfMonth(adding: -11) == LocalDay(year: 2025, month: 12, day: 1))
        #expect(day.daysInMonth == 30)
        #expect(LocalDay(year: 2024, month: 2, day: 10).daysInMonth == 29)
        #expect(LocalDay(year: 2026, month: 2, day: 10).daysInMonth == 28)
    }

    @Test func parsesAndPrintsISODates() {
        #expect(LocalDay(iso: "2026-11-26") == LocalDay(year: 2026, month: 11, day: 26))
        #expect(LocalDay(year: 2026, month: 3, day: 7).description == "2026-03-07")
        #expect(LocalDay(iso: "2026-1-05") == nil)
        #expect(LocalDay(iso: "2026-13-01") == nil)
        #expect(LocalDay(iso: "tomorrow") == nil)
    }

    @Test func dayDependsOnTheTimeZone() {
        #expect(LocalDay(instant(nov26Orlando - 1), in: newYork) == LocalDay(year: 2026, month: 11, day: 25))
        #expect(LocalDay(instant(nov26Orlando), in: newYork) == LocalDay(year: 2026, month: 11, day: 26))
        #expect(LocalDay(instant(nov26Orlando - 1), in: .gmt) == LocalDay(year: 2026, month: 11, day: 26))
        #expect(LocalDay(year: 2026, month: 11, day: 26).start(in: newYork) == instant(nov26Orlando))
    }

    @Test func ordersAndEncodesAsText() throws {
        #expect(LocalDay(year: 2026, month: 11, day: 26) < LocalDay(year: 2026, month: 12, day: 1))
        #expect(LocalDay(year: 2025, month: 12, day: 31) < LocalDay(year: 2026, month: 1, day: 1))
        let encoded = try JSONEncoder().encode([LocalDay(year: 2026, month: 11, day: 26)])
        #expect(String(decoding: encoded, as: UTF8.self) == "[\"2026-11-26\"]")
        #expect(try JSONDecoder().decode([LocalDay].self, from: encoded) == [LocalDay(year: 2026, month: 11, day: 26)])
    }
}

@Suite struct ISO8601Tests {
    @Test func readsTheFormsTheFeedsSend() {
        #expect(ISO8601.date(from: "2026-11-26T18:50:00-05:00") == instant(nov26UTC + 23 * 3600 + 50 * 60))
        #expect(ISO8601.date(from: "2026-11-26T14:00:00.000Z") == instant(nov26UTC + 14 * 3600))
        #expect(ISO8601.date(from: "2026-11-26T05:30:00+0530") == instant(nov26UTC))
        #expect(ISO8601.date(from: "2026-11-26T09:00:00+09") == instant(nov26UTC))
        let fractional = ISO8601.date(from: "2026-11-26T20:10:19.955Z")
        #expect(abs((fractional?.timeIntervalSince1970 ?? 0) - (nov26UTC + 72_619.955)) < 0.0005)
    }

    @Test func rejectsWhatItCannotPlaceInTime() {
        #expect(ISO8601.date(from: "2026-11-26") == nil)
        #expect(ISO8601.date(from: "2026-11-26T18:50:00") == nil)        // no zone
        #expect(ISO8601.date(from: "2026-13-26T18:50:00Z") == nil)
        #expect(ISO8601.date(from: "2026-11-26T18:50:00.Z") == nil)
        #expect(ISO8601.date(from: "2026-11-26T18:50:00Zjunk") == nil)
        #expect(ISO8601.date(from: "not a timestamp at all") == nil)
        #expect(ISO8601.date(from: "") == nil)
    }
}

@Suite struct HubLogicTests {
    @Test func nightWindowMayWrapPastMidnight() {
        #expect(NightSchedule.contains(minuteOfDay: 1300, start: 1260, end: 390))
        #expect(NightSchedule.contains(minuteOfDay: 100, start: 1260, end: 390))
        #expect(!NightSchedule.contains(minuteOfDay: 720, start: 1260, end: 390))
        #expect(!NightSchedule.contains(minuteOfDay: 390, start: 1260, end: 390))
        #expect(NightSchedule.contains(minuteOfDay: 600, start: 540, end: 660))
        #expect(!NightSchedule.contains(minuteOfDay: 700, start: 540, end: 660))
        #expect(!NightSchedule.contains(minuteOfDay: 600, start: 600, end: 600))
    }

    @Test func nightFollowsTheLocalClock() {
        let afternoon = instant(nov26Orlando + 15 * 3600 + 15 * 60)
        #expect(NightSchedule.minuteOfDay(for: afternoon, in: newYork) == 915)
        #expect(NightSchedule.minuteOfDay(for: instant(nov26Orlando - 60), in: newYork) == 1439)
        let settings = HubModeSettings()
        #expect(!NightSchedule.isNight(at: afternoon, in: newYork, settings: settings))
        #expect(NightSchedule.isNight(at: instant(nov26Orlando + 22 * 3600), in: newYork, settings: settings))
        #expect(NightSchedule.isNight(at: instant(nov26Orlando + 3 * 3600), in: newYork, settings: settings))
        var noDimming = settings
        noDimming.dimAtNight = false
        #expect(!NightSchedule.isNight(at: instant(nov26Orlando + 22 * 3600), in: newYork, settings: noDimming))
    }

    @Test func freshnessAndAgeText() {
        #expect(Freshness(age: 100, refreshInterval: 60) == .fresh)
        #expect(Freshness(age: 300, refreshInterval: 60) == .aging)
        #expect(Freshness(age: 400, refreshInterval: 60) == .stale)
        let now = instant(nov26Orlando)
        #expect(RelativeAge.text(from: now.addingTimeInterval(-30), to: now) == "just now")
        #expect(RelativeAge.text(from: now.addingTimeInterval(-240), to: now) == "4 min ago")
        #expect(RelativeAge.text(from: now.addingTimeInterval(-7200), to: now) == "2 hr ago")
        #expect(RelativeAge.text(from: now.addingTimeInterval(-86_400), to: now) == "1 day ago")
        #expect(RelativeAge.text(from: now.addingTimeInterval(-3 * 86_400), to: now) == "3 days ago")
        #expect(RelativeAge.text(from: now.addingTimeInterval(500), to: now) == "just now")
    }

    @Test func greetingsFollowTheHour() {
        #expect(Greeting.text(hour: 8) == "Good morning")
        #expect(Greeting.text(hour: 13) == "Good afternoon")
        #expect(Greeting.text(hour: 19) == "Good evening")
        #expect(Greeting.text(hour: 23) == "Good night")
        #expect(Greeting.text(hour: 2) == "Good night")
    }

    @Test func tilesFillColumnsInOrderWithExtrasOnTheRight() {
        #expect(BoardLayout.columns(for: ["a", "b", "c"], columnCount: 3) == [["a"], ["b"], ["c"]])
        #expect(BoardLayout.columns(for: ["a", "b", "c"], columnCount: 2) == [["a"], ["b", "c"]])
        #expect(BoardLayout.columns(for: ["a", "b", "c", "d"], columnCount: 3) == [["a"], ["b"], ["c", "d"]])
        #expect(BoardLayout.columns(for: ["a", "b", "c", "d", "e"], columnCount: 3) == [["a"], ["b", "c"], ["d", "e"]])
        #expect(BoardLayout.columns(for: ["a", "b", "c", "d"], columnCount: 2) == [["a", "b"], ["c", "d"]])
        #expect(BoardLayout.columns(for: ["a", "b"], columnCount: 3) == [["a"], ["b"]])
        #expect(BoardLayout.columns(for: ["a", "b", "c"], columnCount: 0) == [["a", "b", "c"]])
        #expect(BoardLayout.columns(for: ["a", "b", "c"], columnCount: 1) == [["a", "b", "c"]])
        #expect(BoardLayout.columns(for: [String](), columnCount: 3).isEmpty)
    }

    @Test func noticesShareRowsWithTheMostUrgentGivenTheMostRoom() {
        // Side by side on an iPad on its side.
        #expect(NoticeRows.rows(count: 0, perRow: 2).isEmpty)
        #expect(NoticeRows.rows(count: 1, perRow: 2) == [0..<1])
        #expect(NoticeRows.rows(count: 2, perRow: 2) == [0..<2])
        #expect(NoticeRows.rows(count: 3, perRow: 2) == [0..<1, 1..<3])
        #expect(NoticeRows.rows(count: 4, perRow: 2) == [0..<2, 2..<4])
        #expect(NoticeRows.rows(count: 5, perRow: 2) == [0..<1, 1..<3, 3..<5])
        // One above another on an upright iPad.
        #expect(NoticeRows.rows(count: 3, perRow: 1) == [0..<1, 1..<2, 2..<3])
        #expect(NoticeRows.rows(count: 2, perRow: 0) == [0..<1, 1..<2])
        // Every notice has a place, whatever the numbers.
        for count in 0...9 {
            for perRow in 1...4 {
                let rows = NoticeRows.rows(count: count, perRow: perRow)
                #expect(rows.flatMap { Array($0) } == Array(0..<count))
                #expect(rows.allSatisfy { !$0.isEmpty && $0.count <= perRow })
            }
        }
    }

    @Test func retriesBackOffAndCap() {
        #expect(RetryDelay.seconds(afterFailures: 0) == 0)
        #expect(RetryDelay.seconds(afterFailures: 1) == 15)
        #expect(RetryDelay.seconds(afterFailures: 3) == 60)
        #expect(RetryDelay.seconds(afterFailures: 10) == 600)
        #expect(RetryDelay.seconds(afterFailures: 500) == 600)
    }

    @Test func whatRarelyChangesIsAskedForRarely() {
        let threeHours: TimeInterval = 3 * 3600
        var pace = RefreshPace()
        #expect(pace.isDue(at: instant(0), every: threeHours))
        pace.answered(at: instant(0))
        #expect(!pace.isDue(at: instant(120), every: threeHours))
        #expect(!pace.isDue(at: instant(threeHours - 1), every: threeHours))
        #expect(pace.isDue(at: instant(threeHours), every: threeHours))
        // The clock was moved back, which puts nothing off for good.
        #expect(pace.isDue(at: instant(-60), every: threeHours))
    }

    @Test func whatKeepsFailingIsAskedForLessAndLess() {
        let threeHours: TimeInterval = 3 * 3600
        var pace = RefreshPace()
        pace.failed(at: instant(0))
        #expect(!pace.isDue(at: instant(14), every: threeHours))
        #expect(pace.isDue(at: instant(15), every: threeHours))
        for _ in 0..<20 { pace.failed(at: instant(0)) }
        // No longer whenever the board refreshes, but still well within the three hours.
        #expect(!pace.isDue(at: instant(120), every: threeHours))
        #expect(pace.isDue(at: instant(600), every: threeHours))
        // It never waits longer than an answer would be good for.
        #expect(pace.isDue(at: instant(60), every: 60))
        pace.answered(at: instant(600))
        #expect(!pace.isDue(at: instant(1300), every: threeHours))
    }
}

@Suite struct FactLineTests {
    /// Where a line may break: at each plain space.
    private func pieces(_ text: String) -> [String] {
        text.split(separator: " ").map(String.init)
    }

    @Test func theLargestTextGetsALineForEachFact() {
        #expect(FactLine.text(["28 mi", "there by 4:47 PM"], isStacked: true) == "28 mi\nthere by 4:47 PM")
        #expect(FactLine.text(["All day"], isStacked: true) == "All day")
        #expect(FactLine.text([], isStacked: true).isEmpty)
    }

    @Test func factsWrapOnlyBetweenOneAndTheNext() {
        let text = FactLine.text(["22 min average wait", "31 min drive", "No rain expected"])
        // Three pieces, each a whole fact, with the dot at the end of the one before.
        #expect(pieces(text).count == 3)
        #expect(pieces(text)[0].hasPrefix("22") && pieces(text)[0].hasSuffix("·"))
        #expect(pieces(text)[1].hasPrefix("31") && pieces(text)[1].hasSuffix("·"))
        #expect(pieces(text)[2].hasPrefix("No") && pieces(text)[2].hasSuffix("expected"))
        // It still reads as the words it was made from.
        #expect(text.replacingOccurrences(of: "\u{00A0}", with: " ") == "22 min average wait  ·  31 min drive  ·  No rain expected")
    }

    @Test func aLongFactMayWrap() {
        let parade = "Mickey's Once Upon a Christmastime Parade 12:00 PM"
        let text = FactLine.text([parade, "Busy day"])
        #expect(text.hasPrefix(parade))
        #expect(pieces(text).last == "Busy\u{00A0}day")
    }

    @Test func oneFactHasNoDotAndNoneIsEmpty() {
        #expect(FactLine.text([]) == "")
        #expect(FactLine.text(["Quiet"]) == "Quiet")
    }
}
