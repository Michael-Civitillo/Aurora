import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)

/// An event that starts `startHour` hours after midnight in Orlando on 26 November 2026.
private func event(_ id: String, startHour: Double, hours: Double, allDay: Bool = false) -> AgendaEvent {
    let start = instant(nov26Orlando + startHour * 3600)
    return AgendaEvent(id: id, title: id, start: start, end: start.addingTimeInterval(hours * 3600), isAllDay: allDay, calendarID: "family")
}

@Suite struct AgendaTests {
    private let events = [
        event("soccer", startHour: 9, hours: 1),
        event("thanksgiving", startHour: 0, hours: 24 - 1.0 / 3600, allDay: true),
        event("road trip", startHour: 22, hours: 28),          // Thursday 10 PM to Saturday 2 AM
        event("movie night", startHour: 20, hours: 4),         // ends exactly at midnight
        event("pancakes", startHour: 32, hours: 1),            // Friday 8 AM
        event("yesterday", startHour: -14, hours: 1),
    ]

    @Test func eventsLandOnEveryDayTheyTouch() {
        let days = Agenda.days(events: events, from: thanksgiving, count: 3, timeZone: newYork)
        #expect(days.map(\.day) == [thanksgiving, thanksgiving.adding(days: 1), thanksgiving.adding(days: 2)])
        #expect(days[0].events.map(\.id) == ["thanksgiving", "soccer", "movie night", "road trip"])
        #expect(days[1].events.map(\.id) == ["road trip", "pancakes"])
        #expect(days[2].events.map(\.id) == ["road trip"])
    }

    @Test func emptyDaysStillAppear() {
        let days = Agenda.days(events: [], from: thanksgiving, count: 2, timeZone: newYork)
        #expect(days.count == 2)
        #expect(days.allSatisfy { $0.events.isEmpty })
        #expect(Agenda.days(events: events, from: thanksgiving, count: 0, timeZone: newYork).isEmpty)
    }

    @Test func anEventEndingAtMidnightStaysOnItsDay() {
        let span = Agenda.daySpan(of: events[3], timeZone: newYork)
        #expect(span.first == thanksgiving)
        #expect(span.last == thanksgiving)
        let trip = Agenda.daySpan(of: events[2], timeZone: newYork)
        #expect(trip.last == thanksgiving.adding(days: 2))
    }

    @Test func theSameEventFallsOnAnotherDayElsewhere() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        // 9 AM in Orlando is 11 PM the same day in Tokyo; 8 PM in Orlando is 10 AM the next day.
        #expect(Agenda.daySpan(of: events[0], timeZone: tokyo).first == thanksgiving)
        #expect(Agenda.daySpan(of: events[3], timeZone: tokyo).first == thanksgiving.adding(days: 1))
    }

    @Test func nextUpPrefersWhatIsHappeningNow() {
        #expect(Agenda.nextUp(in: events, after: instant(nov26Orlando + 9.5 * 3600))?.id == "soccer")
        #expect(Agenda.nextUp(in: events, after: instant(nov26Orlando + 10.5 * 3600))?.id == "movie night")
        #expect(Agenda.nextUp(in: events, after: instant(nov26Orlando + 100 * 3600)) == nil)
    }

    @Test func aBackwardsEventIsStraightened() {
        let start = instant(nov26Orlando)
        let odd = AgendaEvent(id: "odd", title: "Odd", start: start, end: start.addingTimeInterval(-600), calendarID: "c")
        #expect(odd.end == start)
    }
}

@Suite struct MonthGridTests {
    @Test func novemberStartingOnSunday() {
        let grid = MonthGrid(containing: thanksgiving, firstWeekday: 1)
        #expect(grid.month == LocalDay(year: 2026, month: 11, day: 1))
        #expect(grid.weeks.count == 5)
        #expect(grid.weeks.allSatisfy { $0.count == 7 })
        #expect(grid.firstDay == LocalDay(year: 2026, month: 11, day: 1))
        #expect(grid.weeks.last?.last == LocalDay(year: 2026, month: 12, day: 5))
        #expect(grid.isInMonth(thanksgiving))
        #expect(!grid.isInMonth(LocalDay(year: 2026, month: 12, day: 1)))
        #expect(grid.dayCount == 35)
    }

    @Test func novemberStartingOnMonday() {
        let grid = MonthGrid(containing: thanksgiving, firstWeekday: 2)
        #expect(grid.weeks.count == 6)
        #expect(grid.firstDay == LocalDay(year: 2026, month: 10, day: 26))
        #expect(grid.weeks.last?.last == LocalDay(year: 2026, month: 12, day: 6))
        #expect(grid.weeks.allSatisfy { $0.first?.weekday == 2 })
    }

    @Test func aFourWeekFebruary() {
        let grid = MonthGrid(containing: LocalDay(year: 2026, month: 2, day: 14), firstWeekday: 1)
        #expect(grid.weeks.count == 4)
        #expect(grid.weeks.joined().allSatisfy(grid.isInMonth))
    }

    @Test func weeksStartOnTheChosenDay() {
        #expect(MonthGrid.startOfWeek(containing: thanksgiving, firstWeekday: 1) == LocalDay(year: 2026, month: 11, day: 22))
        #expect(MonthGrid.startOfWeek(containing: thanksgiving, firstWeekday: 2) == LocalDay(year: 2026, month: 11, day: 23))
        #expect(MonthGrid.startOfWeek(containing: LocalDay(year: 2026, month: 11, day: 22), firstWeekday: 1) == LocalDay(year: 2026, month: 11, day: 22))
        #expect(MonthGrid.startOfWeek(containing: LocalDay(year: 2026, month: 11, day: 22), firstWeekday: 2) == LocalDay(year: 2026, month: 11, day: 16))
    }

    @Test func weekdayHeadingsRotate() {
        #expect(MonthGrid.weekdayOrder(firstWeekday: 1) == [1, 2, 3, 4, 5, 6, 7])
        #expect(MonthGrid.weekdayOrder(firstWeekday: 2) == [2, 3, 4, 5, 6, 7, 1])
    }
}

@Suite struct FamilyTests {
    @Test func colorsRoundTripThroughHex() {
        #expect(RGBColor(hex: "#FF6B6B")?.hex == "#FF6B6B")
        #expect(RGBColor(hex: "2e86de")?.hex == "#2E86DE")
        #expect(RGBColor(hex: "#000000") == RGBColor(red: 0, green: 0, blue: 0))
        #expect(RGBColor(hex: "#12345") == nil)
        #expect(RGBColor(hex: "#GGGGGG") == nil)
        #expect(RGBColor(red: 2, green: -1, blue: 0.5) == RGBColor(red: 1, green: 0, blue: 0.5))
        #expect(PaletteColor.sunshine.rgb.prefersDarkText)
        #expect(!PaletteColor.ocean.rgb.prefersDarkText)
        #expect(PaletteColor.bubblegum.displayName == "Bubblegum")
    }

    @Test func newMembersGetAnUnusedColor() {
        #expect(FamilyMember.nextColor(for: []) == .coral)
        let mia = FamilyMember(name: "Mia", emoji: "🦄", color: .coral)
        #expect(FamilyMember.nextColor(for: [mia]) == .tangerine)
        let everyone = PaletteColor.allCases.map { FamilyMember(name: $0.rawValue, emoji: "🙂", color: $0) }
        #expect(FamilyMember.nextColor(for: everyone + [mia]) == .tangerine)
    }

    @Test func calendarsBelongToPeople() {
        let mia = FamilyMember(name: "Mia", emoji: "🦄", color: .orchid, calendarIDs: ["school", "dance"])
        let sam = FamilyMember(name: "Sam", emoji: "🚀", color: .ocean, calendarIDs: ["work"])
        #expect([mia, sam].owner(ofCalendar: "dance") == mia)
        #expect([mia, sam].owner(ofCalendar: "work") == sam)
        #expect([mia, sam].owner(ofCalendar: "holidays") == nil)
    }

    @Test func linkingACalendarTakesItFromAnyoneElse() {
        let mia = FamilyMember(name: "Mia", emoji: "🦄", color: .orchid, calendarIDs: ["school", "dance"])
        let sam = FamilyMember(name: "Sam", emoji: "🚀", color: .ocean, calendarIDs: ["work"])
        var family = [mia, sam]

        // A whole account at once: Sam gets three calendars, one of them Mia's until now.
        family.link(calendars: ["dance", "soccer", "work"], to: sam.id)
        #expect(family[0].calendarIDs == ["school"])
        #expect(family[1].calendarIDs == ["work", "dance", "soccer"])
        #expect(family.owner(ofCalendar: "dance") == family[1])

        family.unlink(calendars: ["dance", "school", "nobody's"])
        #expect(family[0].calendarIDs.isEmpty)
        #expect(family[1].calendarIDs == ["work", "soccer"])

        // Linking to someone who is not in the family changes nothing.
        let before = family
        family.link(calendars: ["work"], to: UUID())
        #expect(family == before)
        family.link(calendars: [], to: mia.id)
        #expect(family == before)
    }
}

@Suite struct SettingsTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora-tests-\(UUID().uuidString)")
            .appendingPathComponent("settings.json")
    }

    @Test func aNewHubStartsWithTheOrlandoParks() {
        let settings = HubSettings()
        #expect(settings.parks.parks.count == 7)
        #expect(settings.parks.destinationIDs == [ParkCatalog.waltDisneyWorld.id, ParkCatalog.universalOrlando.id])
        #expect(settings.weather.places == [.orlando])
        #expect(settings.themeID == "aurora")
        #expect(settings.hubMode.keepAwake)
    }

    @Test func settingsSurviveASaveAndLoad() throws {
        let store = SettingsStore(fileURL: temporaryFile())
        #expect(store.load() == HubSettings())

        var settings = HubSettings()
        settings.family = [FamilyMember(name: "Mia", emoji: "🦄", color: .orchid, calendarIDs: ["school"])]
        settings.units = .metric
        settings.timeStyle = .twentyFourHour
        settings.parks.favoriteAttractionIDs = ["ride-1", "ride-2"]
        settings.parks.thresholds.long = 90
        settings.hubMode.nightStartMinute = 20 * 60
        settings.modules = [ModuleSlot(id: "parks"), ModuleSlot(id: "calendar", isEnabled: false)]
        try store.save(settings)

        #expect(store.load() == settings)
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(text.contains("\"units\" : \"metric\""))
    }

    @Test func olderAndOddFilesStillLoad() throws {
        let json = """
        {"units":"metric","somethingFromTheFuture":true,
         "family":[{"name":"Mia","color":"neon"}],
         "hubMode":{"nightDimming":5,"keepAwake":"yes","nightStartMinute":-20},
         "calendar":{"daysOnBoard":400},
         "parks":{"sort":"alphabetical","favoriteAttractionIDs":["a"]}}
        """
        let settings = try JSONDecoder().decode(HubSettings.self, from: Data(json.utf8))
        #expect(settings.units == .metric)
        #expect(settings.themeID == "aurora")
        #expect(settings.family.count == 1)
        #expect(settings.family[0].name == "Mia")
        #expect(settings.family[0].color == .sky)
        #expect(settings.family[0].emoji == "🙂")
        #expect(settings.hubMode.nightDimming == 0.9)
        #expect(settings.hubMode.keepAwake)
        #expect(settings.hubMode.nightStartMinute == 0)
        #expect(settings.calendar.daysOnBoard == 14)
        #expect(settings.parks.sort == .longestWait)
        #expect(settings.parks.favoriteAttractionIDs == ["a"])
        #expect(settings.parks.parks.count == 7)
    }

    @Test func anUnreadableFileIsSetAsideNotOverwritten() throws {
        let store = SettingsStore(fileURL: temporaryFile())
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ this is not json".utf8).write(to: store.fileURL)

        // A look at the settings, as Siri takes, leaves the file for the hub to find.
        #expect(store.load() == HubSettings())
        #expect(FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(try store.read() == SettingsStore.Reading(settings: HubSettings(), wasDamaged: true))
        let aside = store.fileURL.appendingPathExtension("unreadable")
        #expect(FileManager.default.fileExists(atPath: aside.path))
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(try String(contentsOf: aside, encoding: .utf8) == "{ this is not json")
        // It is only found once. After that there is nothing saved, which is no damage.
        #expect(try store.read() == SettingsStore.Reading(settings: HubSettings()))
    }

    @Test func settingsThatCantBeReadForNowAreNotTakenForNone() throws {
        let store = SettingsStore(fileURL: temporaryFile())
        // Nothing saved yet is no trouble.
        #expect(try store.read() == SettingsStore.Reading(settings: HubSettings()))
        #expect(store.isReadable)

        // A folder in the file's place is there and can't be read, much like the file on an
        // iPad that hasn't been unlocked since it restarted.
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try store.read() }
        #expect(!store.isReadable)
        // For a look at them defaults will do, and what is there stays.
        #expect(store.load() == HubSettings())
        #expect(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test func tilesFollowTheModulesInTheApp() {
        var settings = HubSettings()
        settings.modules = [
            ModuleSlot(id: "parks", isEnabled: false),
            ModuleSlot(id: "retired"),
            ModuleSlot(id: "calendar"),
            ModuleSlot(id: "calendar"),
        ]
        settings.reconcileModules(available: ["calendar", "weather", "parks"])
        #expect(settings.modules == [
            ModuleSlot(id: "parks", isEnabled: false),
            ModuleSlot(id: "calendar"),
            ModuleSlot(id: "weather"),
        ])
        #expect(settings.enabledModuleIDs == ["calendar", "weather"])

        var fresh = HubSettings()
        fresh.reconcileModules(available: ["calendar", "weather", "parks"])
        #expect(fresh.enabledModuleIDs == ["calendar", "weather", "parks"])
    }
}
