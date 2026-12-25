import Foundation
import Testing
@testable import AuroraCore

private let noon = instant(nov26Orlando + 12 * 3600)
private let midnight = instant(nov26Orlando + 24 * 3600)
private let magicKingdom = ParksSettings.orlandoParks[0]
private let epicUniverse = ParksSettings.orlandoParks[6]
private let disneyland = FollowedPark(id: "disneyland", name: "Disneyland Park", destinationID: "dlr")

/// Two people's identifiers. Of two set up apart who turn out to be one, the first stays.
private let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
private let lastID = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001")!

private func minutes(_ count: Double) -> Date {
    noon.addingTimeInterval(count * 60)
}

private func alert(_ ride: String, atMost wait: Int = 30, setAt: Date = noon) -> WaitAlert {
    WaitAlert(rideID: ride, rideName: ride, parkName: "EPCOT", destinationID: "wdw", trigger: .waitAtMost(wait), setAt: setAt, expires: midnight)
}

/// The one value in iCloud's store, which keeps whatever was written last.
private final class Cloud {
    var data: Data? {
        didSet { before = oldValue }
    }
    /// What it held before that, which is all a device sees until the news reaches it.
    private(set) var before: Data?
}

/// An iPad or iPhone running Aurora, with everything the sharing touches.
private final class Device {
    var sharing: DeviceSharing
    var settings: HubSettings
    var watch = RideWatch()

    init(_ name: String, settings: HubSettings = HubSettings()) {
        sharing = DeviceSharing(device: name)
        self.settings = settings
    }

    /// The family changes something in Settings.
    func change(at now: Date, _ edit: (inout HubSettings) -> Void) {
        let old = settings
        edit(&settings)
        _ = sharing.note(from: old, to: settings, at: now)
    }

    func set(_ alert: WaitAlert, at now: Date) {
        watch.set(alert)
        sharing.note(alert: alert, at: now)
    }

    func stop(_ ride: String, at now: Date) {
        watch.stop(rideID: ride)
        sharing.noteStopped(rideID: ride, at: now)
    }

    /// Looks at iCloud, as when Aurora opens or iCloud says something changed. Returns
    /// whether it wrote anything.
    ///
    /// - Parameter isLate: True when the last write hasn't reached this device, which then
    ///   writes over it.
    @discardableResult
    func sync(_ cloud: Cloud, at now: Date, isLate: Bool = false) -> Bool {
        let outcome = sharing.exchange(stored: isLate ? cloud.before : cloud.data, settings: settings, waiting: watch.waiting, now: now)
        settings = outcome.settings
        watch.takeUp(outcome.alerts, now: now)
        guard let upload = outcome.upload else { return false }
        cloud.data = upload
        return true
    }

    var stars: Set<String> { settings.parks.favoriteAttractionIDs }
    var parks: [String] { settings.parks.parks.map(\.name) }
    var names: [String] { settings.family.map(\.name) }
}

private func family(_ names: String..., color: PaletteColor = .sky) -> HubSettings {
    var settings = HubSettings()
    settings.family = names.map { FamilyMember(name: $0, emoji: "🙂", color: color) }
    return settings
}

@Suite struct DeviceSharingTests {
    // MARK: Setting up once

    @Test func aNewPhoneTakesUpTheFamilysSetup() {
        let cloud = Cloud()
        var setUp = family("Mia", "Dad")
        setUp.parks.favoriteAttractionIDs = ["tron", "slinky"]
        setUp.parks.parks.removeAll { $0.id == epicUniverse.id }
        setUp.themeID = "lagoon"
        let ipad = Device("ipad", settings: setUp)
        let phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        #expect(phone.names == ["Mia", "Dad"])
        #expect(phone.stars == ["tron", "slinky"])
        #expect(phone.parks == ipad.parks)
        #expect(!phone.parks.contains(epicUniverse.name))
        // What isn't shared stays each device's own.
        #expect(phone.settings.themeID == "aurora")
        // The iPad has nothing to learn from it.
        #expect(!ipad.sync(cloud, at: noon))
        #expect(ipad.settings == setUp)
    }

    @Test func aDeviceWithNothingSetUpWritesNothing() {
        let cloud = Cloud()
        let phone = Device("phone")
        #expect(!phone.sync(cloud, at: noon))
        #expect(cloud.data == nil)
        #expect(phone.settings == HubSettings())
    }

    @Test func twoDevicesSetUpApartKeepWhatEitherHad() {
        let cloud = Cloud()
        var one = family("Mia", "Mom")
        one.parks.favoriteAttractionIDs = ["tron"]
        var two = family("Dad")
        two.parks.favoriteAttractionIDs = ["velocicoaster"]
        two.parks.parks = [magicKingdom, disneyland]
        let ipad = Device("ipad", settings: one), phone = Device("phone", settings: two)
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        ipad.sync(cloud, at: noon)
        #expect(Set(ipad.names) == ["Mia", "Mom", "Dad"])
        #expect(ipad.stars == ["tron", "velocicoaster"])
        // The iPad never touched the parks it started with, so the phone's choice counts.
        #expect(ipad.parks == [magicKingdom.name, disneyland.name])
        #expect(ipad.names == phone.names)
        #expect(ipad.parks == phone.parks)
    }

    // MARK: The same person on two devices

    @Test func someoneOnBothDevicesIsOnePerson() throws {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mia", "Mom", color: .orchid))
        let phone = Device("phone", settings: family("mom ", "Dad", color: .coral))
        ipad.settings.family[1].calendarIDs = ["ipad-calendar"]
        ipad.settings.family[1].photoID = UUID()
        ipad.settings.emergency.healthNotes = [HealthNote(memberID: ipad.settings.family[1].id, allergies: "Penicillin")]
        phone.settings.family[0].calendarIDs = ["phone-calendar"]
        phone.settings.emergency.healthNotes = [HealthNote(memberID: phone.settings.family[0].id, allergies: "Bees")]
        let photo = ipad.settings.family[1].photoID

        for _ in 0..<3 {
            ipad.sync(cloud, at: noon)
            phone.sync(cloud, at: noon)
        }
        #expect(ipad.names.count == 3)
        #expect(ipad.settings.family.map(\.id) == phone.settings.family.map(\.id))
        let onPad = try #require(ipad.settings.family.first { $0.name.lowercased().hasPrefix("mom") })
        let onPhone = try #require(phone.settings.family.first { $0.id == onPad.id })
        // Whichever identifier won, what each device knew about her came along.
        #expect(onPad.calendarIDs == ["ipad-calendar"])
        #expect(onPad.photoID == photo)
        #expect(onPhone.calendarIDs == ["phone-calendar"])
        #expect(ipad.settings.emergency.healthNote(for: onPad.id)?.allergies == "Penicillin")
        #expect(phone.settings.emergency.healthNote(for: onPhone.id)?.allergies == "Bees")
    }

    @Test func twoGrandmasOnOneDeviceStayTwo() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Grandma", "Grandma"))
        let phone = Device("phone", settings: family("Grandma"))
        for _ in 0..<3 {
            ipad.sync(cloud, at: noon)
            phone.sync(cloud, at: noon)
        }
        // There is no telling which one the phone's is, so nobody is lost.
        #expect(ipad.names.count == 3)
        #expect(ipad.settings.family.map(\.id) == phone.settings.family.map(\.id))
    }

    @Test func aSecondGrandmaAddedOnThePhoneIsHerOwnPerson() throws {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Grandma", "Mia")), phone = Device("phone")
        ipad.settings.family[0].calendarIDs = ["grandma"]
        ipad.settings.emergency.healthNotes = [HealthNote(memberID: ipad.settings.family[0].id, allergies: "Bees")]
        let first = ipad.settings.family[0].id
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        phone.change(at: minutes(1)) { $0.family.append(FamilyMember(name: "Grandma", emoji: "🌷", color: .mint)) }
        phone.sync(cloud, at: minutes(1))
        ipad.sync(cloud, at: minutes(1))
        #expect(ipad.names == ["Grandma", "Mia", "Grandma"])
        #expect(phone.names == ipad.names)
        // The first is still who she was, with everything the iPad knows about her.
        #expect(ipad.settings.family[0].id == first)
        #expect(ipad.settings.family[0].calendarIDs == ["grandma"])
        #expect(ipad.settings.family[2].calendarIDs.isEmpty)
        #expect(ipad.settings.emergency.healthNote(for: first)?.allergies == "Bees")
        // Changing either of them leaves both.
        phone.change(at: minutes(2)) { $0.family[0].color = .coral }
        phone.sync(cloud, at: minutes(2))
        ipad.sync(cloud, at: minutes(2))
        #expect(ipad.names.count == 3)
        #expect(ipad.settings.family[0].color == .coral)
    }

    @Test func oneOfTwoGrandmasRecoloredElsewhereLeavesBoth() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Grandma", "Grandma")), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        phone.change(at: minutes(1)) { $0.family[1].color = .coral }
        phone.sync(cloud, at: minutes(1))
        ipad.sync(cloud, at: minutes(1))
        #expect(ipad.names == ["Grandma", "Grandma"])
        #expect(ipad.settings.family.map(\.color) == [.sky, .coral])
        #expect(phone.settings.family.map(\.id) == ipad.settings.family.map(\.id))
    }

    @Test func aNameHalfTypedIsNobodyElse() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Sam", "Mia")), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        phone.change(at: minutes(1)) { $0.family.append(FamilyMember(name: "", emoji: "🙂", color: .mint)) }
        // On the way to "Samantha", the typing pauses for long enough to be shared.
        phone.change(at: minutes(1)) { $0.family[2].name = "Sam" }
        phone.sync(cloud, at: minutes(2))
        ipad.sync(cloud, at: minutes(2))
        #expect(ipad.names == ["Sam", "Mia", "Sam"])
        phone.change(at: minutes(3)) { $0.family[2].name = "Samantha" }
        phone.sync(cloud, at: minutes(3))
        ipad.sync(cloud, at: minutes(3))
        #expect(ipad.names == ["Sam", "Mia", "Samantha"])
        #expect(phone.names == ipad.names)
    }

    /// Whichever device's identifier it is that stays.
    @Test(arguments: [true, false]) func someoneRenamedBeforeTheOtherDeviceLooksIsStillTheSame(iPadsStays: Bool) {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mom")), phone = Device("phone", settings: family("Mom"))
        ipad.settings.family[0].id = iPadsStays ? firstID : lastID
        phone.settings.family[0].id = iPadsStays ? lastID : firstID
        ipad.settings.family[0].calendarIDs = ["ipad-calendar"]
        ipad.settings.emergency.healthNotes = [HealthNote(memberID: ipad.settings.family[0].id, allergies: "Penicillin")]
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        // On the phone the two are one by now, and she is renamed before the iPad hears of it.
        phone.change(at: minutes(1)) { $0.family[0].name = "Jess" }
        phone.sync(cloud, at: minutes(1))
        ipad.sync(cloud, at: minutes(2))
        #expect(ipad.names == ["Jess"])
        #expect(ipad.settings.family[0].id == firstID)
        #expect(ipad.settings.family[0].calendarIDs == ["ipad-calendar"])
        #expect(ipad.settings.emergency.healthNote(for: firstID)?.allergies == "Penicillin")
    }

    @Test func whoStaysTakesOverWhatTheOtherHadHere() {
        // Two devices found their Moms to be one, while a third was showing both.
        let cloud = Cloud()
        let phone = Device("phone", settings: family("Mom")), tablet = Device("tablet", settings: family("Mom"))
        phone.settings.family[0].id = firstID
        tablet.settings.family[0].id = lastID
        phone.sync(cloud, at: noon)
        tablet.sync(cloud, at: noon)
        let photo = UUID()
        var settings = HubSettings()
        settings.family = [
            FamilyMember(id: firstID, name: "Mom", emoji: "🙂", color: .sky, calendarIDs: ["one"]),
            FamilyMember(id: lastID, name: "Mom", emoji: "🙂", photoID: photo, color: .sky, calendarIDs: ["two"]),
        ]
        settings.emergency.healthNotes = [HealthNote(memberID: lastID, allergies: "Penicillin")]
        let found = tablet.sharing.setup.applied(to: settings)
        #expect(found.family.map(\.id) == [firstID])
        #expect(found.family.first?.calendarIDs == ["one", "two"])
        #expect(found.family.first?.photoID == photo)
        #expect(found.emergency.healthNote(for: firstID)?.allergies == "Penicillin")
    }

    @Test func twoHealthNotesAboutOnePersonAreBothKept() {
        // As above, but here both entries had something a sitter must know.
        let cloud = Cloud()
        let phone = Device("phone", settings: family("Sam")), tablet = Device("tablet", settings: family("Sam"))
        phone.settings.family[0].id = firstID
        tablet.settings.family[0].id = lastID
        phone.sync(cloud, at: noon)
        tablet.sync(cloud, at: noon)
        var settings = HubSettings()
        settings.family = [
            FamilyMember(id: firstID, name: "Sam", emoji: "🚀", color: .ocean),
            FamilyMember(id: lastID, name: "Sam", emoji: "🚀", color: .ocean),
        ]
        settings.emergency.healthNotes = [
            HealthNote(memberID: firstID, allergies: "Peanuts"),
            HealthNote(memberID: lastID, allergies: "Bees", medications: "Asthma inhaler"),
        ]
        let found = tablet.sharing.setup.applied(to: settings)
        #expect(found.family.map(\.id) == [firstID])
        #expect(found.emergency.healthNotes == [HealthNote(memberID: firstID, allergies: "Peanuts\nBees", medications: "Asthma inhaler")])
        #expect(found.emergency.healthSummary(for: found.family).entries.count == 1)
        // Looking again changes nothing more.
        #expect(tablet.sharing.setup.applied(to: found) == found)
    }

    @Test func someoneIsSharedOnceTheyHaveAName() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mia")), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        let new = FamilyMember(name: "", emoji: "🙂", color: .mint)
        ipad.change(at: minutes(1)) { $0.family.append(new) }
        ipad.sync(cloud, at: minutes(1))
        phone.sync(cloud, at: minutes(1))
        #expect(ipad.names == ["Mia", ""])
        #expect(phone.names == ["Mia"])
        ipad.change(at: minutes(2)) { $0.family[1].name = "Sam" }
        ipad.sync(cloud, at: minutes(2))
        phone.sync(cloud, at: minutes(2))
        #expect(phone.names == ["Mia", "Sam"])
        // Typing the name again, by way of nothing at all, doesn't take them off the phone.
        phone.settings.family[1].calendarIDs = ["phone-calendar"]
        ipad.change(at: minutes(3)) { $0.family[1].name = "" }
        ipad.sync(cloud, at: minutes(3))
        phone.sync(cloud, at: minutes(3))
        ipad.change(at: minutes(4)) { $0.family[1].name = "Samuel" }
        ipad.sync(cloud, at: minutes(4))
        phone.sync(cloud, at: minutes(4))
        #expect(phone.names == ["Mia", "Samuel"])
        #expect(phone.settings.family[1].calendarIDs == ["phone-calendar"])
    }

    // MARK: Changes

    @Test func changesGoBothWays() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mia", "Sam")), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        phone.change(at: minutes(1)) { settings in
            settings.parks.favoriteAttractionIDs.insert("tron")
            settings.family[0].color = .grape
            settings.parks.parks.append(disneyland)
            settings.parks.parks.removeAll { $0.id == magicKingdom.id }
        }
        ipad.change(at: minutes(2)) { settings in
            settings.parks.favoriteAttractionIDs.insert("slinky")
            // No passes for Epic Universe. That it is off the iPad's board is the iPad's own.
            settings.parks.tonight = TonightSettings(showsOnBoard: false, leftOutParkIDs: [epicUniverse.id])
        }
        phone.sync(cloud, at: minutes(3))
        ipad.sync(cloud, at: minutes(3))
        phone.sync(cloud, at: minutes(3))
        for device in [ipad, phone] {
            #expect(device.stars == ["tron", "slinky"])
            #expect(device.settings.parks.tonight.leftOutParkIDs == [epicUniverse.id])
            #expect(device.settings.family[0].color == .grape)
            #expect(device.parks.last == "Disneyland Park")
            #expect(!device.parks.contains(magicKingdom.name))
        }
        #expect(phone.settings.parks.tonight.showsOnBoard)
        #expect(!ipad.settings.parks.tonight.showsOnBoard)
    }

    @Test func whatIsRemovedStaysRemoved() {
        let cloud = Cloud()
        var setUp = family("Mia", "Sam")
        setUp.parks.favoriteAttractionIDs = ["tron", "slinky"]
        let ipad = Device("ipad", settings: setUp), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        ipad.change(at: minutes(1)) { settings in
            settings.parks.favoriteAttractionIDs.remove("tron")
            settings.family.removeLast()
        }
        ipad.sync(cloud, at: minutes(1))
        // The phone, which still had both, doesn't bring them back.
        phone.sync(cloud, at: minutes(5))
        ipad.sync(cloud, at: minutes(5))
        #expect(phone.stars == ["slinky"])
        #expect(phone.names == ["Mia"])
        #expect(ipad.names == ["Mia"])
        // Starred again, it is back everywhere.
        phone.change(at: minutes(6)) { $0.parks.favoriteAttractionIDs.insert("tron") }
        phone.sync(cloud, at: minutes(6))
        ipad.sync(cloud, at: minutes(6))
        #expect(ipad.stars == ["tron", "slinky"])
    }

    @Test func theLaterOfTwoChangesWins() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mia")), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        phone.change(at: minutes(2)) { $0.family[0].name = "Mimi" }
        ipad.change(at: minutes(1)) { $0.family[0].name = "Amelia" }
        // Even when the earlier change reaches iCloud last.
        phone.sync(cloud, at: minutes(3))
        ipad.sync(cloud, at: minutes(4))
        phone.sync(cloud, at: minutes(5))
        #expect(ipad.names == ["Mimi"])
        #expect(phone.names == ["Mimi"])
    }

    @Test func aChangeCountsOverOneFromAClockThatRanAhead() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mia")), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        // The iPad's clock was a year fast when it made this change.
        ipad.change(at: noon.addingTimeInterval(365 * 86_400)) { $0.family[0].name = "Amelia" }
        ipad.sync(cloud, at: minutes(1))
        phone.sync(cloud, at: minutes(1))
        #expect(phone.names == ["Amelia"])
        phone.change(at: minutes(2)) { $0.family[0].name = "Mimi" }
        phone.sync(cloud, at: minutes(2))
        ipad.sync(cloud, at: minutes(2))
        #expect(ipad.names == ["Mimi"])
    }

    @Test func aDeviceThatLostItsSettingsDoesNotEmptyTheOthers() {
        let cloud = Cloud()
        var setUp = family("Mia", "Sam")
        setUp.parks.favoriteAttractionIDs = ["tron"]
        let ipad = Device("ipad", settings: setUp), phone = Device("phone")
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        // The iPad's settings file can't be read, so it starts over with none.
        ipad.settings = HubSettings()
        ipad.sync(cloud, at: minutes(1))
        phone.sync(cloud, at: minutes(1))
        #expect(phone.names == ["Mia", "Sam"])
        #expect(phone.stars == ["tron"])
        #expect(ipad.names == ["Mia", "Sam"])
        #expect(ipad.stars == ["tron"])
    }

    @Test func parksKeepTheOrderTheyWereGivenLast() {
        let cloud = Cloud()
        let ipad = Device("ipad"), phone = Device("phone")
        ipad.change(at: noon) { $0.parks.parks.swapAt(0, 6) }
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        #expect(phone.parks.first == epicUniverse.name)
        #expect(phone.settings.parks.parks == ipad.settings.parks.parks)
        #expect(phone.settings.parks.parks.count == 7)
    }

    // MARK: Ride alerts

    @Test func anAlertSetOnTheIPadGoesOffOnThePhoneToo() {
        let cloud = Cloud()
        let ipad = Device("ipad"), phone = Device("phone")
        ipad.set(alert("tron"), at: noon)
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        #expect(phone.watch.waiting == [alert("tron")])

        // It goes off on the iPad at home, which must not silence the phone at the park.
        ipad.watch.wentOff(FiredWaitAlert(alert: alert("tron"), wait: 25, firedAt: minutes(5)))
        ipad.sync(cloud, at: minutes(5))
        phone.sync(cloud, at: minutes(5))
        #expect(ipad.watch.waiting.isEmpty)
        #expect(phone.watch.waiting.count == 1)

        // Set again on the phone, it is a new alert, for both.
        phone.set(alert("tron", atMost: 15, setAt: minutes(10)), at: minutes(10))
        phone.sync(cloud, at: minutes(10))
        ipad.sync(cloud, at: minutes(10))
        #expect(ipad.watch.waiting.map(\.trigger) == [.waitAtMost(15)])
    }

    @Test func anAlertStoppedByAPersonStopsEverywhere() {
        let cloud = Cloud()
        let ipad = Device("ipad"), phone = Device("phone")
        ipad.set(alert("tron"), at: noon)
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        phone.stop("tron", at: minutes(1))
        phone.sync(cloud, at: minutes(1))
        ipad.sync(cloud, at: minutes(1))
        #expect(ipad.watch.waiting.isEmpty)
        #expect(phone.watch.waiting.isEmpty)
    }

    @Test func alertsEndWithTheirDayAndAreForgottenByAll() {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mia")), phone = Device("phone")
        ipad.set(alert("tron"), at: noon)
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        let nextDay = midnight.addingTimeInterval(3600)
        ipad.sync(cloud, at: nextDay)
        #expect(ipad.watch.waiting.isEmpty)
        // Two days on, every device lets go of it, and none writes it back.
        let later = midnight.addingTimeInterval(2 * 86_400)
        ipad.sync(cloud, at: later)
        phone.sync(cloud, at: later)
        #expect(ipad.sharing.setup.alerts.isEmpty)
        #expect(!ipad.sync(cloud, at: later))
        #expect(!phone.sync(cloud, at: later))
    }

    @Test func anAlertAlreadyWaitingIsSharedOnJoining() {
        let cloud = Cloud()
        let ipad = Device("ipad"), phone = Device("phone")
        ipad.watch.set(alert("tron"))
        ipad.sync(cloud, at: noon)
        phone.sync(cloud, at: noon)
        #expect(ipad.watch.waiting.count == 1)
        #expect(phone.watch.waiting.count == 1)
    }

    // MARK: The store

    @Test func aCopyFromANewerAuroraIsLeftAlone() {
        let cloud = Cloud()
        cloud.data = Data(#"{"version":99,"setup":{}}"#.utf8)
        let phone = Device("phone", settings: family("Mia"))
        let outcome = phone.sharing.exchange(stored: cloud.data, settings: phone.settings, waiting: [alert("tron")], now: noon)
        #expect(outcome.needsUpdate)
        #expect(outcome.upload == nil)
        #expect(outcome.settings == phone.settings)
        #expect(outcome.alerts == [alert("tron")])
        #expect(DeviceSharing.decode(Data("not shared".utf8)) == nil)
    }

    @Test func whatCannotBeReadIsNeverWrittenOver() throws {
        let cloud = Cloud()
        let ipad = Device("ipad", settings: family("Mia"))
        ipad.settings.parks.favoriteAttractionIDs = ["tron"]
        ipad.sync(cloud, at: noon)
        let phone = Device("phone")
        phone.sync(cloud, at: noon)

        // The iPad is updated, and Mia gets a color only the new version has.
        let text = String(decoding: try #require(cloud.data), as: UTF8.self)
        let newer = Data(text.replacingOccurrences(of: #""color":"sky""#, with: #""color":"a color from the future""#).utf8)
        cloud.data = newer
        phone.change(at: minutes(1)) { $0.parks.favoriteAttractionIDs.insert("slinky") }
        let outcome = phone.sharing.exchange(stored: cloud.data, settings: phone.settings, waiting: [], now: minutes(1))
        // Writing without her would only have the iPad put her back, and so on for ever.
        #expect(outcome.needsUpdate)
        #expect(outcome.upload == nil)
        #expect(!phone.sync(cloud, at: minutes(1)))
        #expect(cloud.data == newer)
        // The phone keeps Mia as it knew her, and takes up the rest.
        #expect(phone.names == ["Mia"])
        #expect(phone.stars == ["tron", "slinky"])

        // A phone that never knew her does without until it is updated, and then she is the
        // Mia it had all along.
        let other = Device("other phone", settings: family("Mia"))
        other.settings.family[0].calendarIDs = ["school"]
        other.sync(cloud, at: minutes(2))
        #expect(other.stars == ["tron"])
        #expect(other.names == ["Mia"])
        cloud.data = Data(text.utf8)
        other.sync(cloud, at: minutes(3))
        #expect(other.names == ["Mia"])
        #expect(other.settings.family[0].calendarIDs == ["school"])
    }

    @Test func theSharedCopySurvivesTheStore() throws {
        let ipad = Device("ipad", settings: family("Mia", "Sam"))
        ipad.settings.parks.parks.append(disneyland)
        ipad.set(alert("tron"), at: noon)
        let cloud = Cloud()
        ipad.sync(cloud, at: noon)
        ipad.change(at: minutes(1.2345)) { $0.family.removeLast() }
        ipad.sync(cloud, at: minutes(2))
        let data = try #require(cloud.data)
        #expect(DeviceSharing.decode(data) == ipad.sharing.setup)
        #expect(data.count < 10_000)
        #expect(!SettingsBackups.isBackupKey(DeviceSharing.storeKey))
        #expect(DeviceSharing.storeKey.utf8.count <= 64)
    }

    // MARK: However it happens

    /// Three devices change things and look at iCloud in every order, sometimes before the
    /// last write has reached them. Once each has seen what the others did, they must agree,
    /// and then keep quiet. People one device has had side by side must stay two people.
    @Test(arguments: 0..<40) func devicesAlwaysEndUpTheSame(seed: UInt64) {
        var dice = SplitMix(seed: seed)
        let cloud = Cloud()
        let devices = [
            Device("ipad", settings: family("Mia", "Mom")),
            Device("phone", settings: seed.isMultiple(of: 2) ? family("Mom", "Dad") : HubSettings()),
            Device("other phone", settings: seed.isMultiple(of: 3) ? family("mia") : HubSettings()),
        ]
        let rides = ["tron", "slinky", "rise", "velocicoaster"]
        let someNames = ["Mom", "mom ", "Mia", "Dad"]
        var twoPeople = Set<[String]>()
        func setApart(_ person: FamilyMember, from others: [FamilyMember]) {
            for other in others where other.id != person.id {
                twoPeople.insert([person.id.uuidString, other.id.uuidString])
                twoPeople.insert([other.id.uuidString, person.id.uuidString])
            }
        }
        for device in devices {
            for person in device.settings.family { setApart(person, from: device.settings.family) }
        }
        var now = noon
        for _ in 0..<60 {
            now += Double(dice.roll(90))
            let device = devices[dice.roll(3)]
            let ride = rides[dice.roll(rides.count)]
            switch dice.roll(13) {
            case 0: device.change(at: now) { $0.parks.favoriteAttractionIDs.formSymmetricDifference([ride]) }
            case 1: device.change(at: now) { settings in
                if let index = settings.parks.parks.indices.randomElement(using: &dice) { settings.parks.parks.remove(at: index) }
            }
            case 2: device.change(at: now) { settings in
                if !settings.parks.parks.contains(disneyland) { settings.parks.parks.insert(disneyland, at: 0) }
            }
            case 3: device.change(at: now) { settings in
                if let index = settings.family.indices.randomElement(using: &dice) { settings.family[index].color = PaletteColor.allCases[dice.roll(10)] }
            }
            case 4:
                let new = FamilyMember(name: someNames[dice.roll(4)], emoji: "🙂", color: .lime)
                setApart(new, from: device.settings.family)
                device.change(at: now) { $0.family.append(new) }
            case 5: device.change(at: now) { settings in
                if settings.family.count > 1 { settings.family.removeFirst() }
            }
            case 6: device.set(alert(ride, setAt: now), at: now)
            case 7: device.stop(ride, at: now)
            case 8: device.change(at: now) { $0.parks.tonight.leftOutParkIDs.formSymmetricDifference([magicKingdom.id]) }
            case 9: device.change(at: now) { settings in
                if let index = settings.family.indices.randomElement(using: &dice) { settings.family[index].name = someNames[dice.roll(4)] }
            }
            case 10: device.sync(cloud, at: now, isLate: true)
            default: device.sync(cloud, at: now)
            }
        }
        for _ in 0..<4 {
            devices.forEach { $0.sync(cloud, at: now) }
        }
        for id in devices[0].sharing.setup.people.keys {
            if let became = devices[0].sharing.setup.successor(of: id) {
                #expect(!twoPeople.contains([id, became]))
            }
        }
        for device in devices.dropFirst() {
            #expect(device.sharing.setup == devices[0].sharing.setup)
            #expect(device.stars == devices[0].stars)
            #expect(device.settings.parks.tonight == devices[0].settings.parks.tonight)
            #expect(device.settings.parks.parks == devices[0].settings.parks.parks)
            #expect(device.settings.family.map(\.id) == devices[0].settings.family.map(\.id))
            #expect(device.names == devices[0].names)
            #expect(device.watch.waiting == devices[0].watch.waiting)
        }
        // With nothing new to say, nobody writes, or the devices would wake each other for ever.
        for device in devices {
            let settled = device.sync(cloud, at: now)
            #expect(!settled)
        }
    }

    @Test func puttingCopiesTogetherIsTheSameEitherWay() {
        let one = Device("ipad", settings: family("Mia", "Mom")), two = Device("phone", settings: family("Mom", "Dad"))
        one.settings.parks.parks.removeLast()
        two.settings.parks.parks.append(disneyland)
        let cloud = Cloud()
        one.sync(cloud, at: noon)
        cloud.data = nil
        two.sync(cloud, at: noon)
        let (a, b) = (one.sharing.setup, two.sharing.setup)
        #expect(a.merged(with: b) == b.merged(with: a))
        let both = a.merged(with: b)
        #expect(both.merged(with: a) == both)
        #expect(both.merged(with: both) == both)
    }

    // MARK: Settings

    @Test func aFamilyThatKeptOutOfICloudStaysOut() throws {
        func backup(_ json: String) throws -> BackupSettings {
            try JSONDecoder().decode(HubSettings.self, from: Data(#"{"backup":\#(json)}"#.utf8)).backup
        }
        #expect(try backup("{}") == BackupSettings(savesToICloud: true, sharesWithDevices: true))
        #expect(try backup(#"{"savesToICloud":false}"#) == BackupSettings(savesToICloud: false, sharesWithDevices: false))
        #expect(try backup(#"{"savesToICloud":false,"sharesWithDevices":true}"#).sharesWithDevices)
        #expect(!BackupSettings(savesToICloud: false).sharesWithDevices)
    }
}

/// Random numbers that come out the same every time, so a failure can be found again.
private struct SplitMix: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func roll(_ sides: Int) -> Int {
        Int(next() % UInt64(sides))
    }
}
