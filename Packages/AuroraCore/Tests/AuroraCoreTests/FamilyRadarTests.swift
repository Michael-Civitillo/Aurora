import Foundation
import Testing
@testable import AuroraCore

private let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)
private let mia = FamilyMember(name: "Mia", emoji: "🦄", color: .orchid, calendarIDs: ["mia"])
private let sam = FamilyMember(name: "Sam", emoji: "🚀", color: .ocean, calendarIDs: ["sam"])

private func at(_ hours: Double) -> Date {
    instant(nov26Orlando + hours * 3600)
}

private func timed(_ title: String, _ calendar: String, from start: Double, to end: Double) -> AgendaEvent {
    AgendaEvent(id: title, title: title, start: at(start), end: at(end), calendarID: calendar)
}

@Suite struct FamilyDayTests {
    private var events: [AgendaEvent] {
        [
            AgendaEvent(id: "pajamas", title: "Pajama day", start: at(0), end: at(24) - 1, isAllDay: true, calendarID: "mia"),
            timed("Sleepover", "mia", from: -4, to: 10),
            timed("Soccer", "sam", from: 15.5, to: 16.5),
            timed("Piano", "sam", from: 16, to: 16.75),
            timed("Pickup", "sam", from: 16.5, to: 17),
            timed("Late show", "sam", from: 23, to: 25),
            timed("Magic Kingdom day", "family", from: 9, to: 19),
        ]
    }

    private var today: AgendaDay {
        Agenda.days(events: events, from: thanksgiving, count: 1, timeZone: newYork)[0]
    }

    @Test func eachPersonGetsAColumn() {
        let columns = FamilyDay.columns(for: today, family: [mia, sam])
        #expect(columns.map { $0.member?.name ?? "Everyone" } == ["Everyone", "Mia", "Sam"])
        #expect(columns[0].timed.map(\.title) == ["Magic Kingdom day"])
        #expect(columns[1].allDay.map(\.title) == ["Pajama day"])
        #expect(columns[1].timed.map(\.title) == ["Sleepover"])
        #expect(columns[2].timed.map(\.title) == ["Soccer", "Piano", "Pickup", "Late show"])
        #expect(columns[0].id == "everyone")
        #expect(columns[1].id == mia.id.uuidString)
    }

    @Test func theSharedColumnOnlyAppearsWhenNeeded() {
        let quiet = AgendaDay(day: thanksgiving, events: [timed("Soccer", "sam", from: 15.5, to: 16.5)])
        let columns = FamilyDay.columns(for: quiet, family: [mia, sam])
        #expect(columns.map { $0.member?.name ?? "Everyone" } == ["Mia", "Sam"])
        #expect(columns[0].isEmpty)
        // Before anyone sets up the family, everything is in one column.
        #expect(FamilyDay.columns(for: today, family: []).map(\.timed.count) == [6])
    }

    @Test func theCalendarCanShowOnePerson() {
        #expect(events.showing(.all, family: [mia, sam]) == events)
        #expect(events.showing(.member(mia.id), family: [mia, sam]).map(\.title) == ["Pajama day", "Sleepover"])
        #expect(events.showing(.member(sam.id), family: [mia, sam]).map(\.title) == ["Soccer", "Piano", "Pickup", "Late show"])
        #expect(events.showing(.shared, family: [mia, sam]).map(\.title) == ["Magic Kingdom day"])
        // Someone with no calendars linked has nothing to show, and neither does a stranger.
        let zoe = FamilyMember(name: "Zoe", emoji: "🐙", color: .mint)
        #expect(events.showing(.member(zoe.id), family: [mia, sam, zoe]).isEmpty)
        #expect(events.showing(.member(UUID()), family: [mia, sam]).isEmpty)
        // Before anyone links a calendar, every event is shared.
        #expect(events.showing(.shared, family: []).count == events.count)
    }

    @Test func theCalendarCanShowSeveralPeople() {
        // Picking a second person adds them to the first.
        var kids = CalendarFilter.member(mia.id)
        kids.toggle(sam.id)
        #expect(!kids.isAll)
        #expect(events.showing(kids, family: [mia, sam]).map(\.title) == ["Pajama day", "Sleepover", "Soccer", "Piano", "Pickup", "Late show"])
        #expect(FamilyDay.columns(for: today, family: [mia, sam], showing: kids).map { $0.member?.name } == ["Mia", "Sam"])

        // Mia with the shared calendar: its column comes first, as it does for everyone.
        var miaAndShared = CalendarFilter.member(mia.id)
        miaAndShared.includesShared = true
        #expect(events.showing(miaAndShared, family: [mia, sam]).map(\.title) == ["Pajama day", "Sleepover", "Magic Kingdom day"])
        #expect(FamilyDay.columns(for: today, family: [mia, sam], showing: miaAndShared).map { $0.member?.name ?? "Everyone" } == ["Everyone", "Mia"])

        // Letting people go one at a time ends with everyone showing again.
        kids.toggle(mia.id)
        #expect(kids == .member(sam.id))
        kids.toggle(sam.id)
        #expect(kids == .all)
        #expect(kids.isAll)
        #expect(!CalendarFilter.shared.isAll)
    }

    @Test func someoneWhoLeftTheFamilyIsNoLongerPicked() {
        let stranger = UUID()
        #expect(CalendarFilter(members: [mia.id, stranger]).keeping([mia, sam]) == .member(mia.id))
        // With nobody left, everyone's events show rather than none.
        #expect(CalendarFilter.member(stranger).keeping([mia, sam]).isAll)
        #expect(CalendarFilter(members: [stranger], includesShared: true).keeping([mia, sam]) == .shared)
    }

    @Test func aCalendarTwoPeopleClaimShowsForTheFirst() {
        // Linking keeps a calendar with one person, but a file edited by hand may not.
        let twin = FamilyMember(name: "Twin", emoji: "🐼", color: .lime, calendarIDs: ["mia"])
        #expect(events.showing(.member(mia.id), family: [mia, twin]).map(\.title) == ["Pajama day", "Sleepover"])
        #expect(events.showing(.member(twin.id), family: [mia, twin]).isEmpty)
        let columns = FamilyDay.columns(for: today, family: [mia, twin])
        #expect(columns.map { $0.timed.count + $0.allDay.count } == [5, 2, 0])
    }

    @Test func theFamilyViewCanShowOnePersonsColumn() {
        #expect(FamilyDay.columns(for: today, family: [mia, sam], showing: .all) == FamilyDay.columns(for: today, family: [mia, sam]))
        let onlySam = FamilyDay.columns(for: today, family: [mia, sam], showing: .member(sam.id))
        #expect(onlySam.map { $0.member?.name } == ["Sam"])
        #expect(onlySam[0].timed.map(\.title) == ["Soccer", "Piano", "Pickup", "Late show"])
        let shared = FamilyDay.columns(for: today, family: [mia, sam], showing: .shared)
        #expect(shared.map(\.id) == ["everyone"])
        #expect(shared[0].timed.map(\.title) == ["Magic Kingdom day"])

        // A free day still has its column, so it reads as free rather than as missing.
        let quiet = AgendaDay(day: thanksgiving, events: [timed("Soccer", "sam", from: 15.5, to: 16.5)])
        #expect(FamilyDay.columns(for: quiet, family: [mia, sam], showing: .member(mia.id)).map(\.isEmpty) == [true])
        #expect(FamilyDay.columns(for: quiet, family: [mia, sam], showing: .shared).map(\.isEmpty) == [true])
        // Someone removed from the family has no column.
        #expect(FamilyDay.columns(for: today, family: [mia, sam], showing: .member(UUID())).isEmpty)
    }

    @Test func overlappingEventsSitSideBySide() {
        let columns = FamilyDay.columns(for: today, family: [mia, sam])
        let placed = FamilyDay.place(columns[2].timed, on: thanksgiving, timeZone: newYork)
        #expect(placed.map(\.event.title) == ["Soccer", "Piano", "Pickup", "Late show"])
        #expect(placed.map(\.lane) == [0, 1, 0, 0])
        #expect(placed.map(\.laneCount) == [2, 2, 2, 1])
        #expect(placed[0].startHour == 15.5)
        #expect(placed[1].endHour == 16.75)
        // Running past midnight is cut at the end of the day.
        #expect(placed[3].startHour == 23)
        #expect(placed[3].endHour == 24)
    }

    @Test func eventsFromTheDayBeforeStartAtMidnight() {
        let placed = FamilyDay.place([timed("Sleepover", "mia", from: -4, to: 10)], on: thanksgiving, timeZone: newYork)
        #expect(placed.map(\.startHour) == [0])
        #expect(placed.map(\.endHour) == [10])
        let instantEvent = FamilyDay.place([timed("Reminder", "mia", from: 12, to: 12)], on: thanksgiving, timeZone: newYork)
        #expect(instantEvent.map(\.endHour) == [12.25])
        #expect(FamilyDay.place([timed("Tomorrow", "mia", from: 30, to: 31)], on: thanksgiving, timeZone: newYork).isEmpty)
    }

    @Test func theGridStretchesToFitTheDay() {
        #expect(FamilyDay.hourRange(for: []) == 7..<21)
        let usual = FamilyDay.place([timed("Soccer", "sam", from: 15.5, to: 16.5)], on: thanksgiving, timeZone: newYork)
        #expect(FamilyDay.hourRange(for: usual) == 7..<21)
        let early = FamilyDay.place([timed("Flight", "sam", from: 5.75, to: 8), timed("Concert", "sam", from: 20, to: 22.5)], on: thanksgiving, timeZone: newYork)
        #expect(FamilyDay.hourRange(for: early) == 5..<23)
    }
}

@Suite struct RadarTests {
    @Test func framesFromTheLiveFeed() throws {
        let maps = try RainViewer.parseMaps(Fixture.data("rainviewer_maps"))
        #expect(maps.host == "https://tilecache.rainviewer.com")
        #expect(maps.frames.count == 13)
        #expect(maps.frames.first == RadarFrame(time: instant(1_795_777_800), path: "/v2/radar/321e64c83434"))
        #expect(maps.frames.last?.time == instant(1_795_785_000))
        #expect(zip(maps.frames, maps.frames.dropFirst()).allSatisfy { $0.time.addingTimeInterval(600) == $1.time })
        #expect(maps.generated == instant(1_795_785_323))
        #expect(maps.latest(7).count == 7)
        #expect(maps.latest(7).last == maps.frames.last)
        #expect(maps.latest(40).count == 13)
    }

    @Test func tilesStopAtZoomSeven() throws {
        let maps = try RainViewer.parseMaps(Fixture.data("rainviewer_maps"))
        let newest = try #require(maps.frames.last)
        let url = maps.tileURL(for: newest, tile: TileCoordinate(x: 35, y: 53, z: 7), size: 512)
        #expect(url?.absoluteString == "https://tilecache.rainviewer.com/v2/radar/e0598e3f31fe/512/7/35/53/2/1_1.png")
        #expect(maps.tileURL(for: newest, tile: TileCoordinate(x: 8, y: 13, z: 5), size: 300)?.absoluteString
            == "https://tilecache.rainviewer.com/v2/radar/e0598e3f31fe/256/5/8/13/2/1_1.png")
        #expect(maps.tileURL(for: newest, tile: TileCoordinate(x: 70, y: 106, z: 8), size: 256) == nil)
    }

    @Test func closerTilesAreCutFromZoomSeven() {
        // Orlando at zoom 7, and a zoom-9 tile inside it.
        #expect(MapTiles.tile(latitude: 28.5383, longitude: -81.3792, zoom: 7) == TileCoordinate(x: 35, y: 53, z: 7))
        let deep = MapTiles.tile(latitude: 28.5383, longitude: -81.3792, zoom: 9)
        let source = MapTiles.source(for: deep, maxZoom: RadarMaps.maxZoom)
        #expect(source.tile == TileCoordinate(x: 35, y: 53, z: 7))
        #expect(source.cropSize == 0.25)
        #expect(source.cropX == Double(deep.x % 4) * 0.25)
        #expect(source.cropY == Double(deep.y % 4) * 0.25)
        #expect(MapTiles.source(for: TileCoordinate(x: 141, y: 214, z: 9), maxZoom: 7)
            == TileSource(tile: TileCoordinate(x: 35, y: 53, z: 7), cropX: 0.25, cropY: 0.5, cropSize: 0.25))
        #expect(MapTiles.source(for: TileCoordinate(x: 3, y: 5, z: 4), maxZoom: 7) == TileSource(tile: TileCoordinate(x: 3, y: 5, z: 4)))
        // The far edges of the map stay on it.
        #expect(MapTiles.tile(latitude: 89.9, longitude: 180, zoom: 2) == TileCoordinate(x: 3, y: 0, z: 2))
    }

    @Test func aBrokenOrEmptyListIsAnError() {
        #expect(throws: FeedError.self) { try RainViewer.parseMaps(Data("{}".utf8)) }
        #expect(throws: FeedError.self) {
            try RainViewer.parseMaps(Data(#"{"host":"https://tilecache.rainviewer.com","radar":{"past":[]}}"#.utf8))
        }
        // One malformed frame is skipped rather than failing the list.
        let maps = try? RainViewer.parseMaps(Data(#"{"host":"https://h.example","radar":{"past":[{"time":"x"},{"time":600,"path":"/v2/radar/a"}]}}"#.utf8))
        #expect(maps?.frames == [RadarFrame(time: instant(600), path: "/v2/radar/a")])
    }

    @Test func theClientAsksForTheFrameList() async throws {
        let body = try Fixture.data("rainviewer_maps")
        let http = StubHTTPClient { _ in HTTPResponse(statusCode: 200, data: body) }
        let maps = try await RainViewerClient(http: http).maps()
        #expect(maps.frames.count == 13)
        #expect(http.urls.map(\.absoluteString) == ["https://api.rainviewer.com/public/weather-maps.json"])
    }
}

@Suite struct CalendarAndRadarSettingsTests {
    @Test func theCalendarRemembersItsViewAndRadarIsOnByDefault() throws {
        let fresh = HubSettings()
        #expect(fresh.calendar.view == .week)
        #expect(fresh.weather.showsRadar)
        let saved = try JSONDecoder().decode(HubSettings.self, from: Data(#"{"calendar":{"daysOnBoard":5,"view":"family"},"weather":{"showsAlerts":false}}"#.utf8))
        #expect(saved.calendar.view == .family)
        #expect(saved.calendar.daysOnBoard == 5)
        #expect(saved.weather.showsRadar)
        #expect(!saved.weather.showsAlerts)
        let unknown = try JSONDecoder().decode(HubSettings.self, from: Data(#"{"calendar":{"view":"timeline"}}"#.utf8))
        #expect(unknown.calendar.view == .week)
        var changed = HubSettings()
        changed.calendar.view = .agenda
        changed.weather.showsRadar = false
        let roundTrip = try JSONDecoder().decode(HubSettings.self, from: JSONEncoder().encode(changed))
        #expect(roundTrip == changed)
    }
}
