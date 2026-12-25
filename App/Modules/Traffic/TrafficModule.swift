import AuroraCore
import CoreLocation
import MapKit
import Observation
import SwiftUI

/// Live drive times from home to the parks the family follows, with traffic, from
/// Apple Maps.
@MainActor
final class TrafficModule: HubModule {
    let id = "traffic"
    let title = "Traffic"
    let symbol = "car.fill"
    let tint = PaletteColor.sky

    let store: TrafficStore

    init(hub: HubModel) {
        store = TrafficStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(TrafficTile(store: store)) }
    func detail() -> AnyView { AnyView(TrafficDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(TrafficSettingsView(store: store)) }
    func start() { store.start() }
    func refresh() async { await store.refreshNow() }
    func stop() { store.stop() }
}

/// Keeps the drive to each followed park up to date.
@MainActor
@Observable
final class TrafficStore {
    /// The latest drive to each park, by park identifier.
    private(set) var estimates: [String: DriveEstimate] = [:]
    /// The quickest drive seen to each park, as the usual time.
    private(set) var baseline: DriveBaseline
    private(set) var updatedAt: Date?
    private(set) var problem: String?
    /// Whether Aurora may use this device's location.
    private(set) var locationStatus: CLAuthorizationStatus
    /// On a phone, where it is now. Drives start here while the phone is out and about;
    /// home, and the usual drives learned from it, stay as they are.
    private(set) var liveStart: Place?

    private unowned let hub: HubModel
    @ObservationIgnored private let finder = LocationFinder()
    @ObservationIgnored private let loop = RefreshLoop()
    /// Where to drive for each park, once Apple Maps has said.
    @ObservationIgnored private var destinations: [String: MKMapItem] = [:]
    @ObservationIgnored private var homeFoundAt: Date?

    /// Traffic changes by the minute, but a family glancing at the board does not need
    /// more than every five, and Apple Maps asks apps not to ask too often.
    static let refreshInterval: TimeInterval = 300

    init(hub: HubModel) {
        self.hub = hub
        baseline = hub.isDemo ? DriveBaseline() : (SiriData.driveBaselineFile.load() ?? DriveBaseline())
        locationStatus = .notDetermined
        locationStatus = finder.status
        finder.onChange = { [weak self] in
            guard let self else { return }
            self.locationStatus = self.finder.status
        }
    }

    var parks: [FollowedPark] {
        hub.settings.parks.parks
    }

    var home: Place? {
        hub.settings.traffic.home
    }

    /// Where drives start now: a phone's own location, or else home.
    var driveStart: Place? {
        if hub.isPhone, usesDeviceLocation, let liveStart { return liveStart }
        return home
    }

    /// Whether drives start at home, so they say something about the usual drive from there.
    private var startsAtHome: Bool {
        guard let start = driveStart, let home else { return false }
        return CLLocation(latitude: start.latitude, longitude: start.longitude)
            .distance(from: CLLocation(latitude: home.latitude, longitude: home.longitude)) < 300
    }

    var usesDeviceLocation: Bool {
        hub.settings.traffic.usesDeviceLocation
    }

    private var homeKey: String? {
        home.map { DriveBaseline.key(latitude: $0.latitude, longitude: $0.longitude) }
    }

    /// The usual drive to a park from home, once one has been seen. Away from home it
    /// says nothing about the drive from here, so there is none.
    func usual(for parkID: String) -> TimeInterval? {
        guard startsAtHome else { return nil }
        return homeKey.flatMap { baseline.usual(for: parkID, homeKey: $0) }
    }

    /// How the drive compares with the usual one, or nil with nothing to compare against.
    func level(for estimate: DriveEstimate) -> TrafficLevel? {
        guard let usual = usual(for: estimate.parkID) else { return nil }
        return TrafficLevel.of(seconds: estimate.seconds, usual: usual)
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

    /// For pull to refresh: through the loop, so Apple Maps' pauses still hold.
    func refreshNow() async {
        await loop.refreshNow()
    }

    /// Asks for this iPad's location, then works out the drives.
    func allowLocation() async {
        await finder.requestPermission()
        locationStatus = finder.status
        homeFoundAt = nil
        await refresh()
    }

    /// Starts drives from an address instead of this iPad.
    func useAddress(_ place: Place) {
        let oldStart = driveStart
        hub.update { settings in
            settings.traffic.usesDeviceLocation = false
            settings.traffic.home = place
        }
        if driveStart != oldStart {
            // They were measured from the old start.
            estimates = [:]
        }
        Task { await refresh() }
    }

    /// Starts drives from this iPad again.
    func useDeviceLocation() {
        hub.update { $0.traffic.usesDeviceLocation = true }
        homeFoundAt = nil
        liveStart = nil
        Task { await refresh() }
    }

    /// Starts drives from home, or the address chosen, instead of this device.
    func stopUsingDeviceLocation() {
        let oldStart = driveStart
        hub.update { $0.traffic.usesDeviceLocation = false }
        liveStart = nil
        if driveStart != oldStart {
            // They were measured from where this device was.
            estimates = [:]
        }
        Task { await refresh() }
    }

    @discardableResult
    func refresh() async -> RefreshOutcome {
        await findStartIfNeeded()
        guard let start = driveStart, !parks.isEmpty else {
            estimates = [:]
            problem = nil
            return .ok
        }
        let source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude)))
        // Only drives from home teach Aurora the usual drive from home.
        let learningKey = startsAtHome ? homeKey : nil
        var failure: (any Error)?
        var isThrottled = false
        for park in parks {
            do {
                let estimate = try await drive(to: park, from: source)
                // Drives start somewhere else since this began, which has a refresh of its own.
                // This one would put drives from the old place among the new.
                guard driveStart == start else { return .ok }
                estimates[park.id] = estimate
                // A drive to where the park's gate only might be is no usual one.
                if let learningKey, destinations[park.id] != nil {
                    baseline.record(estimate, homeKey: learningKey)
                }
            } catch {
                guard driveStart == start else { return .ok }
                // There is no drive to this park, and asking again won't find one. It shows
                // none, and the other drives still count.
                if Self.meansNoDrive(error) {
                    estimates[park.id] = nil
                    continue
                }
                failure = failure ?? error
                // Apple Maps is asking for a pause; the rest can wait for the next round.
                if (error as? MKError)?.code == .loadingThrottled {
                    isThrottled = true
                    break
                }
            }
        }
        let followed = Set(parks.map(\.id))
        estimates = estimates.filter { followed.contains($0.key) }
        if !hub.isDemo {
            try? SiriData.driveBaselineFile.save(baseline)
        }
        // The last drives stay on show, but with the problem and how old they are.
        if failure != nil {
            // Leaving the app stops the lookups, which is no fault of Apple Maps.
            guard !Task.isCancelled else { return .failed }
            problem = failure is FeedError
                ? "The parks' locations can't be reached right now."
                : "Apple Maps couldn't work out the drives right now."
            return isThrottled ? .rateLimited : .failed
        }
        problem = nil
        updatedAt = Date()
        return .ok
    }

    /// The drive to a park as it is now.
    private func drive(to park: FollowedPark, from source: MKMapItem) async throws -> DriveEstimate {
        let request = MKDirections.Request()
        request.source = source
        request.destination = try await destination(for: park)
        request.transportType = .automobile
        request.departureDate = Date()
        let eta = try await MKDirections(request: request).calculateETA()
        return DriveEstimate(parkID: park.id, seconds: eta.expectedTravelTime, meters: eta.distance, fetchedAt: Date())
    }

    /// Whether an error means there is no drive to a park at all: Apple Maps has no road
    /// to it, as from another continent, or the feed has no location for it.
    private static func meansNoDrive(_ error: any Error) -> Bool {
        if case .unreadable? = error as? FeedError { return true }
        return (error as? MKError)?.code == .directionsNotFound
    }

    /// The route to a park, for the map.
    func route(to park: FollowedPark) async -> MKRoute? {
        guard let start = driveStart else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude)))
        guard let destination = try? await destination(for: park) else { return nil }
        request.destination = destination
        request.transportType = .automobile
        request.departureDate = Date()
        return try? await MKDirections(request: request).calculate().routes.first
    }

    /// Where a park is for driving, found once and kept. Siri drives to the same place,
    /// so its times compare with the usual drives learned here.
    ///
    /// The park's location comes from the ones kept on disk, so the drives don't need the
    /// parks' feed. While Apple Maps can't be asked for the place to drive to, that location
    /// stands in, until the next time.
    private func destination(for park: FollowedPark) async throws -> MKMapItem {
        if let known = destinations[park.id] {
            return known
        }
        let location = try await hub.parkLocations.location(of: park.id)
        let coordinate = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
        let found = await SiriData.driveDestination(named: park.name, near: coordinate)
        if found.isSettled {
            destinations[park.id] = found.item
        }
        return found.item
    }

    /// Looks up where the device is: at most once a day on an iPad, which stays at home,
    /// and every ten minutes on a phone, which goes where the family goes. A phone's
    /// location only moves the start of its drives; home is the first place it was found,
    /// unless the family chose an address.
    private func findStartIfNeeded() async {
        guard usesDeviceLocation, !hub.isDemo else { return }
        locationStatus = finder.status
        guard locationStatus == .authorizedWhenInUse || locationStatus == .authorizedAlways else { return }
        let maxAge: TimeInterval = hub.isPhone ? 600 : 86_400
        if let foundAt = homeFoundAt, driveStart != nil, Date().timeIntervalSince(foundAt) < maxAge { return }
        guard let location = try? await finder.location() else { return }
        // The family may have chosen an address while the lookup ran.
        guard usesDeviceLocation else { return }
        homeFoundAt = Date()
        func place(id: String, name: String) -> Place {
            Place(
                id: id,
                name: name,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                timeZoneID: TimeZone.current.identifier
            )
        }
        if hub.isPhone {
            let oldStart = driveStart
            liveStart = place(id: "this-phone", name: "You")
            if home == nil {
                hub.update { $0.traffic.home = place(id: "this-ipad", name: "Home") }
            }
            // Drives from where the phone was say nothing about here, and by the usual drive
            // from home they would look like heavy traffic.
            if let oldStart, let driveStart, oldStart.distance(to: driveStart) > 300 {
                estimates = [:]
            }
            return
        }
        let moved = home.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: location) > 200 } ?? true
        guard moved else { return }
        hub.update { $0.traffic.home = place(id: "this-ipad", name: "Home") }
        // Any drives on show were measured from the old home.
        estimates = [:]
    }

    /// Finds addresses and places for the start of every drive.
    func searchAddresses(_ text: String) async -> [Place] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard query.count >= 3 else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.address, .pointOfInterest]
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.prefix(8).map { item in
            let spot = item.placemark.coordinate
            return Place(
                name: item.name ?? query,
                region: item.placemark.title,
                latitude: spot.latitude,
                longitude: spot.longitude,
                timeZoneID: item.timeZone?.identifier
            )
        }
    }
}

/// Asks for, and finds, this iPad's location.
@MainActor
final class LocationFinder: NSObject, CLLocationManagerDelegate {
    var onChange: (() -> Void)?

    private let manager = CLLocationManager()
    private var located: CheckedContinuation<CLLocation, any Error>?
    private var answered: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var status: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    /// Shows the system's question, once, and waits for the answer.
    func requestPermission() async {
        guard manager.authorizationStatus == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            // A second ask takes over the wait, and the first stops waiting.
            answered?.resume()
            answered = continuation
            manager.requestWhenInUseAuthorization()
        }
    }

    func location() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            located?.resume(throwing: CancellationError())
            located = continuation
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            // The first call comes as soon as the manager is made, before anyone answers.
            if self.manager.authorizationStatus != .notDetermined {
                self.answered?.resume()
                self.answered = nil
            }
            self.onChange?()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.located?.resume(returning: location)
            self.located = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor in
            self.located?.resume(throwing: error)
            self.located = nil
        }
    }
}
