import Foundation

/// One turn of the photo frame's slideshow: which photo, by where it sits.
///
/// The frame works with places rather than photos so that it can plan a round through a
/// library of tens of thousands of photos without reading any of them. Each photo is
/// read from the library only when its turn is about to come.
public enum Slide: Hashable, Sendable {
    /// One of the photos featured today, those taken on this day in earlier years, by its
    /// place among them.
    case featured(Int)
    /// A photo from one of the chosen sources: the source's place in the family's list, and
    /// the photo's place in that source, oldest first.
    case photo(source: Int, index: Int)
}

/// The order of one round of the slideshow.
public enum SlideshowOrder {
    /// While featured photos are left, every third turn is one of them.
    public static let featuredSpacing = 3

    /// The turns of one round of the slideshow: every photo in the chosen sources once, and
    /// every featured photo once.
    ///
    /// Featured photos start the round and then take every third turn until each has had
    /// one, so a day's few memories aren't lost among thousands of other photos. The rest
    /// are shuffled, or else shown source by source, oldest first, from `start`, so a
    /// slideshow in order can carry on from where the last one stopped.
    ///
    /// - Parameters:
    ///   - sourceSizes: How many photos each chosen source holds.
    ///   - featured: How many photos are featured.
    ///   - start: The place to start from when not shuffling. A place past the end of its
    ///     source starts at the next source; one that doesn't exist starts at the beginning.
    public static func slides(
        sourceSizes: [Int],
        featured: Int,
        shuffles: Bool,
        start: (source: Int, index: Int)? = nil,
        using generator: inout some RandomNumberGenerator
    ) -> [Slide] {
        var photos: [Slide] = []
        photos.reserveCapacity(sourceSizes.reduce(0) { $0 + max($1, 0) })
        for (source, size) in sourceSizes.enumerated() where size > 0 {
            for index in 0..<size {
                photos.append(.photo(source: source, index: index))
            }
        }
        var highlights = (0..<max(featured, 0)).map(Slide.featured)
        if shuffles {
            photos.shuffle(using: &generator)
            highlights.shuffle(using: &generator)
        } else if let start, let offset = offset(of: start, in: sourceSizes), offset < photos.count {
            photos = Array(photos[offset...] + photos[..<offset])
        }
        return interleave(highlights, into: photos, every: featuredSpacing)
    }

    /// Where `place` falls in the photos of all the sources laid end to end.
    private static func offset(of place: (source: Int, index: Int), in sizes: [Int]) -> Int? {
        guard sizes.indices.contains(place.source), place.index >= 0 else { return nil }
        let before = sizes[..<place.source].reduce(0) { $0 + max($1, 0) }
        // Past the end of its source, the next photo is the first of the next source,
        // which is where the end of this one leads anyway.
        return before + min(place.index, max(sizes[place.source], 0))
    }

    /// Puts a featured photo at every `spacing`th turn, starting with the first, while any
    /// are left. When the other photos run out first, the featured ones finish the round.
    static func interleave(_ featured: [Slide], into photos: [Slide], every spacing: Int) -> [Slide] {
        var result: [Slide] = []
        result.reserveCapacity(featured.count + photos.count)
        var featured = featured[...]
        var photos = photos[...]
        while !featured.isEmpty || !photos.isEmpty {
            if result.count % max(spacing, 1) == 0, let next = featured.popFirst() {
                result.append(next)
            } else if let next = photos.popFirst() {
                result.append(next)
            } else if let next = featured.popFirst() {
                result.append(next)
            }
        }
        return result
    }
}

/// Whether a photo fills the screen or is shown whole.
public enum PhotoFit {
    /// The most of a photo that may be cut away to fill the screen: a quarter. A photo that
    /// would lose more is shown whole instead, as an upright photo on a sideways iPad is.
    public static let mostCut = 0.25

    /// True when filling a screen of this shape would cut away too much of a photo of this
    /// shape. Sizes may be in any unit, as long as each pair shares one.
    public static func showsWhole(photoWidth: Double, photoHeight: Double, screenWidth: Double, screenHeight: Double) -> Bool {
        guard photoWidth > 0, photoHeight > 0, screenWidth > 0, screenHeight > 0 else { return false }
        let photo = photoWidth / photoHeight
        let screen = screenWidth / screenHeight
        // Filling the screen keeps this share of the photo.
        let kept = min(photo, screen) / max(photo, screen)
        return kept < 1 - mostCut
    }
}

/// The photos shown lately, so a photo that is in two of the chosen albums isn't shown
/// twice close together.
public struct RecentPhotos: Sendable {
    /// How many photos are remembered: up to 30, and never so many that a small slideshow
    /// would have nothing left to show.
    public let capacity: Int
    private var order: [String] = []
    private var members: Set<String> = []

    /// - Parameter photoCount: How many turns a round of the slideshow has.
    public init(photoCount: Int) {
        capacity = min(30, max(0, photoCount / 2))
    }

    public func contains(_ id: String) -> Bool {
        members.contains(id)
    }

    public mutating func insert(_ id: String) {
        guard capacity > 0, !members.contains(id) else { return }
        if order.count == capacity {
            members.remove(order.removeFirst())
        }
        order.append(id)
        members.insert(id)
    }

    /// Forgets all but the photo shown last. False when there was nothing else to forget.
    public mutating func forgetAllButLast() -> Bool {
        guard order.count > 1, let last = order.last else { return false }
        order = [last]
        members = [last]
        return true
    }
}

/// How a round of the slideshow is going, which says what comes after it.
public struct SlideshowRound: Sendable {
    /// With nothing to show, how long after planning a round to plan the next one: ten
    /// minutes, by when the family may have added a photo.
    static let restWhenEmpty: TimeInterval = 600
    /// The same when photos couldn't be loaded, as while iCloud can't be reached. A minute,
    /// so the frame picks up again soon after the connection does.
    static let restWhenUnloaded: TimeInterval = 60

    private var hasShown = false
    private var hasMissed = false

    public init() {}

    /// A photo was shown.
    public mutating func showed() {
        hasShown = true
    }

    /// A photo whose turn it was couldn't be loaded.
    public mutating func missed() {
        hasMissed = true
    }

    /// Whether to plan the next round now that this one, planned at `plannedAt`, is over.
    ///
    /// Usually so. A round that showed nothing would only be followed by another like it,
    /// though, and planning one searches the library. When the photos it passed over had all
    /// been shown lately, as when two chosen albums hold the same few, they are forgotten and
    /// come round again. With none like that, the library is left alone for a while.
    public func isFollowed(plannedAt: Date, now: Date, recent: inout RecentPhotos) -> Bool {
        if hasShown || recent.forgetAllButLast() { return true }
        let rest = hasMissed ? Self.restWhenUnloaded : Self.restWhenEmpty
        // A plan from the future, as when the clock was moved back, doesn't hold it up.
        return !(0..<rest).contains(now.timeIntervalSince(plannedAt))
    }
}
