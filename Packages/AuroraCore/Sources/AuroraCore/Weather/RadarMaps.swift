import Foundation

/// One radar picture of the whole world. RainViewer publishes one every ten minutes and
/// keeps the last two hours.
public struct RadarFrame: Hashable, Sendable {
    public var time: Date
    /// Where the frame's tiles live on RainViewer's tile server.
    public var path: String

    public init(time: Date, path: String) {
        self.time = time
        self.path = path
    }
}

/// The radar frames available now, oldest first.
public struct RadarMaps: Hashable, Sendable {
    public var host: String
    public var frames: [RadarFrame]
    public var generated: Date?

    /// RainViewer's free maps stop at zoom level 7, and send a "not supported" picture for
    /// anything closer. Closer tiles are cut from zoom-7 tiles and enlarged instead.
    public static let maxZoom = 7

    public init(host: String, frames: [RadarFrame], generated: Date? = nil) {
        self.host = host
        self.frames = frames
        self.generated = generated
    }

    /// The newest `count` frames, oldest first.
    public func latest(_ count: Int) -> [RadarFrame] {
        Array(frames.suffix(max(count, 0)))
    }

    /// One tile of a frame, 256 or 512 pixels square, in the one color scheme the free
    /// service offers, smoothed and showing snow. Nil beyond `maxZoom`.
    public func tileURL(for frame: RadarFrame, tile: TileCoordinate, size: Int) -> URL? {
        guard (0...Self.maxZoom).contains(tile.z) else { return nil }
        let pixels = size >= 512 ? 512 : 256
        return URL(string: "\(host)\(frame.path)/\(pixels)/\(tile.z)/\(tile.x)/\(tile.y)/2/1_1.png")
    }
}

/// Reads RainViewer's list of radar frames. See https://www.rainviewer.com/api.html.
/// The free service is for personal and educational use, and asks for a credit.
public enum RainViewer {
    public static let mapsURL = URL(string: "https://api.rainviewer.com/public/weather-maps.json")!

    public static func parseMaps(_ data: Data) throws -> RadarMaps {
        let dto = try JSONDecoder().decodeFeed(MapsDTO.self, from: data)
        guard let host = dto.host, host.hasPrefix("https://") else {
            throw FeedError.unreadable("The radar service sent no address for its maps.")
        }
        let frames = (dto.radar?.past ?? [])
            .compactMap(\.value)
            .compactMap { frame -> RadarFrame? in
                guard let time = frame.time?.value, let path = frame.path, path.hasPrefix("/") else { return nil }
                return RadarFrame(time: Date(timeIntervalSince1970: time), path: path)
            }
            .sorted { $0.time < $1.time }
        guard !frames.isEmpty else {
            throw FeedError.unreadable("The radar service has no maps right now.")
        }
        return RadarMaps(host: host, frames: frames, generated: dto.generated?.value.map(Date.init(timeIntervalSince1970:)))
    }
}

/// Fetches the list of radar frames.
public struct RainViewerClient: Sendable {
    private let http: any HTTPClient

    public init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    public func maps() async throws -> RadarMaps {
        try RainViewer.parseMaps(try await http.get(RainViewer.mapsURL).successBody())
    }
}

private struct MapsDTO: Decodable {
    let host: String?
    let generated: LenientNumber?
    let radar: Radar?

    struct Radar: Decodable {
        let past: [Lossy<Frame>]?
    }

    struct Frame: Decodable {
        let time: LenientNumber?
        let path: String?
    }
}

// MARK: - Map tiles

/// A square of the usual web map grid: at zoom `z` the world is 2^z tiles across.
public struct TileCoordinate: Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var z: Int

    public init(x: Int, y: Int, z: Int) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// Where a tile's picture comes from: a tile the server has, and the part of it to show.
public struct TileSource: Hashable, Sendable {
    public var tile: TileCoordinate
    /// The part of `tile` to enlarge, as fractions of its width: left edge, top edge, size.
    public var cropX: Double
    public var cropY: Double
    public var cropSize: Double

    public init(tile: TileCoordinate, cropX: Double = 0, cropY: Double = 0, cropSize: Double = 1) {
        self.tile = tile
        self.cropX = cropX
        self.cropY = cropY
        self.cropSize = cropSize
    }
}

public enum MapTiles {
    /// The tile to fetch for `tile` from a server that stops at `maxZoom`: the tile itself,
    /// or for closer zooms, the part of its ancestor at `maxZoom` that covers it.
    public static func source(for tile: TileCoordinate, maxZoom: Int) -> TileSource {
        guard tile.z > maxZoom else { return TileSource(tile: tile) }
        let levels = tile.z - maxZoom
        let factor = 1 << levels
        let size = 1 / Double(factor)
        return TileSource(
            tile: TileCoordinate(x: tile.x >> levels, y: tile.y >> levels, z: maxZoom),
            cropX: Double(tile.x & (factor - 1)) * size,
            cropY: Double(tile.y & (factor - 1)) * size,
            cropSize: size
        )
    }

    /// The tile that contains a place at `zoom`. A place off the map, such as past its top
    /// edge at about 85°, gets the nearest tile on it.
    public static func tile(latitude: Double, longitude: Double, zoom: Int) -> TileCoordinate {
        let count = Double(1 << zoom)
        // Web maps stop short of the poles, and the formula below has no answer past 90°.
        let edge = 85.05112878
        let latitude = latitude.isFinite ? min(max(latitude, -edge), edge) : 0
        let longitude = longitude.isFinite ? longitude : 0
        let radians = latitude * .pi / 180
        let x = ((longitude + 180) / 360 * count).rounded(.down)
        let y = ((1 - log(tan(radians) + 1 / cos(radians)) / .pi) / 2 * count).rounded(.down)
        // Kept in range before turning into whole numbers, which a huge value cannot become.
        let last = count - 1
        return TileCoordinate(x: Int(min(max(x, 0), last)), y: Int(min(max(y, 0), last)), z: zoom)
    }
}
