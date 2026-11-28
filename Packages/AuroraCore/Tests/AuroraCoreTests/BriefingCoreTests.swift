import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)
private let anchorage = TimeZone(identifier: "America/Anchorage")!
private let denver = TimeZone(identifier: "America/Denver")!

/// A timed event, in hours from midnight in Orlando on Thanksgiving.
private func timed(_ title: String, from start: Double, to end: Double) -> AgendaEvent {
    AgendaEvent(id: title, title: title, start: instant(nov26Orlando + start * 3600), end: instant(nov26Orlando + end * 3600), calendarID: "family")
}

@Suite struct BriefingCoreTests {
    private let sevenFifteen = instant(nov26Orlando + 7.25 * 3600)

    private func alertSentence(_ alert: WeatherAlert, now: Date, timeZone: TimeZone) -> String {
        SpokenAnswers.briefing(Briefing(now: now, timeZone: timeZone, alert: alert, alertTimeZone: timeZone))
    }

    @Test func aBriefingWithoutTheCalendarSaysNothingAboutIt() {
        let briefing = Briefing(now: sevenFifteen, timeZone: newYork, weather: Briefing.Weather(placeName: "Orlando", currentC: 20, condition: .partlyCloudy))
        let text = SpokenAnswers.briefing(briefing)
        #expect(text == "Good morning! It's Thursday, November 26. In Orlando it's 68 degrees and partly cloudy.")
        #expect(!text.contains("calendar"))
    }

    @Test func alertsSayTheDayWhenItIsNotToday() throws {
        let alerts = try NWSAlerts.parse(Fixture.data("nws_alerts"))
        let storm = try #require(alerts.first { $0.event == "Winter Storm Warning" })
        // Thursday 11 AM in Anchorage; the warning ends Friday at 10 PM.
        #expect(alertSentence(storm, now: instant(nov26UTC + 20 * 3600), timeZone: anchorage)
            .contains("There's a Winter Storm Warning until tomorrow at 10 PM."))
        // Friday 8 AM, the day it ends.
        #expect(alertSentence(storm, now: instant(nov26UTC + 41 * 3600), timeZone: anchorage)
            .contains("There's a Winter Storm Warning until 10 PM."))

        let wind = try #require(alerts.first { $0.event == "Wind Advisory" })
        // Thursday 4 PM in Denver; the advisory starts Saturday at 2 AM.
        #expect(alertSentence(wind, now: instant(nov26UTC + 23 * 3600), timeZone: denver)
            .contains("There's a Wind Advisory starting Saturday at 2 AM."))
        // Friday 6 PM.
        #expect(alertSentence(wind, now: instant(nov26UTC + 49 * 3600), timeZone: denver)
            .contains("There's a Wind Advisory starting tomorrow at 2 AM."))
    }

    @Test func alertsEndingAtMidnightOrNextWeek() {
        let flood = { (hours: Double) in
            WeatherAlert(id: "f", event: "Flood Warning", severity: .severe,
                         onset: instant(nov26Orlando), ends: instant(nov26Orlando + hours * 3600))
        }
        #expect(alertSentence(flood(24), now: sevenFifteen, timeZone: newYork).contains("There's a Flood Warning until midnight."))
        #expect(alertSentence(flood(48), now: sevenFifteen, timeZone: newYork).contains("There's a Flood Warning until tomorrow at midnight."))
        #expect(alertSentence(flood(9 * 24 + 5), now: sevenFifteen, timeZone: newYork)
            .contains("There's a Flood Warning until Saturday, December 5 at 5 AM."))
    }

    @Test func alertsTakeAnBeforeAVowel() {
        let heat = WeatherAlert(id: "h", event: "Extreme Heat Warning", severity: .extreme,
                                onset: sevenFifteen.addingTimeInterval(-3600), ends: instant(nov26Orlando + 20 * 3600))
        #expect(alertSentence(heat, now: sevenFifteen, timeZone: newYork).contains("There's an Extreme Heat Warning until 8 PM."))
        let ice = WeatherAlert(id: "i", event: "Ice Storm Warning", severity: .severe, isUntilFurtherNotice: true)
        #expect(alertSentence(ice, now: sevenFifteen, timeZone: newYork).contains("There's an Ice Storm Warning in effect."))
        let air = WeatherAlert(id: "a", event: "Air Quality Alert", severity: .moderate, onset: instant(nov26Orlando + 12 * 3600))
        #expect(alertSentence(air, now: sevenFifteen, timeZone: newYork).contains("There's an Air Quality Alert starting at noon."))
        let wind = WeatherAlert(id: "w", event: "High Wind Warning", severity: .severe)
        #expect(alertSentence(wind, now: sevenFifteen, timeZone: newYork).contains("There's a High Wind Warning in effect."))
    }

    @Test func eventsThatBeganEarlierAreReadAsUnderWay() {
        let events = [
            timed("Conference", from: -48 + 9, to: 72 + 17),
            timed("Sleepover", from: -5, to: 10),
            timed("Night shift", from: -4, to: 24),
            timed("Grandma visiting", from: -12, to: 34),
            timed("Breakfast", from: 7, to: 8),
        ]
        let today = Agenda.days(events: events, from: thanksgiving, count: 1, timeZone: newYork)[0].events
        #expect(SpokenAnswers.eventsSentence(today, now: sevenFifteen, timeZone: newYork)
            == "On the calendar: Conference until Sunday, Grandma visiting until tomorrow, Sleepover until 10 AM, Night shift until midnight and Breakfast at 7 AM.")
    }

    @Test func aParkClosedForAWeekSaysTheDate() {
        let reopening = { (days: Int) in
            let day = thanksgiving.adding(days: days)
            let start = day.start(in: newYork)
            let schedule = ParkSchedule(id: "bb", name: "Disney's Blizzard Beach Water Park", timeZoneID: "America/New_York", entries: [
                ParkHours(day: day, kind: .operating, opens: start.addingTimeInterval(10 * 3600), closes: start.addingTimeInterval(17 * 3600)),
            ])
            return SpokenAnswers.parkHours(parkName: schedule.name, schedule: schedule, now: instant(nov26Orlando + 12 * 3600))
        }
        let closed = "Disney's Blizzard Beach Water Park isn't open today."
        #expect(reopening(1) == "\(closed) Tomorrow it's open from 10 AM to 5 PM.")
        #expect(reopening(6) == "\(closed) On Wednesday it's open from 10 AM to 5 PM.")
        #expect(reopening(7) == "\(closed) On Thursday, December 3 it's open from 10 AM to 5 PM.")
        #expect(reopening(9) == "\(closed) On Saturday, December 5 it's open from 10 AM to 5 PM.")
    }

    @Test func rainAndSnowAreSaidAsNouns() {
        let weather = { (current: Double?, condition: WeatherCondition, high: Double?) in
            SpokenAnswers.weatherSentence(Briefing.Weather(placeName: "Orlando", currentC: current, condition: condition, highC: high), units: .us)
        }
        #expect(weather(22, .thunderstorm, 27.2) == "In Orlando it's 72 degrees with thunderstorms, and a high of 81.")
        #expect(weather(nil, .showers, 27.2) == "In Orlando, expect showers, with a high of 81.")
        #expect(weather(-0.3, .snow, nil) == "In Orlando it's 31 degrees with snow.")
        #expect(weather(22, .thunderstormWithHail, nil) == "In Orlando it's 72 degrees with thunderstorms and hail.")
        #expect(weather(nil, .fog, nil) == "In Orlando it's foggy.")
        #expect(weather(20, .partlyCloudy, 26) == "In Orlando it's 68 degrees and partly cloudy, with a high of 79.")
    }
}
