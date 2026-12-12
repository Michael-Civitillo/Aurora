import Foundation

/// Somewhere the photo frame takes photos from. A family can choose several.
public enum PhotoSource: Hashable, Sendable {
    /// An album in Photos, by its identifier on this device: one the family made, a shared
    /// album, or one Photos keeps itself, such as Favorites. The name is kept so Settings
    /// can show it before Photos access is checked.
    case album(id: String, name: String)
    /// Every photo in the library, apart from hidden ones.
    case allPhotos
    /// Photos taken on today's date in earlier years, from the whole library. They start
    /// each showing and then take every third turn, so a small day isn't lost among
    /// thousands of photos.
    case onThisDay
    /// Photos taken at the parks the family follows, found from where each was taken.
    case atTheParks

    /// Tells sources apart. An album keeps it when it is renamed.
    public var id: String {
        switch self {
        case .album(let id, _): "album:\(id)"
        case .allPhotos: "allPhotos"
        case .onThisDay: "onThisDay"
        case .atTheParks: "atTheParks"
        }
    }

    /// The name Settings shows.
    public var title: String {
        switch self {
        case .album(_, let name): name
        case .allPhotos: "All photos"
        case .onThisDay: "On this day"
        case .atTheParks: "At the parks"
        }
    }
}

extension PhotoSource: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, id, name
    }

    private enum Kind: String, Codable {
        case album, allPhotos, onThisDay, atTheParks
    }

    /// A kind this version doesn't know, as from a newer one, fails to decode, and the
    /// settings leave that one source out.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .album:
            self = .album(id: try container.decode(String.self, forKey: .id), name: container.value(.name, default: "Album"))
        case .allPhotos:
            self = .allPhotos
        case .onThisDay:
            self = .onThisDay
        case .atTheParks:
            self = .atTheParks
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .album(let id, let name):
            try container.encode(Kind.album, forKey: .kind)
            try container.encode(id, forKey: .id)
            try container.encode(name, forKey: .name)
        case .allPhotos:
            try container.encode(Kind.allPhotos, forKey: .kind)
        case .onThisDay:
            try container.encode(Kind.onThisDay, forKey: .kind)
        case .atTheParks:
            try container.encode(Kind.atTheParks, forKey: .kind)
        }
    }
}

/// What the hub shows when nobody has touched it for a while.
public struct PhotoFrameSettings: Hashable, Codable, Sendable {
    public var isEnabled: Bool
    /// Where the photos come from, in the order they were chosen. With none, the clock and
    /// the weather show on the sky.
    public var sources: [PhotoSource]
    public var startAfterMinutes: Int
    public var secondsPerPhoto: Int
    public var shuffles: Bool
    /// Leave screenshots out, wherever they come from.
    public var skipsScreenshots: Bool
    /// Show a photo much taller or wider than the screen whole, over a soft blurred copy of
    /// itself, rather than cutting most of it away to fill the screen.
    public var showsWholePhotos: Bool
    /// Say on each photo when it was taken, and at which park.
    public var showsCaptions: Bool

    public init(
        isEnabled: Bool = true,
        sources: [PhotoSource] = [],
        startAfterMinutes: Int = 10,
        secondsPerPhoto: Int = 15,
        shuffles: Bool = true,
        skipsScreenshots: Bool = true,
        showsWholePhotos: Bool = true,
        showsCaptions: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.sources = sources
        self.startAfterMinutes = startAfterMinutes
        self.secondsPerPhoto = secondsPerPhoto
        self.shuffles = shuffles
        self.skipsScreenshots = skipsScreenshots
        self.showsWholePhotos = showsWholePhotos
        self.showsCaptions = showsCaptions
    }

    enum CodingKeys: String, CodingKey {
        case isEnabled, sources, startAfterMinutes, secondsPerPhoto, shuffles, skipsScreenshots, showsWholePhotos, showsCaptions
    }

    /// Versions before several sources could be chosen kept a single album.
    private enum EarlierKeys: String, CodingKey {
        case albumID, albumName
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = container.value(.isEnabled, default: true)
        if container.contains(.sources) {
            // A source that cannot be read is left out, rather than losing them all, and
            // each is kept once.
            var seen = Set<String>()
            sources = container.value(.sources, default: [Lossy<PhotoSource>]())
                .compactMap(\.value)
                .filter { seen.insert($0.id).inserted }
        } else {
            let earlier = try decoder.container(keyedBy: EarlierKeys.self)
            let albumID: String? = earlier.value(.albumID, default: nil)
            sources = albumID.map { [.album(id: $0, name: earlier.value(.albumName, default: "Album"))] } ?? []
        }
        startAfterMinutes = min(max(container.value(.startAfterMinutes, default: 10), 1), 120)
        secondsPerPhoto = min(max(container.value(.secondsPerPhoto, default: 15), 5), 600)
        shuffles = container.value(.shuffles, default: true)
        skipsScreenshots = container.value(.skipsScreenshots, default: true)
        showsWholePhotos = container.value(.showsWholePhotos, default: true)
        showsCaptions = container.value(.showsCaptions, default: true)
    }

    public func contains(_ source: PhotoSource) -> Bool {
        sources.contains { $0.id == source.id }
    }

    /// Chooses the source, or leaves it out when it is already chosen.
    public mutating func toggle(_ source: PhotoSource) {
        if let index = sources.firstIndex(where: { $0.id == source.id }) {
            sources.remove(at: index)
        } else {
            sources.append(source)
        }
    }

    /// Brings the chosen albums up to date with the library: a renamed album takes its new
    /// name, and, when `titles` lists every album there is, a deleted one is left out.
    ///
    /// - Parameter titles: The name of each album in the library, by identifier.
    public mutating func refreshAlbums(_ titles: [String: String], listsEveryAlbum: Bool) {
        sources = sources.compactMap { source in
            guard case .album(let id, let name) = source else { return source }
            if let title = titles[id] { return .album(id: id, name: title) }
            return listsEveryAlbum ? nil : .album(id: id, name: name)
        }
    }

    /// The chosen sources in a few words, for Settings: "None", "Family", "Family and On
    /// this day", or "Family, Favorites and 2 more".
    public var summary: String {
        let titles = sources.map(\.title)
        switch titles.count {
        case 0: return "None"
        case 1: return titles[0]
        case 2: return "\(titles[0]) and \(titles[1])"
        case 3: return "\(titles[0]), \(titles[1]) and \(titles[2])"
        default: return "\(titles[0]), \(titles[1]) and \(titles.count - 2) more"
        }
    }
}
