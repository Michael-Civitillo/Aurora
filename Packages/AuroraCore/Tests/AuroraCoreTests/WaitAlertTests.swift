import Foundation
import Testing
@testable import AuroraCore

private let fourPM = LocalDay(year: 2026, month: 11, day: 26).start(in: newYork).addingTimeInterval(16 * 3600)
private let midnight = LocalDay(year: 2026, month: 11, day: 27).start(in: newYork)

private func ride(_ id: String, _ status: OperatingStatus, wait: Int? = nil, name: String = "Slinky Dog Dash") -> LiveAttraction {
    LiveAttraction(id: id, name: name, kind: .ride, parkID: "studios", status: status, hasStandbyQueue: true, standbyWait: wait)
}

private func alert(_ id: String, _ trigger: WaitAlert.Trigger, name: String = "Slinky Dog Dash", park: String? = "Disney's Hollywood Studios") -> WaitAlert {
    WaitAlert(rideID: id, rideName: name, parkName: park, trigger: trigger, setAt: fourPM.addingTimeInterval(-3600), expires: midnight)
}

@Suite struct WaitAlertTests {
    @Test func aWaitAlertGoesOffWhenTheWaitDropsToIt() {
        let watching = alert("slinky", .waitAtMost(30))
        #expect(!WaitAlerts.isMet(watching, by: ride("slinky", .operating, wait: 45)))
        #expect(WaitAlerts.isMet(watching, by: ride("slinky", .operating, wait: 30)))
        #expect(WaitAlerts.isMet(watching, by: ride("slinky", .operating, wait: 0)))
        // A ride that is down, or posts no wait, has no wait to drop.
        #expect(!WaitAlerts.isMet(watching, by: ride("slinky", .down, wait: 5)))
        #expect(!WaitAlerts.isMet(watching, by: ride("slinky", .operating)))
    }

    @Test func aBackUpAlertGoesOffWhenTheRideRunsAgain() {
        let watching = alert("rise", .backUp, name: "Star Wars: Rise of the Resistance")
        #expect(!WaitAlerts.isMet(watching, by: ride("rise", .down)))
        #expect(!WaitAlerts.isMet(watching, by: ride("rise", .closed)))
        #expect(WaitAlerts.isMet(watching, by: ride("rise", .operating, wait: 55)))
        #expect(WaitAlerts.isMet(watching, by: ride("rise", .operating)))
    }

    @Test func eachAlertGoesOffOnceAndTheRestKeepWaiting() {
        let alerts = [alert("slinky", .waitAtMost(30)), alert("rise", .backUp), alert("tron", .waitAtMost(45)), alert("gone", .backUp)]
        let rides = [ride("slinky", .operating, wait: 25), ride("rise", .down), ride("tron", .operating, wait: 80)]
        let result = WaitAlerts.check(alerts, rides: rides, now: fourPM)
        #expect(result.fired == [FiredWaitAlert(alert: alerts[0], wait: 25, firedAt: fourPM)])
        // A ride missing from the feed, as when its park didn't load, keeps its alert.
        #expect(result.waiting.map(\.rideID) == ["rise", "tron", "gone"])
    }

    @Test func alertsLapseAtTheEndOfTheirDay() {
        let alerts = [alert("slinky", .waitAtMost(30))]
        let result = WaitAlerts.check(alerts, rides: [ride("slinky", .operating, wait: 10)], now: midnight)
        #expect(result.fired.isEmpty)
        #expect(result.waiting.isEmpty)
        #expect(WaitAlerts.check([], rides: [], now: fourPM).fired.isEmpty)
    }

    @Test func theDayEndsAtMidnightOrAtALateClose() {
        #expect(WaitAlerts.expiry(at: fourPM, timeZone: newYork, closing: nil) == midnight)
        #expect(WaitAlerts.expiry(at: fourPM, timeZone: newYork, closing: fourPM.addingTimeInterval(5 * 3600)) == midnight)
        let oneAM = midnight.addingTimeInterval(3600)
        #expect(WaitAlerts.expiry(at: fourPM, timeZone: newYork, closing: oneAM) == oneAM)
    }

    @Test func anAlertSetAfterMidnightEndsWithTheNight() {
        // Half past midnight, in a park that is open until one.
        let halfPast = midnight.addingTimeInterval(1800)
        let oneAM = midnight.addingTimeInterval(3600)
        #expect(WaitAlerts.expiry(at: halfPast, timeZone: newYork, closing: oneAM) == oneAM)
        // One already closed has the day to come for its hours, and an alert for that day.
        let nextMidnight = midnight.addingTimeInterval(86_400)
        #expect(WaitAlerts.expiry(at: halfPast, timeZone: newYork, closing: midnight.addingTimeInterval(22 * 3600)) == nextMidnight)
        #expect(WaitAlerts.expiry(at: halfPast, timeZone: newYork, closing: nil) == nextMidnight)
        // A closing that has passed says nothing about this day.
        #expect(WaitAlerts.expiry(at: oneAM.addingTimeInterval(60), timeZone: newYork, closing: oneAM) == nextMidnight)
    }

    @Test func theWaitsOfferedAreClearlyBelowTheWaitNow() {
        #expect(WaitAlerts.choices(below: 65) == [45, 30, 20])
        #expect(WaitAlerts.choices(below: 120) == [90, 60, 45])
        #expect(WaitAlerts.choices(below: 25) == [20, 15, 10])
        #expect(WaitAlerts.choices(below: 10) == [5])
        #expect(WaitAlerts.choices(below: 8).isEmpty)
        #expect(WaitAlerts.choices(below: 0).isEmpty)
        #expect(WaitAlerts.choices(below: 300) == [120, 90, 60])
    }

    @Test func eachRideOffersWhatItCanWaitFor() {
        let later = fourPM.addingTimeInterval(5 * 3600)
        #expect(WaitAlerts.options(for: ride("slinky", .operating, wait: 65), closes: later, now: fourPM) == [.waitAtMost(45), .waitAtMost(30), .waitAtMost(20)])
        #expect(WaitAlerts.options(for: ride("slinky", .operating, wait: 5), closes: later, now: fourPM).isEmpty)
        #expect(WaitAlerts.options(for: ride("slinky", .operating), closes: later, now: fourPM).isEmpty)
        #expect(WaitAlerts.options(for: ride("slinky", .down), closes: nil, now: fourPM) == [.backUp])
        // A closed ride can wait to open only while its park has hours left today.
        #expect(WaitAlerts.options(for: ride("slinky", .closed), closes: later, now: fourPM) == [.backUp])
        #expect(WaitAlerts.options(for: ride("slinky", .closed), closes: fourPM, now: later).isEmpty)
        #expect(WaitAlerts.options(for: ride("slinky", .closed), closes: nil, now: fourPM).isEmpty)
        #expect(WaitAlerts.options(for: ride("slinky", .refurbishment), closes: later, now: fourPM).isEmpty)
    }

    @Test func aRideHasOneAlertAtATime() {
        let first = alert("slinky", .waitAtMost(30))
        let other = alert("tron", .waitAtMost(45))
        let replaced = alert("slinky", .waitAtMost(20))
        #expect(WaitAlerts.setting(replaced, in: [first, other]) == [other, replaced])
    }

    @Test func alertsSurviveASaveAndLoad() throws {
        let alerts = [alert("slinky", .waitAtMost(30)), alert("rise", .backUp, park: nil)]
        let loaded = try JSONDecoder().decode([WaitAlert].self, from: JSONEncoder().encode(alerts))
        #expect(loaded == alerts)
    }

    @Test func theBoardSaysWhatHappened() {
        let slinky = alert("slinky", .waitAtMost(30))
        #expect(WaitAlerts.headline(FiredWaitAlert(alert: slinky, wait: 25, firedAt: fourPM)) == "Slinky Dog Dash is down to 25 min")
        #expect(WaitAlerts.headline(FiredWaitAlert(alert: slinky, wait: 0, firedAt: fourPM)) == "Slinky Dog Dash has no wait")
        let rise = alert("rise", .backUp, name: "Star Wars: Rise of the Resistance")
        #expect(WaitAlerts.headline(FiredWaitAlert(alert: rise, wait: 55, firedAt: fourPM)) == "Star Wars: Rise of the Resistance is back up")
        #expect(WaitAlerts.describe(.waitAtMost(30)) == "30 min or less")
        #expect(WaitAlerts.describe(.backUp) == "Back up")
    }

    @Test func theNewsStaysOnTheBoardForHalfAnHour() {
        let fired = FiredWaitAlert(alert: alert("slinky", .waitAtMost(30)), wait: 25, firedAt: fourPM)
        #expect(fired.isShown(at: fourPM))
        #expect(fired.isShown(at: fourPM.addingTimeInterval(29 * 60)))
        #expect(!fired.isShown(at: fourPM.addingTimeInterval(30 * 60)))
        #expect(!fired.isShown(at: fourPM.addingTimeInterval(-60)))
    }

    @Test func alertsAreReadAloudOneSentenceEach() {
        let slinky = FiredWaitAlert(alert: alert("slinky", .waitAtMost(30)), wait: 25, firedAt: fourPM)
        let rise = FiredWaitAlert(alert: alert("rise", .backUp, name: "Star Wars: Rise of the Resistance™"), wait: 55, firedAt: fourPM)
        #expect(SpokenAnswers.waitAlerts([slinky]) == "Slinky Dog Dash at Hollywood Studios is down to a 25 minute wait.")
        #expect(SpokenAnswers.waitAlerts([slinky, rise]) == "Slinky Dog Dash at Hollywood Studios is down to a 25 minute wait. Star Wars: Rise of the Resistance at Hollywood Studios is back up, with a 55 minute wait.")
        let noWait = FiredWaitAlert(alert: alert("slinky", .waitAtMost(30), park: nil), wait: 0, firedAt: fourPM)
        #expect(SpokenAnswers.waitAlerts([noWait]) == "Slinky Dog Dash has no wait right now.")
        let running = FiredWaitAlert(alert: alert("rise", .backUp, name: "TRON Lightcycle / Run", park: "Magic Kingdom Park"), wait: nil, firedAt: fourPM)
        #expect(SpokenAnswers.waitAlerts([running]) == "TRON Lightcycle Run at Magic Kingdom is back up and running.")
    }
}
