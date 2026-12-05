import Foundation
import Testing
@testable import AuroraCore

private func drive(_ parkID: String = "mk", minutes: Double, meters: Double = 30_000) -> DriveEstimate {
    DriveEstimate(parkID: parkID, seconds: minutes * 60, meters: meters, fetchedAt: instant(nov26Orlando))
}

@Suite struct TrafficTests {
    @Test func levelsAllowForShortDrives() {
        // A 20-minute drive: slow from 24 minutes, heavy from 30.
        #expect(TrafficLevel.of(seconds: 23 * 60, usual: 20 * 60) == .clear)
        #expect(TrafficLevel.of(seconds: 24 * 60, usual: 20 * 60) == .slow)
        #expect(TrafficLevel.of(seconds: 30 * 60, usual: 20 * 60) == .heavy)
        // A 60-minute drive needs 15% (9 min) and 40% (24 min).
        #expect(TrafficLevel.of(seconds: 68 * 60, usual: 60 * 60) == .clear)
        #expect(TrafficLevel.of(seconds: 69 * 60, usual: 60 * 60) == .slow)
        #expect(TrafficLevel.of(seconds: 84 * 60, usual: 60 * 60) == .heavy)
        // Nothing to compare with yet.
        #expect(TrafficLevel.of(seconds: 90 * 60, usual: nil) == .clear)
    }

    @Test func theUsualDriveIsTheQuickestSeenFromHome() {
        let home = DriveBaseline.key(latitude: 28.59994, longitude: -81.33921)
        #expect(home == "28.600,-81.339")
        #expect(DriveBaseline.key(latitude: 28.59996, longitude: -81.33918) == home)
        var baseline = DriveBaseline()
        baseline.record(drive(minutes: 31), homeKey: home)
        baseline.record(drive(minutes: 26), homeKey: home)
        baseline.record(drive(minutes: 40), homeKey: home)
        baseline.record(drive("epic", minutes: 18), homeKey: home)
        #expect(baseline.usual(for: "mk", homeKey: home) == 26 * 60.0)
        #expect(baseline.usual(for: "epic", homeKey: home) == 18 * 60.0)
        #expect(baseline.usual(for: "epcot", homeKey: home) == nil)
        // Moving house starts over.
        let newHome = DriveBaseline.key(latitude: 28.3772, longitude: -81.5707)
        #expect(baseline.usual(for: "mk", homeKey: newHome) == nil)
        baseline.record(drive(minutes: 9), homeKey: newHome)
        #expect(baseline.usual(for: "mk", homeKey: newHome) == 9 * 60.0)
        #expect(baseline.usual(for: "epic", homeKey: newHome) == nil)
        #expect(baseline.usual(for: "mk", homeKey: home) == nil)
    }

    @Test func baselinesSurviveASave() throws {
        var baseline = DriveBaseline()
        baseline.record(drive(minutes: 26), homeKey: "a")
        let data = try JSONEncoder().encode(baseline)
        #expect(try JSONDecoder().decode(DriveBaseline.self, from: data) == baseline)
    }

    @Test func driveTimesInWords() {
        #expect(DriveText.duration(24 * 60 + 20) == "24 min")
        #expect(DriveText.duration(10) == "1 min")
        #expect(DriveText.duration(65 * 60) == "1 hr 5 min")
        #expect(DriveText.duration(120 * 60) == "2 hr")
        #expect(DriveText.spokenLength(24 * 60) == "24 minute")
        #expect(DriveText.spokenLength(65 * 60) == "1 hour 5 minute")
        #expect(DriveText.spokenLength(60 * 60) == "1 hour")
        #expect(DriveText.delay(seconds: 35 * 60, usual: 26 * 60) == "9 min slower than usual")
        #expect(DriveText.delay(seconds: 27 * 60, usual: 26 * 60) == nil)
        #expect(DriveText.delay(seconds: 27 * 60, usual: nil) == nil)
        #expect(DriveText.distance(29_000, in: .us) == "18 mi")
        #expect(DriveText.distance(29_000, in: .metric) == "29 km")
        // A short drive keeps a decimal rather than showing as none.
        #expect(DriveText.distance(643.7, in: .us) == "0.4 mi")
        #expect(DriveText.distance(400, in: .metric) == "0.4 km")
        #expect(DriveText.distance(6_300, in: .metric) == "6.3 km")
        #expect(DriveText.distance(15, in: .metric) == "0.1 km")
        #expect(DriveText.distance(9_960, in: .metric) == "10 km")
        #expect(drive(minutes: 0.2).minutes == 1)
        #expect(drive(minutes: 24.4).minutes == 24)
    }

    @Test func siriSaysHowLongTheDriveIs() {
        #expect(SpokenAnswers.drive(parkName: "Magic Kingdom Park", seconds: 35 * 60, usual: 26 * 60)
            == "The drive to Magic Kingdom takes about 35 minutes right now, 9 minutes longer than usual.")
        #expect(SpokenAnswers.drive(parkName: "Universal Epic Universe", seconds: 18 * 60, usual: 17 * 60)
            == "The drive to Epic Universe takes about 18 minutes right now.")
        #expect(SpokenAnswers.drive(parkName: "EPCOT", seconds: 40, usual: nil)
            == "The drive to EPCOT takes about a minute right now.")
    }

    @Test func siriSaysWhenTheDriveIsMeasuredFromHome() {
        #expect(SpokenAnswers.drive(parkName: "Magic Kingdom Park", seconds: 35 * 60, usual: 26 * 60, fromHome: true)
            == "From home, the drive to Magic Kingdom takes about 35 minutes right now, 9 minutes longer than usual.")
        #expect(SpokenAnswers.drive(parkName: "EPCOT", seconds: 24 * 60, usual: nil, fromHome: true)
            == "From home, the drive to EPCOT takes about 24 minutes right now.")
    }

    @Test func aParkDayMentionsTheDrive() {
        var plan = Briefing.ParkPlan(parkName: "Magic Kingdom Park", timeZone: newYork, drive: 24 * 60)
        #expect(SpokenAnswers.parkPlan(plan) == "It's Magic Kingdom day! There are no hours posted yet. It's about a 24 minute drive right now.")
        plan.isTomorrow = true
        #expect(SpokenAnswers.parkPlan(plan) == "Tomorrow is Magic Kingdom day! There are no hours posted yet.")
    }

    @Test func trafficSettingsDefaultsAndOldFiles() throws {
        #expect(HubSettings().traffic.usesDeviceLocation)
        #expect(HubSettings().traffic.home == nil)
        let old = try JSONDecoder().decode(HubSettings.self, from: Data(#"{"units":"metric"}"#.utf8))
        #expect(old.traffic == TrafficSettings())
        var typed = HubSettings()
        typed.traffic = TrafficSettings(usesDeviceLocation: false, home: Place(name: "Home", latitude: 28.6, longitude: -81.34))
        #expect(try JSONDecoder().decode(HubSettings.self, from: JSONEncoder().encode(typed)) == typed)
    }
}
