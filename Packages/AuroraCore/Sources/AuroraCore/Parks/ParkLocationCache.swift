import Foundation

/// Where each park is, for its own weather on a park day and for finding the photos taken
/// there. Parks don't move, so the feed is asked about each one once and the answer is
/// kept on disk.
public actor ParkLocationCache {
    /// After the feed couldn't place a park, how long to wait before asking again.
    public static let retryAfter: TimeInterval = 3600

    private let provider: any ParksProvider
    private let file: JSONFile<[ParkLocation]>?
    /// Places by park identifier, read from the file the first time they are wanted.
    private var known: [String: ParkLocation]?
    /// Questions to the feed under way, so two callers asking at once share one.
    private var asking: [String: Task<ParkLocation, any Error>] = [:]
    private var failedAt: [String: Date] = [:]

    /// - Parameter file: Where the places are kept. Nil keeps them in memory only.
    public init(provider: any ParksProvider, file: JSONFile<[ParkLocation]>?) {
        self.provider = provider
        self.file = file
    }

    /// Where a park is: from what is kept, or else from the feed.
    public func location(of parkID: String) async throws -> ParkLocation {
        if let place = places()[parkID] { return place }
        if let question = asking[parkID] { return try await question.value }
        let provider = self.provider
        let question = Task { try await provider.location(ofPark: parkID) }
        asking[parkID] = question
        defer { asking[parkID] = nil }
        do {
            let found = try await question.value
            // Kept under the identifier it was asked for, whatever the feed calls it.
            let place = ParkLocation(id: parkID, name: found.name, latitude: found.latitude, longitude: found.longitude, timeZoneID: found.timeZoneID)
            remember(place)
            return place
        } catch {
            failedAt[parkID] = Date()
            throw error
        }
    }

    /// The places of the parks that are known or can be found, in the order asked for.
    /// A park the feed couldn't place lately is left out without asking again.
    public func locations(of parkIDs: [String], now: Date = Date()) async -> [ParkLocation] {
        var found: [ParkLocation] = []
        for id in parkIDs {
            if let place = places()[id] {
                found.append(place)
                continue
            }
            // A failure dated after now, as when the clock was moved back, doesn't hold.
            if let failed = failedAt[id], failed <= now, now.timeIntervalSince(failed) < Self.retryAfter { continue }
            if let place = try? await location(of: id) {
                found.append(place)
            }
        }
        return found
    }

    private func places() -> [String: ParkLocation] {
        if let known { return known }
        let saved = file?.load() ?? []
        let places = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        known = places
        return places
    }

    private func remember(_ place: ParkLocation) {
        var places = places()
        places[place.id] = place
        known = places
        try? file?.save(places.values.sorted { $0.id < $1.id })
    }
}
