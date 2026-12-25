import AuroraCore
import CoreLocation
import MapKit
import SwiftUI
import UIKit

extension TrafficLevel {
    var color: Color {
        switch self {
        case .clear: Color(PaletteColor.mint)
        case .slow: Color(PaletteColor.sunshine)
        case .heavy: Color(PaletteColor.coral)
        }
    }

    var label: String {
        switch self {
        case .clear: "Clear"
        case .slow: "Slow"
        case .heavy: "Heavy"
        }
    }
}

// MARK: Badge and row

/// The drive time in a colored block: green when the roads are clear, yellow when slow,
/// red when heavy, and blue with no usual drive to compare against.
struct DriveBadge: View {
    let estimate: DriveEstimate?
    let level: TrafficLevel?
    var size = BadgeSize.large

    var body: some View {
        VStack(spacing: -3) {
            Text(estimate.map { "\($0.minutes)" } ?? "–")
                .font(.system(size: size.number, weight: .heavy))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
            Text("min")
                .font(.caption2.weight(.bold))
        }
        .foregroundStyle(estimate == nil ? AnyShapeStyle(.subdued) : AnyShapeStyle(Color.black.opacity(0.8)))
        .badgeShape(size, fill: estimate == nil ? Color.gray.opacity(0.28) : (level?.color ?? Color(PaletteColor.sky)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voiceOverLabel)
    }

    private var voiceOverLabel: String {
        guard let estimate else { return "No drive time yet" }
        let drive = "\(DriveText.duration(estimate.seconds)) drive"
        guard let level else { return drive }
        return "\(drive), \(level.label.lowercased()) traffic"
    }
}

/// A park with the drive there.
struct DriveRow: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let park: FollowedPark
    let store: TrafficStore
    var isCompact = false
    /// On a tile that is short of room, so more drives fit.
    var isTight = false

    var body: some View {
        let estimate = store.estimates[park.id]
        let level = estimate.flatMap { store.level(for: $0) }
        HStack(spacing: isTight ? 12 : 14) {
            DriveBadge(estimate: estimate, level: level, size: isTight ? .small : isCompact ? .regular : .large)
            VStack(alignment: .leading, spacing: isTight ? 1 : 3) {
                Text(ParkDayFinder.shortName(park.name))
                    .font(isCompact ? .headline : .title3.weight(.semibold))
                    .lineLimit(1)
                if let estimate {
                    if isCompact {
                        detailText(estimate, level: level, now: Date())
                    } else {
                        // The arrival time moves on with the clock.
                        TimelineView(.everyMinute) { timeline in
                            detailText(estimate, level: level, now: timeline.date)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func detailText(_ estimate: DriveEstimate, level: TrafficLevel?, now: Date) -> some View {
        if let detail = detail(estimate, now: now) {
            Text(detail)
                .font(isTight ? .footnote : .subheadline)
                .foregroundStyle(detailStyle(level))
                .lineLimit(sizeClass == .compact && !isCompact ? 2 : 1)
        }
    }

    /// Plain, unless the drive is slower than usual.
    private func detailStyle(_ level: TrafficLevel?) -> AnyShapeStyle {
        guard let level, level != .clear else { return AnyShapeStyle(.subdued) }
        return AnyShapeStyle(.ink(level.color))
    }

    /// How much slower than usual, and on the full screen the distance and arrival time.
    private func detail(_ estimate: DriveEstimate, now: Date) -> String? {
        let delay = DriveText.delay(seconds: estimate.seconds, usual: store.usual(for: park.id))
        guard !isCompact else { return delay }
        let arrival = ClockText.time(now.addingTimeInterval(estimate.seconds), style: hub.settings.timeStyle)
        // A phone's row has room for the time, which says enough beside how long the drive is.
        let arrive = sizeClass == .compact ? "there by \(arrival)" : "arrive \(arrival) if you leave now"
        return FactLine.text([DriveText.distance(estimate.meters, in: hub.settings.units), arrive, delay].compactMap { $0 })
    }
}

// MARK: Tile

struct TrafficTile: View {
    let store: TrafficStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if store.parks.isEmpty {
                    TileHint(text: "Follow some parks in Settings to see the drive to each.")
                } else if store.driveStart == nil {
                    DriveStartPrompt(store: store, isCompact: true)
                } else {
                    TileRows { isTight in
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(store.parks) { park in
                                DriveRow(park: park, store: store, isCompact: true, isTight: isTight)
                            }
                        }
                    }
                }
            }
            // The drives have all the room the tile has, down to the note on how fresh they are.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // While the first drives come in one by one, the ones already there say so
            // themselves, and need the room.
            if store.driveStart != nil, store.updatedAt != nil || store.problem != nil || store.estimates.isEmpty {
                FreshnessLabel(updated: store.updatedAt, problem: store.problem, quietFor: 15 * 60, gapAbove: 12)
            }
        }
    }
}

/// Shown until Aurora knows where drives start.
struct DriveStartPrompt: View {
    let store: TrafficStore
    var isCompact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.usesDeviceLocation {
                Text("Choose where drives start in Settings, under Traffic.")
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
            } else {
                switch store.locationStatus {
                case .notDetermined:
                    Text("See the drive to each park, with traffic.")
                        .font(isCompact ? .headline : .title2.weight(.bold))
                    Text("Aurora starts every drive from where this \(ThisDevice.name) is, or from an address you choose in Settings.")
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                    Button("Use This \(ThisDevice.name)'s Location") {
                        Task { await store.allowLocation() }
                    }
                    .prominentButtonStyle()
                    .controlSize(isCompact ? .regular : .large)
                case .denied, .restricted:
                    Text("Location is off for Aurora. Allow it in the \(ThisDevice.name)'s Settings, or choose an address in Aurora's Settings, under Traffic.")
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                default:
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Finding where this \(ThisDevice.name) is…")
                            .font(.subheadline)
                            .foregroundStyle(.subdued)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Full screen

/// Every park's drive, with the route to the one chosen drawn on a map.
struct TrafficDetailView: View {
    @Environment(HubModel.self) private var hub
    let store: TrafficStore
    @State private var selectedParkID: String?
    @State private var route: MKRoute?

    var body: some View {
        Group {
            if let home = store.driveStart, !store.parks.isEmpty {
                ScrollView {
                    VStack(spacing: 20) {
                        RouteMapView(home: home, route: route, destinationName: selectedPark.map { ParkDayFinder.shortName($0.name) })
                            .frame(height: 380)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .hubCard()
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(store.parks) { park in
                                Button {
                                    selectedParkID = park.id
                                } label: {
                                    DriveRow(park: park, store: store)
                                        .padding(10)
                                        .background(
                                            park.id == selectedPark?.id ? Color(PaletteColor.sky).opacity(0.18) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            FreshnessLabel(updated: store.updatedAt, problem: store.problem)
                            Text("Drive times from Apple Maps, with traffic. Slower than usual means slower than the quickest drive Aurora has seen from home.")
                                .font(.footnote)
                                .foregroundStyle(.subdued)
                        }
                        .adaptivePadding(22)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hubCard()
                    }
                    .adaptivePadding(24)
                }
                .refreshable { await store.refreshNow() }
                .task(id: RouteKey(parkID: selectedPark?.id, start: home)) {
                    guard let park = selectedPark else { return }
                    let found = await store.route(to: park)
                    // Another park, or a new start, has taken over while this one ran.
                    guard !Task.isCancelled else { return }
                    route = found
                }
            } else if store.parks.isEmpty {
                ContentUnavailableView(
                    "No parks yet",
                    systemImage: "car",
                    description: Text("Follow some parks in Settings, under Parks, to see the drive to each.")
                )
                .hubCard()
                .adaptivePadding(24)
            } else {
                DriveStartPrompt(store: store)
                    .adaptivePadding(28)
                    .hubCard()
                    .adaptivePadding(24)
                    .frame(maxWidth: 640, maxHeight: .infinity)
            }
        }
    }

    /// The park chosen on the list, or the first one.
    private var selectedPark: FollowedPark? {
        store.parks.first { $0.id == selectedParkID } ?? store.parks.first
    }

    /// What the route on the map is for: a new park or a new start needs a new route.
    private struct RouteKey: Hashable {
        let parkID: String?
        let start: Place
    }
}

/// Home and the route to a park.
struct RouteMapView: UIViewRepresentable {
    let home: Place
    let route: MKRoute?
    let destinationName: String?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        // Live traffic on the roads, as in Apple Maps.
        configuration.showsTraffic = true
        map.preferredConfiguration = configuration
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        context.coordinator.showStart(home, on: map)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.showStart(home, on: map)
        context.coordinator.show(route, destinationName: destinationName, on: map)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        private var shown: MKRoute?
        private var destinationPin: MKPointAnnotation?
        private var shownStart: Place?
        private var startPin: MKPointAnnotation?

        /// Pins where drives start, which moves with a phone, and centers on it while no
        /// route shows.
        func showStart(_ start: Place, on map: MKMapView) {
            guard start != shownStart else { return }
            let isFirst = shownStart == nil
            shownStart = start
            if let startPin {
                map.removeAnnotation(startPin)
            }
            let center = CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude)
            let pin = MKPointAnnotation()
            pin.coordinate = center
            pin.title = start.name
            map.addAnnotation(pin)
            startPin = pin
            if shown == nil {
                map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: 60_000, longitudinalMeters: 60_000), animated: !isFirst)
            }
        }

        func show(_ route: MKRoute?, destinationName: String?, on map: MKMapView) {
            guard route !== shown else { return }
            if let old = shown {
                map.removeOverlay(old.polyline)
            }
            if let destinationPin {
                map.removeAnnotation(destinationPin)
            }
            shown = route
            guard let route, route.polyline.pointCount > 0 else { return }
            map.addOverlay(route.polyline, level: .aboveRoads)
            let pin = MKPointAnnotation()
            pin.coordinate = route.polyline.points()[route.polyline.pointCount - 1].coordinate
            pin.title = destinationName
            map.addAnnotation(pin)
            destinationPin = pin
            map.setVisibleMapRect(route.polyline.boundingMapRect, edgePadding: UIEdgeInsets(top: 50, left: 50, bottom: 50, right: 50), animated: true)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = UIColor(Color(PaletteColor.grape))
            renderer.lineWidth = 6
            return renderer
        }
    }
}

// MARK: Settings

/// Where drives start: this iPad's location, or an address.
struct TrafficSettingsView: View {
    @Environment(HubModel.self) private var hub
    let store: TrafficStore
    @State private var query = ""
    @State private var results: [Place] = []

    var body: some View {
        Form {
            Section {
                Toggle("Start from this \(ThisDevice.name)'s location", isOn: usesDeviceLocation)
                if store.usesDeviceLocation {
                    switch store.locationStatus {
                    case .notDetermined:
                        Button("Allow Location") {
                            Task { await store.allowLocation() }
                        }
                    case .denied, .restricted:
                        Button("Location is off. Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    default:
                        LabeledContent(hub.isPhone ? "Where you are" : "Home", value: store.driveStart == nil ? "Finding…" : "Found")
                    }
                }
            } header: {
                Text("Start of every drive")
            } footer: {
                Text(hub.isPhone
                    ? "A phone goes where you go, so Aurora looks up where it is every ten minutes while it's open. The location stays on this iPhone, apart from going to Apple Maps to work out the routes."
                    : "The hub stays put, so Aurora looks up where it is once a day. The location stays on this iPad, apart from going to Apple Maps to work out the routes.")
            }

            if !store.usesDeviceLocation {
                Section {
                    if let home = store.home {
                        LabeledContent("Starting from", value: home.name)
                    }
                    TextField("Address or place", text: $query)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                    ForEach(results) { place in
                        Button {
                            store.useAddress(place)
                            query = ""
                            results = []
                        } label: {
                            VStack(alignment: .leading) {
                                Text(place.name)
                                    .foregroundStyle(Color.primary)
                                if let region = place.region {
                                    Text(region)
                                        .font(.footnote)
                                        .foregroundStyle(.subdued)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Start from an address")
                }
            }

            Section {
                Text("Drive times come from Apple Maps, with live traffic, to the parks you follow in Settings under Parks. A drive shows as slower than usual when it takes longer than the quickest drive Aurora has seen from home.")
                    .font(.callout)
                    .foregroundStyle(.subdued)
            }
        }
        .navigationTitle("Traffic")
        .task(id: query) {
            // Wait for a pause in typing before searching.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let searched = query
            let found = await store.searchAddresses(searched)
            // The text changed, or a place was picked, while the search ran.
            guard !Task.isCancelled, query == searched else { return }
            results = found
        }
    }

    private var usesDeviceLocation: Binding<Bool> {
        Binding(
            get: { store.usesDeviceLocation },
            set: { isOn in
                if isOn {
                    store.useDeviceLocation()
                } else {
                    store.stopUsingDeviceLocation()
                }
            }
        )
    }
}
