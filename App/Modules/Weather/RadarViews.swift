import AuroraCore
import MapKit
import Observation
import SwiftUI
import UIKit

/// The list of radar frames, fetched when the radar is on screen.
@MainActor
@Observable
final class RadarModel {
    private(set) var maps: RadarMaps?
    private(set) var problem: String?

    @ObservationIgnored private let client = RainViewerClient()

    func refresh() async {
        do {
            maps = try await client.maps()
            problem = nil
        } catch {
            // Cancelled when the radar leaves the screen or changes place. Not a problem to show.
            guard !Task.isCancelled else { return }
            problem = error.friendlyMessage
        }
    }
}

/// The last hour of rain around a place, playing on a loop, with the time of the frame
/// on show. RainViewer publishes a frame every ten minutes.
struct RadarCard: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    let place: Place
    @State private var model = RadarModel()
    @State private var frameIndex = 0
    @State private var isPlaying = true

    /// Seven frames, ten minutes apart: the last hour.
    private static let frameCount = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The largest text leaves a phone no room for the time beside the title. That goes
            // by the text size and not by what fits, or the heading would jump as the times
            // go by.
            let isStacked = typeSize.isAccessibilitySize && sizeClass == .compact
            HStack(spacing: 12) {
                SectionTitle("Rain radar", symbol: "cloud.rain.fill")
                    .lineLimit(isStacked ? nil : 1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                if !isStacked { frameTime }
                Button {
                    isPlaying.toggle()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .capsTextSize()
                        .frame(width: 40, height: 40)
                        .background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause the radar" : "Play the radar")
            }
            if isStacked { frameTime }
            ZStack {
                if let maps = model.maps {
                    RadarMapView(place: place, maps: maps, frames: frames, visibleIndex: frameIndex)
                } else if let problem = model.problem {
                    Text(problem)
                        .foregroundStyle(.subdued)
                        .padding()
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: sizeClass == .compact ? 320 : 440)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            // One text with the link inside it, so that it wraps as a sentence does.
            Text("Radar from [RainViewer](https://www.rainviewer.com) for the last hour. Blue is rain, pink is snow, and yellow is heavy.")
                .font(.footnote)
                .foregroundStyle(.subdued)
        }
        .adaptivePadding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
        .task(id: place.id) {
            // The frame list changes every ten minutes.
            while !Task.isCancelled {
                await model.refresh()
                frameIndex = max(frames.count - 1, 0)
                try? await Task.sleep(for: .seconds(600))
            }
        }
        .task(id: PlayKey(isPlaying: isPlaying, count: frames.count)) {
            guard isPlaying, frames.count > 1 else { return }
            while !Task.isCancelled {
                // Each frame shows briefly, and the newest a little longer.
                let isNewest = frameIndex >= frames.count - 1
                try? await Task.sleep(for: .milliseconds(isNewest ? 2000 : 600))
                guard !Task.isCancelled else { return }
                frameIndex = isNewest ? 0 : frameIndex + 1
            }
        }
    }

    /// When the map on show is from.
    @ViewBuilder
    private var frameTime: some View {
        if let frame = currentFrame {
            Text(frameLabel(frame))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.subdued)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private struct PlayKey: Hashable {
        let isPlaying: Bool
        let count: Int
    }

    private var frames: [RadarFrame] {
        model.maps?.latest(Self.frameCount) ?? []
    }

    private var currentFrame: RadarFrame? {
        frames.indices.contains(frameIndex) ? frames[frameIndex] : frames.last
    }

    /// "3:40 PM", and "latest" on the newest frame.
    private func frameLabel(_ frame: RadarFrame) -> String {
        let zone = place.timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current
        let time = ClockText.time(frame.time, style: hub.settings.timeStyle, in: zone)
        return frame == frames.last ? "\(time), latest" : time
    }
}

// MARK: Map

/// A map around a place with one radar frame laid over it at a time. Every frame's tiles
/// are fetched once and kept in memory, and fetched ahead when the map settles, so
/// stepping through the frames costs no requests after the first pass.
struct RadarMapView: UIViewRepresentable {
    let place: Place
    let maps: RadarMaps
    let frames: [RadarFrame]
    let visibleIndex: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        // Close enough to see a storm cell, never so close that the radar turns to blocks.
        map.cameraZoomRange = MKMapView.CameraZoomRange(minCenterCoordinateDistance: 60_000, maxCenterCoordinateDistance: 5_000_000)
        let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        // About 250 km top to bottom: near enough to see a storm cell, far enough to see it coming.
        map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: 250_000, longitudinalMeters: 250_000), animated: false)
        let pin = MKPointAnnotation()
        pin.coordinate = center
        pin.title = place.name
        map.addAnnotation(pin)
        context.coordinator.update(maps: maps, frames: frames, visibleIndex: visibleIndex, on: map)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.update(maps: maps, frames: frames, visibleIndex: visibleIndex, on: map)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        private var maps: RadarMaps?
        private var frames: [RadarFrame] = []
        private var shown: RadarTileOverlay?

        func update(maps: RadarMaps, frames: [RadarFrame], visibleIndex: Int, on map: MKMapView) {
            let isNewList = frames != self.frames
            self.maps = maps
            self.frames = frames
            guard let frame = frames.indices.contains(visibleIndex) ? frames[visibleIndex] : frames.last else { return }
            if shown?.frame != frame {
                let overlay = RadarTileOverlay(maps: maps, frame: frame)
                // The new frame goes on before the old one comes off, so the map is never bare.
                map.addOverlay(overlay, level: .aboveRoads)
                if let shown {
                    map.removeOverlay(shown)
                }
                shown = overlay
            }
            if isNewList {
                prefetch(on: map)
            }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            prefetch(on: mapView)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let tiles = overlay as? RadarTileOverlay else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let renderer = MKTileOverlayRenderer(tileOverlay: tiles)
            renderer.alpha = 0.8
            return renderer
        }

        /// Fetches the zoom-7 tiles under the map for every frame, so each frame is ready
        /// before its turn. Zoomed far out, MapKit fetches what it needs as it draws.
        private func prefetch(on map: MKMapView) {
            guard let maps, !frames.isEmpty else { return }
            let region = map.region
            let zoom = RadarMaps.maxZoom
            let top = region.center.latitude + region.span.latitudeDelta / 2
            let bottom = region.center.latitude - region.span.latitudeDelta / 2
            let left = region.center.longitude - region.span.longitudeDelta / 2
            let right = region.center.longitude + region.span.longitudeDelta / 2
            let northWest = MapTiles.tile(latitude: top, longitude: left, zoom: zoom)
            let southEast = MapTiles.tile(latitude: bottom, longitude: right, zoom: zoom)
            guard northWest.x <= southEast.x, northWest.y <= southEast.y,
                  (southEast.x - northWest.x + 1) * (southEast.y - northWest.y + 1) <= 12
            else { return }
            let pixels = map.traitCollection.displayScale >= 2 ? 512 : 256
            for frame in frames {
                for x in northWest.x...southEast.x {
                    for y in northWest.y...southEast.y {
                        guard let url = maps.tileURL(for: frame, tile: TileCoordinate(x: x, y: y, z: zoom), size: pixels) else { continue }
                        RadarTileCache.shared.data(at: url) { _ in }
                    }
                }
            }
        }
    }
}

/// One radar frame as map tiles. RainViewer's free maps stop at zoom 7, so closer tiles
/// are cut from the zoom-7 tile that covers them and enlarged.
final class RadarTileOverlay: MKTileOverlay {
    let maps: RadarMaps
    let frame: RadarFrame

    /// Enlarged pieces, so a frame shown again does not cut and enlarge them again.
    private static let enlarged: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 600
        return cache
    }()

    init(maps: RadarMaps, frame: RadarFrame) {
        self.maps = maps
        self.frame = frame
        super.init(urlTemplate: nil)
        canReplaceMapContent = false
        minimumZ = 2
        maximumZ = 12
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, (any Error)?) -> Void) {
        let source = MapTiles.source(for: TileCoordinate(x: path.x, y: path.y, z: path.z), maxZoom: RadarMaps.maxZoom)
        let pixels = path.contentScaleFactor >= 2 ? 512 : 256
        guard let url = maps.tileURL(for: frame, tile: source.tile, size: pixels) else {
            result(nil, nil)
            return
        }
        let key = "\(url.absoluteString)#\(source.cropX),\(source.cropY),\(source.cropSize)" as NSString
        if let tile = Self.enlarged.object(forKey: key) {
            result(tile as Data, nil)
            return
        }
        RadarTileCache.shared.data(at: url) { data in
            guard let data else {
                result(nil, nil)
                return
            }
            guard source.cropSize < 1 else {
                result(data, nil)
                return
            }
            let tile = Self.enlarge(data, source: source, pixels: pixels)
            if let tile {
                Self.enlarged.setObject(tile as NSData, forKey: key)
            }
            result(tile, nil)
        }
    }

    /// The part of a tile that covers a closer tile, enlarged to a full tile.
    static func enlarge(_ data: Data, source: TileSource, pixels: Int) -> Data? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let side = CGFloat(image.width)
        let rect = CGRect(x: source.cropX * side, y: source.cropY * side, width: source.cropSize * side, height: source.cropSize * side).integral
        guard let piece = image.cropping(to: rect) else { return nil }
        let size = CGSize(width: pixels, height: pixels)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            context.cgContext.interpolationQuality = .high
            UIImage(cgImage: piece).draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// Radar tiles, fetched once each and kept in memory. A request for a tile already on
/// its way joins it rather than being sent again: a frame's tiles never change, and
/// RainViewer's free service allows about a hundred requests a minute. For the same
/// reason a tile that failed is left alone for a while, and every tile is while the
/// service asks for a pause, rather than asked for again on each pass of the animation.
final class RadarTileCache: @unchecked Sendable {
    static let shared = RadarTileCache()

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 64 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        configuration.httpAdditionalHeaders = ["User-Agent": URLSessionHTTPClient.defaultUserAgent]
        return URLSession(configuration: configuration)
    }()
    private let lock = NSLock()
    private var tiles: [URL: Data] = [:]
    private var order: [URL] = []
    private var waiting: [URL: [(Data?) -> Void]] = [:]
    /// Tiles that failed, and when each may be asked for again.
    private var blockedUntil: [URL: Date] = [:]
    /// Until when the service has asked for no more requests at all.
    private var pausedUntil: Date?
    private let limit = 400
    /// How long a failed tile is left alone, and the pause when the service names none.
    private let coolDown: TimeInterval = 60

    func data(at url: URL, completion: @escaping (Data?) -> Void) {
        lock.lock()
        if let tile = tiles[url] {
            lock.unlock()
            completion(tile)
            return
        }
        let now = Date()
        if (pausedUntil ?? now) > now || (blockedUntil[url] ?? now) > now {
            lock.unlock()
            completion(nil)
            return
        }
        if waiting[url] != nil {
            waiting[url]?.append(completion)
            lock.unlock()
            return
        }
        waiting[url] = [completion]
        lock.unlock()
        session.dataTask(with: url) { data, response, _ in
            let http = response as? HTTPURLResponse
            let isOK = http.map { (200..<300).contains($0.statusCode) } ?? false
            let tile = isOK ? data : nil
            self.lock.lock()
            let callbacks = self.waiting.removeValue(forKey: url) ?? []
            let now = Date()
            if let tile {
                self.tiles[url] = tile
                self.blockedUntil[url] = nil
                self.order.append(url)
                if self.order.count > self.limit {
                    self.tiles[self.order.removeFirst()] = nil
                }
            } else if http?.statusCode == 429 || http?.statusCode == 503 {
                // The limit is on every request from here, not on this one tile.
                let asked = http?.value(forHTTPHeaderField: "Retry-After")
                    .flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
                self.pausedUntil = now.addingTimeInterval(min(max(asked ?? self.coolDown, 1), 600))
            } else {
                self.blockedUntil[url] = now.addingTimeInterval(self.coolDown)
                if self.blockedUntil.count > self.limit {
                    self.blockedUntil = self.blockedUntil.filter { $0.value > now }
                }
            }
            self.lock.unlock()
            callbacks.forEach { $0(tile) }
        }
        .resume()
    }
}
