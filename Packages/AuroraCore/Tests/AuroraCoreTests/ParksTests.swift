import Foundation
import Testing
@testable import AuroraCore

private let magicKingdom = "75ea578a-adc8-4116-a54d-dccb60765ef9"
private let epicUniverse = "12dbb85b-265f-44e6-bccf-f1faa17211fc"
private let islandsOfAdventure = "267615cc-8943-4c2a-ae2c-5da728ca591f"

private func disneyLive() throws -> DestinationLive {
    try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_wdw"), fetchedAt: instant(nov26UTC))
}

private func universalLive() throws -> DestinationLive {
    try ThemeParksWiki.parseLive(Fixture.data("themeparks_live_uor"), fetchedAt: instant(nov26UTC))
}

@Suite struct ThemeParksWikiParsingTests {
    @Test func destinationsListTheOrlandoResorts() throws {
        let destinations = try ThemeParksWiki.parseDestinations(Fixture.data("themeparks_destinations"))
        #expect(destinations.count == 5)
        #expect(destinations.map(\.name) == destinations.map(\.name).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })

        let disney = try #require(destinations.first { $0.id == ParkCatalog.waltDisneyWorld.id })
        #expect(disney.parks.count == 6)
        #expect(disney.parks.contains { $0.id == magicKingdom && $0.name == "Magic Kingdom Park" })

        let universal = try #require(destinations.first { $0.id == ParkCatalog.universalOrlando.id })
        #expect(universal.parks.contains { $0.id == epicUniverse && $0.name == "Universal Epic Universe" })
    }

    @Test func theBuiltInCatalogMatchesTheFeed() throws {
        let destinations = try ThemeParksWiki.parseDestinations(Fixture.data("themeparks_destinations"))
        for expected in ParkCatalog.orlando {
            let found = try #require(destinations.first { $0.id == expected.id })
            for park in expected.parks {
                #expect(found.parks.contains { $0.id == park.id && $0.name == park.name }, "\(park.name) is missing or renamed")
            }
        }
    }

    @Test func liveDataKeepsEveryEntry() throws {
        let live = try disneyLive()
        #expect(live.destinationID == ParkCatalog.waltDisneyWorld.id)
        #expect(live.timeZoneID == "America/New_York")
        #expect(live.attractions.count == 50)
        #expect(live.attractions.filter { $0.kind == .ride }.count == 36)
        #expect(live.attractions.filter { $0.kind == .show }.count == 11)
        #expect(live.attractions.filter { $0.kind == .dining }.count == 3)
        #expect(live.attractions.filter { $0.parkID == nil }.count == 4)
    }

    @Test func aRideCarriesItsWaitReturnTimeAndForecast() throws {
        let teaParty = try #require(try disneyLive().attractions.first { $0.name == "Mad Tea Party" })
        #expect(teaParty.kind == .ride)
        #expect(teaParty.parkID == magicKingdom)
        #expect(teaParty.status == .operating)
        #expect(teaParty.hasStandbyQueue)
        #expect(teaParty.standbyWait == 20)
        #expect(teaParty.currentWait == 20)
        #expect(teaParty.returnTime?.state == .available)
        #expect(teaParty.returnTime?.start == instant(nov26UTC + 22 * 3600 + 50 * 60))   // 5:50 PM in Orlando
        #expect(teaParty.returnTime?.end == instant(nov26UTC + 23 * 3600 + 50 * 60))
        #expect(teaParty.paidReturnTime == nil)
        #expect(teaParty.forecast.count == 15)
        #expect(teaParty.forecast.first == WaitForecastPoint(time: instant(nov26UTC + 13 * 3600), waitMinutes: 10))
        let updated = try #require(teaParty.lastUpdated)
        #expect(abs(updated.timeIntervalSince1970 - (nov26UTC + 72_758.536)) < 0.001)
    }

    @Test func aPaidReturnTimeKeepsItsPrice() throws {
        let rise = try #require(try disneyLive().attractions.first { $0.name == "Star Wars: Rise of the Resistance" })
        #expect(rise.standbyWait == 55)
        #expect(rise.singleRiderWait == nil)
        #expect(rise.paidReturnTime?.state == .finished)
        #expect(rise.paidReturnTime?.priceMinorUnits == 2500)
        #expect(rise.paidReturnTime?.currencyCode == "USD")
        #expect(rise.paidReturnTime?.formattedPrice == "$25.00")
        #expect(rise.paidReturnTime?.start == nil)
    }

    @Test func aRideThatIsDownReportsNoWait() throws {
        let toyStory = try #require(try disneyLive().attractions.first { $0.name == "Toy Story Mania!" })
        #expect(toyStory.status == .down)
        #expect(toyStory.currentWait == nil)
    }

    @Test func universalDataParsesIncludingEpicUniverse() throws {
        let live = try universalLive()
        #expect(live.attractions.count == 74)
        #expect(live.attractions.filter { $0.parkID == epicUniverse }.count == 18)
        let yoshi = try #require(live.attractions.first { $0.name == "Yoshi's Adventure™" })
        #expect(yoshi.standbyWait == 45)
        #expect(yoshi.returnTime?.state == .temporarilyFull)
    }

    @Test func oneMalformedEntryDoesNotSinkTheRest() throws {
        let json = """
        {"id":"d","name":"Somewhere","timezone":"Europe/Paris","liveData":[
          {"name":"No identifier","entityType":"ATTRACTION","status":"OPERATING"},
          {"id":"a","name":" Text wait ","entityType":"ATTRACTION","status":"OPERATING","queue":{"STANDBY":{"waitTime":"25"}}},
          {"id":"b","name":"Decimal wait","entityType":"ATTRACTION","status":"OPERATING","queue":{"STANDBY":{"waitTime":20.6}}},
          {"id":"c","name":"Negative wait","entityType":"ATTRACTION","status":"SOMETHING_NEW","queue":{"STANDBY":{"waitTime":-5}}},
          {"id":"e","name":"Bad dates","entityType":"SHOW","status":"OPERATING","lastUpdated":"yesterday","showtimes":[{"startTime":"soon"},{"startTime":"2026-11-26T15:25:00-05:00","type":"Performance Time"}]},
          "not even an object"
        ]}
        """
        let live = try ThemeParksWiki.parseLive(Data(json.utf8), fetchedAt: instant(0))
        #expect(live.attractions.map(\.id) == ["a", "b", "c", "e"])
        #expect(live.attractions[0].name == "Text wait")
        #expect(live.attractions[0].standbyWait == 25)
        #expect(live.attractions[1].standbyWait == 21)
        #expect(live.attractions[2].standbyWait == nil)
        #expect(live.attractions[2].hasStandbyQueue)
        #expect(live.attractions[2].status == .unknown)
        #expect(live.attractions[3].lastUpdated == nil)
        #expect(live.attractions[3].showtimes == [TimeSpan(start: instant(nov26UTC + 20 * 3600 + 25 * 60), end: nil, label: "Performance Time")])
    }

    @Test func nonsenseIsReportedAsUnreadable() {
        #expect(throws: FeedError.self) {
            try ThemeParksWiki.parseLive(Data("<html>down for maintenance</html>".utf8), fetchedAt: instant(0))
        }
        #expect(throws: FeedError.self) {
            try ThemeParksWiki.parseDestinations(Data("{}".utf8))
        }
    }

    @Test func aDestinationScheduleHasOneEntryPerPark() throws {
        let schedules = try ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_wdw"))
        #expect(schedules.count == 6)
        let kingdom = try #require(schedules.first { $0.id == magicKingdom })
        #expect(kingdom.entries.count == 6)
        #expect(kingdom.timeZoneID == "America/New_York")

        let thanksgiving = LocalDay(year: 2026, month: 11, day: 26)
        let regular = try #require(kingdom.operatingHours(on: thanksgiving))
        #expect(regular.opens == instant(nov26UTC + 13 * 3600))    // 8:00 AM in Orlando
        #expect(regular.closes == instant(nov26UTC + 28 * 3600))   // 11:00 PM
        let extras = kingdom.extras(on: thanksgiving)
        #expect(extras.map(\.label) == ["Early Entry"])
        #expect(extras.first?.kind == .ticketedEvent)

        #expect(kingdom.parkDay(at: instant(nov26UTC + 2 * 3600)) == LocalDay(year: 2026, month: 11, day: 25))
        #expect(kingdom.isOpen(at: instant(nov26UTC + 20 * 3600)))
        #expect(!kingdom.isOpen(at: instant(nov26UTC + 12 * 3600)))   // 7:00 AM, before opening
        #expect(!kingdom.isOpen(at: instant(nov26UTC + 28 * 3600)))   // closing time itself

        let typhoonLagoon = try #require(schedules.first { $0.name.contains("Typhoon Lagoon") })
        #expect(typhoonLagoon.entries.isEmpty)
        #expect(typhoonLagoon.operatingHours(on: thanksgiving) == nil)
    }

    @Test func aSingleParkScheduleParsesToo() throws {
        let schedules = try ThemeParksWiki.parseSchedules(Fixture.data("themeparks_schedule_park"))
        #expect(schedules.map(\.id) == [magicKingdom])
        #expect(schedules.first?.entries.count == 6)
    }
}

@Suite struct ParkBoardTests {
    @Test func longestWaitsComeFirstWithNamesBreakingTies() throws {
        let rows = ParkBoard.rows(from: try universalLive().attractions, filter: ParkBoardFilter(parkID: epicUniverse))
        #expect(rows.count == 13)
        #expect(rows.prefix(5).map(\.name) == [
            "Harry Potter and the Battle at the Ministry™",
            "Mine-Cart Madness™",
            "Hiccup's Wing Gliders",
            "Mario Kart™: Bowser's Challenge",
            "Meet Toothless and Friends",
        ])
        #expect(rows.suffix(2).map(\.name) == ["Bowser Jr. Challenge", "Fyre Drill"])
        let monsters = try #require(rows.firstIndex { $0.name.hasPrefix("Monsters Unchained") })
        let stardust = try #require(rows.firstIndex { $0.name == "Stardust Racers" })
        #expect(monsters < stardust)
    }

    @Test func otherSortOrders() throws {
        let attractions = try universalLive().attractions
        let shortest = ParkBoard.rows(from: attractions, filter: ParkBoardFilter(parkID: epicUniverse, sort: .shortestWait))
        #expect(shortest.first?.name == "Bowser Jr. Challenge")
        #expect(shortest.last?.name == "Mine-Cart Madness™")
        let byName = ParkBoard.rows(from: attractions, filter: ParkBoardFilter(parkID: epicUniverse, sort: .name))
        #expect(byName.map(\.name) == byName.map(\.name).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
    }

    @Test func showsWithWaitsAreOptional() throws {
        let attractions = try universalLive().attractions
        let ridesOnly = ParkBoard.rows(from: attractions, filter: ParkBoardFilter(parkID: epicUniverse, includeShowsWithWaits: false))
        #expect(ridesOnly.count == 12)
        #expect(!ridesOnly.contains { $0.kind == .show })
    }

    @Test func ridesThatAreNotRunningSinkToTheBottom() throws {
        let attractions = try universalLive().attractions
        let rows = ParkBoard.rows(from: attractions, filter: ParkBoardFilter(parkID: islandsOfAdventure))
        let coaster = try #require(rows.firstIndex { $0.name == "Jurassic World VelociCoaster" })
        #expect(rows[coaster].status == .down)
        #expect(rows[..<coaster].allSatisfy { $0.status == .operating })
        #expect(rows[(coaster + 1)...].allSatisfy { $0.status == .closed })
        #expect(rows.contains { $0.name == "Jurassic Park River Adventure" && $0.status == .closed })

        let running = ParkBoard.rows(from: attractions, filter: ParkBoardFilter(parkID: islandsOfAdventure, includeNotOperating: false))
        #expect(running.allSatisfy { $0.status == .operating })
        #expect(running.count < rows.count)
    }

    @Test func walkThroughsAndRestaurantsStayOffTheBoard() throws {
        let attractions = try disneyLive().attractions
        #expect(attractions.contains { $0.kind == .ride && $0.status == .operating && !$0.hasStandbyQueue })
        let rows = ParkBoard.rows(from: attractions)
        #expect(!rows.contains { $0.kind == .dining })
        #expect(!rows.contains { $0.kind == .ride && $0.status == .operating && !$0.hasStandbyQueue })
        #expect(rows.contains { $0.kind == .show && $0.currentWait != nil })
    }

    @Test func favoritesKeepBoardOrder() throws {
        let attractions = try disneyLive().attractions
        let teaParty = try #require(attractions.first { $0.name == "Mad Tea Party" })
        let toyStory = try #require(attractions.first { $0.name == "Toy Story Mania!" })
        let tron = try #require(attractions.first { $0.name == "TRON Lightcycle / Run" })
        let favorites = ParkBoard.favorites(from: attractions, ids: [toyStory.id, teaParty.id, tron.id, "gone-from-the-feed"])
        #expect(favorites.map(\.name) == ["TRON Lightcycle / Run", "Mad Tea Party", "Toy Story Mania!"])
        #expect(ParkBoard.favorites(from: attractions, ids: []).isEmpty)
    }

    @Test func pulseSummarizesAPark() throws {
        let pulse = ParkBoard.pulse(for: magicKingdom, in: try disneyLive().attractions)
        #expect(pulse.ridesReporting == 15)
        #expect(pulse.ridesDown == 1)
        #expect(pulse.averageWait == 43)
        #expect(pulse.longest?.name == "TRON Lightcycle / Run")

        let empty = ParkBoard.pulse(for: "no-such-park", in: try disneyLive().attractions)
        #expect(empty.ridesReporting == 0)
        #expect(empty.averageWait == nil)
        #expect(empty.longest == nil)
    }

    @Test func bandsSplitAtTheThresholds() {
        let bands = WaitBandThresholds()
        #expect(bands.band(forMinutes: 0) == .walkOn)
        #expect(bands.band(forMinutes: 10) == .walkOn)
        #expect(bands.band(forMinutes: 11) == .short)
        #expect(bands.band(forMinutes: 25) == .short)
        #expect(bands.band(forMinutes: 26) == .moderate)
        #expect(bands.band(forMinutes: 45) == .moderate)
        #expect(bands.band(forMinutes: 46) == .long)
        #expect(bands.band(forMinutes: 75) == .long)
        #expect(bands.band(forMinutes: 76) == .extreme)
        #expect(WaitBandThresholds(walkOn: 5, short: 15, moderate: 30, long: 60).band(forMinutes: 20) == .moderate)
    }

    @Test func savedThresholdsAreKeptInOrder() throws {
        let scrambled = try JSONDecoder().decode(WaitBandThresholds.self, from: Data(#"{"walkOn":90,"short":10,"moderate":-4,"long":500}"#.utf8))
        #expect(scrambled == WaitBandThresholds(walkOn: 90, short: 95, moderate: 100, long: 240))
        let partial = try JSONDecoder().decode(WaitBandThresholds.self, from: Data(#"{"long":90}"#.utf8))
        #expect(partial == WaitBandThresholds(walkOn: 10, short: 25, moderate: 45, long: 90))
        #expect(WaitBandThresholds().normalized() == WaitBandThresholds())
        let extreme = WaitBandThresholds(walkOn: 999, short: 0, moderate: 0, long: 0).normalized()
        #expect(extreme == WaitBandThresholds(walkOn: 225, short: 230, moderate: 235, long: 240))
    }
}

/// Answers every request from a closure and remembers what was asked.
final class StubHTTPClient: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var requested: [URL] = []
    private let respond: @Sendable (URL) throws -> HTTPResponse

    init(respond: @escaping @Sendable (URL) throws -> HTTPResponse) {
        self.respond = respond
    }

    var urls: [URL] {
        lock.withLock { requested }
    }

    func get(_ url: URL) async throws -> HTTPResponse {
        lock.withLock { requested.append(url) }
        return try respond(url)
    }
}

@Suite struct ThemeParksWikiClientTests {
    @Test func asksForTheRightResources() async throws {
        let live = try Fixture.data("themeparks_live_uor")
        let schedule = try Fixture.data("themeparks_schedule_wdw")
        let destinations = try Fixture.data("themeparks_destinations")
        let http = StubHTTPClient { url in
            let body = url.lastPathComponent == "live" ? live : url.lastPathComponent == "schedule" ? schedule : destinations
            return HTTPResponse(statusCode: 200, data: body)
        }
        let client = ThemeParksWikiClient(http: http)

        #expect(try await client.live(destinationID: "abc-123").attractions.count == 74)
        #expect(try await client.schedules(destinationID: "abc-123").count == 6)
        #expect(try await client.destinations().count == 5)
        #expect(http.urls.map(\.absoluteString) == [
            "https://api.themeparks.wiki/v1/entity/abc-123/live",
            "https://api.themeparks.wiki/v1/entity/abc-123/schedule",
            "https://api.themeparks.wiki/v1/destinations",
        ])
    }

    @Test func errorStatusesBecomeFeedErrors() async {
        let busy = ThemeParksWikiClient(http: StubHTTPClient { _ in HTTPResponse(statusCode: 429, data: Data()) })
        await #expect(throws: FeedError.rateLimited) { try await busy.live(destinationID: "x") }

        let broken = ThemeParksWikiClient(http: StubHTTPClient { _ in HTTPResponse(statusCode: 503, data: Data()) })
        await #expect(throws: FeedError.server(status: 503)) { try await broken.destinations() }

        let offline = ThemeParksWikiClient(http: StubHTTPClient { _ in throw FeedError.offline("no network") })
        await #expect(throws: FeedError.offline("no network")) { try await offline.schedules(destinationID: "x") }
    }
}
