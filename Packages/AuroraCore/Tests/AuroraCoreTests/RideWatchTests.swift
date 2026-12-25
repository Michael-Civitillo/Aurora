import Foundation
import Testing
@testable import AuroraCore

private let fourPM = instant(nov26Orlando + 16 * 3600)
private let midnight = instant(nov26Orlando + 24 * 3600)

private func ride(_ id: String, wait: Int?, status: OperatingStatus = .operating) -> LiveAttraction {
    LiveAttraction(id: id, name: id, kind: .ride, parkID: "studios", status: status, hasStandbyQueue: true, standbyWait: wait)
}

private func alert(_ id: String, atMost minutes: Int = 30, resort: String? = "wdw") -> WaitAlert {
    WaitAlert(
        rideID: id, rideName: id, parkName: "Disney's Hollywood Studios", destinationID: resort,
        trigger: .waitAtMost(minutes), setAt: fourPM.addingTimeInterval(-600), expires: midnight
    )
}

/// Notes the alerts it is told, and says whether the family heard.
private actor Teller {
    private(set) var told: [String] = []
    let hears: Bool

    init(hears: Bool = true) {
        self.hears = hears
    }

    func tell(_ fired: FiredWaitAlert) -> Bool {
        told.append(fired.alert.rideID)
        return hears
    }
}

@Suite struct RideWatchTests {
    private func temporaryFile() -> JSONFile<RideWatch> {
        JSONFile(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora-tests-\(UUID().uuidString)")
            .appendingPathComponent("ride-watch.json"))
    }

    // MARK: Going off

    @Test func anAlertIsDoneOnlyOnceTheFamilyHasHeard() {
        var watch = RideWatch()
        watch.set(alert("slinky"))
        watch.set(alert("tron", atMost: 45))
        let due = watch.due(rides: [ride("slinky", wait: 25), ride("tron", wait: 80)], now: fourPM)
        #expect(due.map(\.alert.rideID) == ["slinky"])
        // Finding it due changes nothing by itself.
        #expect(watch.waiting.count == 2)
        watch.wentOff(due[0])
        #expect(watch.waiting.map(\.rideID) == ["tron"])
        #expect(watch.due(rides: [ride("slinky", wait: 20)], now: fourPM).isEmpty)
        #expect(watch.shown(at: fourPM) == due)
    }

    @Test func aRideHasOneAlertAndItCanBeStopped() {
        var watch = RideWatch()
        watch.set(alert("slinky", atMost: 30))
        watch.set(alert("slinky", atMost: 20))
        #expect(watch.waiting.map(\.trigger) == [.waitAtMost(20)])
        watch.stop(rideID: "slinky")
        #expect(watch.waiting.isEmpty)
    }

    @Test func newsPutAwayLeavesTheBoardAndStaysDone() {
        var watch = RideWatch(waiting: [alert("slinky")])
        let fired = FiredWaitAlert(alert: alert("slinky"), wait: 25, firedAt: fourPM)
        watch.wentOff(fired)
        watch.putAway(fired)
        #expect(watch.shown(at: fourPM).isEmpty)
        #expect(watch.fired == [fired])
    }

    @Test func alertsAreForgottenWithTheirDay() {
        var watch = RideWatch(waiting: [alert("slinky")])
        let fired = FiredWaitAlert(alert: alert("tron"), wait: 25, firedAt: fourPM)
        watch.wentOff(fired)
        watch.tidy(at: fourPM.addingTimeInterval(600))
        #expect(watch.putAwayIDs.isEmpty)
        watch.tidy(at: fourPM.addingTimeInterval(3600))
        // An hour later it is off the board, but still known, so it can't go off again.
        #expect(watch.putAwayIDs == [fired.id])
        #expect(watch.waiting.count == 1)
        #expect(watch.fired.count == 1)
        watch.tidy(at: midnight)
        #expect(watch.waiting.isEmpty)
        #expect(watch.fired.isEmpty)
        #expect(watch.putAwayIDs.isEmpty)
    }

    // MARK: While Aurora isn't on screen

    @Test func theCheckTellsTheFamilyAndWritesItDown() async throws {
        let file = temporaryFile()
        try file.save(RideWatch(waiting: [alert("slinky"), alert("tron", atMost: 10)]))
        let teller = Teller()
        let rides = [ride("slinky", wait: 20), ride("tron", wait: 60)]
        await file.check(rides, now: fourPM) { await teller.tell($0) }
        #expect(await teller.told == ["slinky"])
        #expect(file.load()?.waiting.map(\.rideID) == ["tron"])
        #expect(file.load()?.fired.map(\.alert.rideID) == ["slinky"])
        // The next check has nothing more to say about it.
        await file.check(rides, now: fourPM.addingTimeInterval(900)) { await teller.tell($0) }
        #expect(await teller.told == ["slinky"])
    }

    @Test func anAlertNobodyCouldBeToldKeepsWaiting() async throws {
        let file = temporaryFile()
        try file.save(RideWatch(waiting: [alert("slinky")]))
        let teller = Teller(hears: false)
        await file.check([ride("slinky", wait: 20)], now: fourPM) { await teller.tell($0) }
        #expect(await teller.told == ["slinky"])
        #expect(file.load()?.waiting.map(\.rideID) == ["slinky"])
        #expect(file.load()?.fired.isEmpty == true)
    }

    @Test func theWidgetKeepsQuietWhileTheAppIsWatching() async throws {
        let file = temporaryFile()
        try file.save(RideWatch(waiting: [alert("slinky")], checkedAt: fourPM.addingTimeInterval(-120)))
        let teller = Teller()
        await file.check([ride("slinky", wait: 20)], now: fourPM) { await teller.tell($0) }
        #expect(await teller.told.isEmpty)
        // Five minutes after the app last looked, it has gone, and the widget takes over.
        await file.check([ride("slinky", wait: 20)], now: fourPM.addingTimeInterval(180)) { await teller.tell($0) }
        #expect(await teller.told == ["slinky"])
    }

    @Test func aClockMovedBackDoesNotSilenceTheWidget() {
        #expect(!RideWatch(checkedAt: fourPM.addingTimeInterval(3600)).isWatched(at: fourPM))
        #expect(!RideWatch().isWatched(at: fourPM))
    }

    // MARK: What to fetch

    @Test func onlyTheResortsWithAlertsAreFetched() {
        let watch = RideWatch(waiting: [alert("slinky"), alert("tron"), alert("velocicoaster", resort: "uor")])
        #expect(watch.destinationIDs(followed: ["wdw", "uor", "tokyo"]) == ["wdw", "uor"])
        // An alert whose resort isn't known could be at any of them.
        let unknown = RideWatch(waiting: [alert("mystery", resort: nil)])
        #expect(unknown.destinationIDs(followed: ["wdw", "uor"]) == ["wdw", "uor"])
        #expect(RideWatch().destinationIDs(followed: ["wdw"]).isEmpty)
    }

    // MARK: On disk

    @Test func theWatchSurvivesASaveAndLoad() throws {
        var watch = RideWatch(waiting: [alert("slinky"), alert("tron", resort: nil)], checkedAt: fourPM)
        watch.wentOff(FiredWaitAlert(alert: alert("rise"), wait: nil, firedAt: fourPM))
        let file = temporaryFile()
        try file.save(watch)
        #expect(file.load() == watch)
    }

    @Test func anAlertThatCannotBeReadIsLeftOut() throws {
        let data = try JSONEncoder().encode(RideWatch(waiting: [alert("slinky")]))
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""waiting":["#, with: #""waiting":[{"rideName":"No id"},"#)
        let loaded = try JSONDecoder().decode(RideWatch.self, from: Data(text.utf8))
        #expect(loaded.waiting.map(\.rideID) == ["slinky"])
        #expect(try JSONDecoder().decode(RideWatch.self, from: Data("{}".utf8)) == RideWatch())
    }

    @Test func theNoticeSaysWhereAndWhen() {
        #expect(WaitAlerts.notice(FiredWaitAlert(alert: alert("slinky"), wait: 25, firedAt: fourPM), time: "4:00 PM") == "Hollywood Studios. 25 minute wait as of 4:00 PM.")
        #expect(WaitAlerts.notice(FiredWaitAlert(alert: alert("slinky"), wait: 0, firedAt: fourPM), time: "4:00 PM") == "Hollywood Studios. No wait as of 4:00 PM.")
        var nowhere = alert("slinky")
        nowhere.parkName = nil
        #expect(WaitAlerts.notice(FiredWaitAlert(alert: nowhere, wait: nil, firedAt: fourPM), time: "4:00 PM") == "As of 4:00 PM.")
    }
}

// MARK: - The widget

private func entry(_ id: String, park: String = "Magic Kingdom Park", parkID: String = "mk", resort: String = "wdw") -> RideDirectoryEntry {
    RideDirectoryEntry(id: id, name: id, parkID: parkID, parkName: park, destinationID: resort)
}

private func live(_ resort: String, _ rides: [LiveAttraction], at fetchedAt: Date = fourPM) -> DestinationLive {
    DestinationLive(destinationID: resort, name: resort, timeZoneID: "America/New_York", attractions: rides, fetchedAt: fetchedAt)
}

@Suite struct StarredWaitsTests {
    private let setup = WidgetSetup(rides: [
        entry("tron"), entry("slinky", park: "Disney's Hollywood Studios", parkID: "studios"),
        entry("velocicoaster", park: "Universal Islands of Adventure", parkID: "ioa", resort: "uor"),
    ])

    private func waits(_ setup: WidgetSetup, _ live: [DestinationLive], previous: StarredWaits? = nil, at now: Date = fourPM) -> StarredWaits? {
        StarredWaits.make(setup, live: live, previous: previous, now: now, homeTimeZone: newYork)
    }

    private var bothResorts: [DestinationLive] { bothResorts(at: fourPM) }

    private func bothResorts(at now: Date) -> [DestinationLive] {
        [
            live("wdw", [ride("tron", wait: 90), ride("slinky", wait: 45), ride("not starred", wait: 5)], at: now),
            live("uor", [ride("velocicoaster", wait: 60)], at: now),
        ]
    }

    @Test func onlyStarredRidesShowInTheFamilysOrder() {
        #expect(waits(setup, bothResorts)?.rides.map(\.id) == ["tron", "velocicoaster", "slinky"])
        var shortest = setup
        shortest.sort = .shortestWait
        let found = waits(shortest, bothResorts)
        #expect(found?.rides.map(\.wait) == [45, 60, 90])
        #expect(found?.rides.first?.parkName == "Disney's Hollywood Studios")
        #expect(found?.updatedAt == fourPM)
    }

    @Test func theDaysParkComesFirstOnAParkDay() {
        var visiting = setup
        visiting.parkDay = LocalDay(year: 2026, month: 11, day: 26)
        visiting.parkID = "studios"
        #expect(waits(visiting, bothResorts)?.rides.map(\.id) == ["slinky", "tron", "velocicoaster"])
        // The day after, it is an ordinary day again.
        #expect(waits(visiting, bothResorts(at: midnight), at: midnight)?.rides.map(\.id) == ["tron", "velocicoaster", "slinky"])
    }

    @Test func aRideThatIsDownHasNoWait() {
        let found = waits(setup, [live("wdw", [ride("tron", wait: 90, status: .down), ride("slinky", wait: 45)]), live("uor", [])])
        #expect(found?.rides.map(\.id) == ["slinky", "tron", "velocicoaster"])
        #expect(found?.rides[1].status == .down)
        #expect(found?.rides[1].wait == nil)
        // A starred ride the feed no longer lists has no status, rather than an old wait.
        #expect(found?.rides[2].status == .unknown)
    }

    @Test func aResortOutOfReachKeepsItsWaitsForHalfAnHour() {
        let before = waits(setup, bothResorts)
        func disneyOnly(after seconds: TimeInterval) -> StarredWaits? {
            let now = fourPM.addingTimeInterval(seconds)
            return waits(setup, [bothResorts(at: now)[0]], previous: before, at: now)
        }
        #expect(disneyOnly(after: 900)?.rides.first(where: { $0.id == "velocicoaster" })?.wait == 60)
        #expect(disneyOnly(after: 1800)?.rides.first(where: { $0.id == "velocicoaster" })?.wait == nil)
        // Nothing fetched at all: the last waits stay, with the time they are from.
        #expect(waits(setup, [], previous: before, at: fourPM.addingTimeInterval(7200)) == before)
        #expect(waits(setup, []) == nil)
    }

    @Test func theAppsOldWaitsAreNotNewsToTheWidget() {
        // The phone was opened at 4 PM, hours after it last reached Disney, and still can't.
        let morning = fourPM.addingTimeInterval(-6 * 3600)
        let found = waits(setup, [bothResorts(at: morning)[0], bothResorts[1]])
        #expect(found?.rides.first(where: { $0.id == "velocicoaster" })?.wait == 60)
        #expect(found?.rides.first(where: { $0.id == "tron" })?.wait == nil)
        #expect(found?.rides.first(where: { $0.id == "tron" })?.status == .unknown)
    }

    @Test func ridesStarredOneAfterAnotherAllShow() {
        var one = setup
        one.rides = [entry("tron")]
        let first = waits(one, bothResorts)
        #expect(first?.covers(one) == true)
        // Two more are starred seconds later. The last waits are new, but don't have them.
        #expect(first?.covers(setup) == false)
        #expect(waits(setup, bothResorts)?.covers(setup) == true)
        // One unstarred goes at once, without waiting for new waits.
        #expect(waits(setup, bothResorts)?.covers(one) == true)
        #expect(waits(setup, bothResorts)?.onlyStarred(in: one) == first)
    }

    @Test func theWidgetAsksOftenOnlyWhileRidesRun() {
        #expect(waits(setup, bothResorts)?.nextUpdate(after: fourPM) == fourPM.addingTimeInterval(900))
        let closed = StarredWaits(rides: [StarredWaits.Ride(id: "tron", name: "TRON", parkName: "", status: .closed, wait: nil)], updatedAt: fourPM)
        #expect(closed.nextUpdate(after: fourPM) == fourPM.addingTimeInterval(3600))
        #expect(!closed.isOld(at: fourPM.addingTimeInterval(3599)))
        #expect(closed.isOld(at: fourPM.addingTimeInterval(3600)))
    }

    @Test func eachResortIsFetchedOnce() {
        #expect(setup.destinationIDs == ["wdw", "uor"])
        #expect(WidgetSetup(rides: []).destinationIDs.isEmpty)
    }

    @Test func theSetupSurvivesASaveAndLoad() throws {
        var saved = setup
        saved.sort = .name
        saved.notifiesRideAlerts = false
        saved.parkDay = LocalDay(year: 2026, month: 11, day: 26)
        saved.parkID = "mk"
        #expect(try JSONDecoder().decode(WidgetSetup.self, from: JSONEncoder().encode(saved)) == saved)
        #expect(try JSONDecoder().decode(WidgetSetup.self, from: Data("{}".utf8)) == WidgetSetup(rides: []))
    }
}
