import Foundation
import Testing
@testable import AuroraCore

/// A feed that knows where two parks are, and counts how often it is asked.
private actor PlacesFeed: ParksProvider {
    var asked: [String] = []
    var failing = false

    func setFailing(_ value: Bool) {
        failing = value
    }

    func destinations() async throws -> [ParkDestination] { [] }
    func live(destinationID: String) async throws -> DestinationLive { throw FeedError.unreadable("Not in this test.") }
    func schedules(destinationID: String) async throws -> [ParkSchedule] { [] }

    func location(ofPark id: String) async throws -> ParkLocation {
        asked.append(id)
        guard !failing, id != "nowhere" else { throw FeedError.unreadable("The park has no location.") }
        return ParkLocation(id: id, name: "Park \(id)", latitude: 28.4, longitude: -81.5, timeZoneID: "America/New_York")
    }
}

@Suite struct ParkLocationCacheTests {
    private func temporaryFile() -> JSONFile<[ParkLocation]> {
        JSONFile(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("aurora-tests-\(UUID().uuidString)")
            .appendingPathComponent("park-locations.json"))
    }

    @Test func eachParkIsAskedAboutOnceAndKept() async throws {
        let feed = PlacesFeed()
        let file = temporaryFile()
        let cache = ParkLocationCache(provider: feed, file: file)
        let first = await cache.locations(of: ["mk", "epcot"])
        #expect(first.map(\.id) == ["mk", "epcot"])
        _ = await cache.locations(of: ["epcot", "mk"])
        _ = try await cache.location(of: "mk")
        #expect(await feed.asked == ["mk", "epcot"])
        #expect(file.load()?.map(\.id) == ["epcot", "mk"])

        // After a restart, the places come from the file.
        let later = ParkLocationCache(provider: feed, file: file)
        #expect(await later.locations(of: ["mk"]).first?.name == "Park mk")
        #expect(await feed.asked == ["mk", "epcot"])
    }

    @Test func aParkTheFeedCantPlaceIsAskedAboutAgainAnHourLater() async {
        let feed = PlacesFeed()
        let cache = ParkLocationCache(provider: feed, file: nil)
        let now = Date()
        #expect(await cache.locations(of: ["nowhere", "mk"], now: now).map(\.id) == ["mk"])
        _ = await cache.locations(of: ["nowhere"], now: now.addingTimeInterval(600))
        #expect(await feed.asked == ["nowhere", "mk"])
        _ = await cache.locations(of: ["nowhere"], now: now.addingTimeInterval(3700))
        #expect(await feed.asked == ["nowhere", "mk", "nowhere"])
    }

    @Test func askingDirectlyReportsTheFailure() async {
        let feed = PlacesFeed()
        await feed.setFailing(true)
        let cache = ParkLocationCache(provider: feed, file: nil)
        await #expect(throws: FeedError.self) {
            try await cache.location(of: "mk")
        }
    }
}
