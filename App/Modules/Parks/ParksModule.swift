import AppIntents
import AuroraCore
import Observation
import SwiftUI

/// Live ride waits and park hours.
@MainActor
final class ParksModule: HubModule {
    let id = "parks"
    let title = "Parks"
    let symbol = "ticket.fill"
    let tint = PaletteColor.grape

    private let store: ParksStore

    init(hub: HubModel) {
        store = ParksStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(ParksTile(store: store)) }
    func detail() -> AnyView { AnyView(ParksDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(ParksSettingsView(store: store)) }
    func start() { store.start() }
    func stop() { store.stop() }
}

/// Holds the latest park data and keeps it fresh.
@MainActor
@Observable
final class ParksStore {
    /// Live data by destination identifier.
    private(set) var live: [String: DestinationLive] = [:]
    /// Published hours by park identifier.
    private(set) var schedules: [String: ParkSchedule] = [:]
    private(set) var updatedAt: Date?
    private(set) var problem: String?
    /// Every destination the feed covers, loaded when the park picker opens.
    private(set) var destinations: [ParkDestination] = []
    private(set) var destinationsProblem: String?

    private unowned let hub: HubModel
    private let provider: any ParksProvider
    private let loop = RefreshLoop()
    @ObservationIgnored private var schedulesLoadedAt: Date?

    /// The feed caches for a minute and waits change every few minutes, so two minutes is plenty.
    static let refreshInterval: TimeInterval = 120

    init(hub: HubModel, provider: any ParksProvider = ThemeParksWikiClient()) {
        self.hub = hub
        self.provider = provider
    }

    var followedParks: [FollowedPark] {
        hub.settings.parks.parks
    }

    /// Attractions across every followed destination.
    var attractions: [LiveAttraction] {
        hub.settings.parks.destinationIDs.flatMap { live[$0]?.attractions ?? [] }
    }

    var favorites: [LiveAttraction] {
        ParkBoard.favorites(from: attractions, ids: hub.settings.parks.favoriteAttractionIDs, sort: hub.settings.parks.sort)
    }

    func rows(for parkID: String) -> [LiveAttraction] {
        let settings = hub.settings.parks
        return ParkBoard.rows(
            from: attractions,
            filter: ParkBoardFilter(parkID: parkID, includeShowsWithWaits: settings.includeShowsWithWaits, sort: settings.sort)
        )
    }

    func pulse(for parkID: String) -> ParkPulse {
        ParkBoard.pulse(for: parkID, in: attractions)
    }

    func parkName(for attraction: LiveAttraction) -> String? {
        followedParks.first { $0.id == attraction.parkID }?.name
    }

    /// The latest data for one attraction.
    func attraction(id: String) -> LiveAttraction? {
        attractions.first { $0.id == id }
    }

    /// The park's own time zone, so "8 PM" means 8 PM at the park.
    func timeZone(for attraction: LiveAttraction) -> TimeZone {
        if let parkID = attraction.parkID, let schedule = schedules[parkID] {
            return schedule.timeZone
        }
        return live.values.first { $0.attractions.contains { $0.id == attraction.id } }?.timeZone ?? .current
    }

    /// When the attraction's park closes today, if its hours are known.
    func closing(for attraction: LiveAttraction, at now: Date = Date()) -> Date? {
        guard let parkID = attraction.parkID, let schedule = schedules[parkID] else { return nil }
        return schedule.operatingHours(on: schedule.parkDay(at: now))?.closes
    }

    /// A better time to ride later today, when waiting would save real time.
    func suggestion(for attraction: LiveAttraction, at now: Date = Date()) -> WaitForecastPoint? {
        RideForecast.suggestion(for: attraction, now: now, closing: closing(for: attraction, at: now))
    }

    func isFavorite(_ attraction: LiveAttraction) -> Bool {
        hub.settings.parks.favoriteAttractionIDs.contains(attraction.id)
    }

    func toggleFavorite(_ attraction: LiveAttraction) {
        hub.update { $0.parks.favoriteAttractionIDs.formSymmetricDifference([attraction.id]) }
        // Siri learns favorite ride names, so "What's the wait for Slinky Dog Dash?" works.
        AuroraShortcuts.updateAppShortcutParameters()
    }

    // MARK: Refreshing

    func start() {
        loop.start(every: Self.refreshInterval) { [weak self] in
            await self?.refresh() ?? .failed
        }
    }

    func stop() {
        loop.stop()
    }

    @discardableResult
    func refresh() async -> RefreshOutcome {
        let destinationIDs = hub.settings.parks.destinationIDs
        guard !destinationIDs.isEmpty else {
            live = [:]
            problem = nil
            return .ok
        }

        var failure: (any Error)?
        for id in destinationIDs {
            do {
                live[id] = try await provider.live(destinationID: id)
            } catch {
                failure = failure ?? error
            }
        }
        for id in live.keys where !destinationIDs.contains(id) {
            live[id] = nil
        }
        await refreshSchedulesIfNeeded(for: destinationIDs)

        if let failure {
            problem = failure.friendlyMessage
            return (failure as? FeedError) == .rateLimited ? .rateLimited : .failed
        }
        problem = nil
        updatedAt = Date()
        saveRideDirectory()
        return .ok
    }

    /// Keeps the names of the rides in followed parks on disk, for Siri to match
    /// against. Written only when the list changes.
    private func saveRideDirectory() {
        guard !hub.isDemo else { return }
        let entries = RideDirectory.entries(from: Array(live.values), parks: followedParks)
        guard !entries.isEmpty else { return }
        let file = SiriData.rideDirectoryFile
        guard file.load() != entries else { return }
        try? file.save(entries)
        AuroraShortcuts.updateAppShortcutParameters()
    }

    /// Hours change rarely, so they are fetched every three hours, or when a followed park has none.
    private func refreshSchedulesIfNeeded(for destinationIDs: [String]) async {
        let isMissingPark = followedParks.contains { schedules[$0.id] == nil }
        let isOld = schedulesLoadedAt.map { Date().timeIntervalSince($0) > 3 * 3600 } ?? true
        guard isOld || isMissingPark else { return }
        var loadedAny = false
        for id in destinationIDs {
            guard let list = try? await provider.schedules(destinationID: id) else { continue }
            for schedule in list {
                schedules[schedule.id] = schedule
            }
            loadedAny = true
        }
        if loadedAny { schedulesLoadedAt = Date() }
    }

    func loadDestinations() async {
        guard destinations.isEmpty else { return }
        do {
            destinations = try await provider.destinations()
            destinationsProblem = nil
        } catch {
            destinationsProblem = error.friendlyMessage
        }
    }
}
