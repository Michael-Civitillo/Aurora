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
            problem = error.friendlyMessage
        }
    }
}

/// The last hour of rain around a place, playing on a loop, with the time of the frame
/// on show. RainViewer publishes a frame every ten minutes.
struct RadarCard: View {
    @Environment(HubModel.self) private var hub
    let place: Place
    @State private var model = RadarModel()
    @State private var frameIndex = 0
    @State private var isPlaying = true

    /// Seven frames, ten minutes apart: the last hour.
    private static let frameCount = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label("Rain radar", systemImage: "cloud.rain.fill")
                    .font(.title3.weight(.bold))
                Spacer(minLength: 8)
                if let frame = currentFrame {
                    Text(frameLabel(frame))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.subdued)
                }
                Button {
                    isPlaying.toggle()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .frame(width: 40, height: 40)
                        .background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause the radar" : "Play the radar")
            }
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
            .frame(height: 440)
            .background(Color.primary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            HStack(spacing: 4) {
                Text("Radar from")
                Link("RainViewer", destination: URL(string: "https://www.rainviewer.com")!)
                Text("for the last hour. Darker blue is heavier rain.")
            }
            .font(.footnote)
            .foregroundStyle(.subdued)
            if hub.isDemo {
                // TEMPORARY: tile counts for the smoke test.
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(RadarTileLoader.summary)
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
            }
        }
        .padding(24)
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

/// A map around a place with every radar frame laid over it, all but one hidden, so
/// stepping through the frames does not wait for tiles to load each time.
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
        context.coordinator.show(frames, of: maps, visibleIndex: visibleIndex, on: map)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.show(frames, of: maps, visibleIndex: visibleIndex, on: map)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        /// One overlay per frame, by the frame's path.
        private var overlays: [String: RadarTileOverlay] = [:]
        private var visiblePath: String?

        private static let shown: CGFloat = 0.8
        /// Hidden frames are drawn almost invisibly rather than not at all, so their tiles
        /// load in the background and each frame is ready the moment its turn comes.
        private static let hidden: CGFloat = 0.01

        func show(_ frames: [RadarFrame], of maps: RadarMaps, visibleIndex: Int, on map: MKMapView) {
            let wanted = Set(frames.map(\.path))
            for (path, overlay) in overlays where !wanted.contains(path) {
                map.removeOverlay(overlay)
                overlays[path] = nil
            }
            for frame in frames where overlays[frame.path] == nil {
                let overlay = RadarTileOverlay(maps: maps, frame: frame)
                overlays[frame.path] = overlay
                map.addOverlay(overlay, level: .aboveRoads)
            }
            let visible = frames.indices.contains(visibleIndex) ? frames[visibleIndex].path : frames.last?.path
            guard visible != visiblePath else { return }
            let previous = visiblePath
            visiblePath = visible
            // Only the frame going and the frame coming change.
            for (path, overlay) in overlays where path == previous || path == visible {
                guard let renderer = map.renderer(for: overlay) else { continue }
                renderer.alpha = path == visible ? Self.shown : Self.hidden
                renderer.setNeedsDisplay()
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let tiles = overlay as? RadarTileOverlay else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let renderer = MKTileOverlayRenderer(tileOverlay: tiles)
            renderer.alpha = tiles.frame.path == visiblePath ? Self.shown : Self.hidden
            return renderer
        }
    }
}

/// One radar frame as map tiles. RainViewer's free maps stop at zoom 7, so closer tiles
/// are cut from the zoom-7 tile that covers them and enlarged.
final class RadarTileOverlay: MKTileOverlay {
    let maps: RadarMaps
    let frame: RadarFrame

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
        RadarTileLoader.note(asked: 1)
        guard let url = maps.tileURL(for: frame, tile: source.tile, size: pixels) else {
            RadarTileLoader.note(failed: 1)
            result(nil, nil)
            return
        }
        RadarTileLoader.data(at: url) { data in
            guard let data else {
                RadarTileLoader.note(failed: 1)
                result(nil, nil)
                return
            }
            let tile = source.cropSize >= 1 ? data : Self.enlarge(data, source: source, pixels: pixels)
            if tile == nil {
                RadarTileLoader.note(failed: 1)
            } else {
                RadarTileLoader.note(loaded: 1)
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

/// Fetches radar tiles, keeping them on disk: a frame's tiles never change.
enum RadarTileLoader {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 64 << 20)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        configuration.httpAdditionalHeaders = ["User-Agent": URLSessionHTTPClient.defaultUserAgent]
        return URLSession(configuration: configuration)
    }()

    // TEMPORARY: tile counts for the smoke test.
    private static let lock = NSLock()
    private static var counts = (asked: 0, loaded: 0, failed: 0)

    static func note(asked: Int = 0, loaded: Int = 0, failed: Int = 0) {
        lock.lock()
        counts.asked += asked
        counts.loaded += loaded
        counts.failed += failed
        lock.unlock()
    }

    static var summary: String {
        lock.lock()
        defer { lock.unlock() }
        return "Tiles asked \(counts.asked), loaded \(counts.loaded), failed \(counts.failed)"
    }

    static func data(at url: URL, completion: @escaping (Data?) -> Void) {
        session.dataTask(with: url) { data, response, _ in
            let isOK = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
            completion(isOK ? data : nil)
        }
        .resume()
    }
}
