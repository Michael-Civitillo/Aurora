import Foundation

// MARK: Measurements

/// Which way the pieces of a split lie.
public enum BoardAxis: String, Codable, Sendable {
    /// Next to each other, left to right.
    case sideBySide
    /// One above the other, top to bottom.
    case stacked
}

/// A side of a tile, or of the whole board.
public enum BoardEdge: String, Sendable, CaseIterable {
    case top
    case bottom
    case left
    case right

    /// The way two pieces lie when one sits on this side of the other.
    public var axis: BoardAxis {
        self == .left || self == .right ? .sideBySide : .stacked
    }

    /// True for the sides that come first in reading order: the top and the left.
    public var comesFirst: Bool {
        self == .top || self == .left
    }
}

/// A width and height on the home board, in points.
public struct BoardSize: Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    public func length(along axis: BoardAxis) -> Double {
        axis == .sideBySide ? width : height
    }
}

/// A place on the home board, measured from the top-left corner of its tiles.
public struct BoardPoint: Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A rectangle on the home board.
public struct BoardRect: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var area: Double { width * height }

    public func contains(_ point: BoardPoint) -> Bool {
        point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }

    /// How far a point is from the rectangle. Zero inside it.
    public func distance(to point: BoardPoint) -> Double {
        let dx = max(x - point.x, 0, point.x - maxX)
        let dy = max(y - point.y, 0, point.y - maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    func start(along axis: BoardAxis) -> Double {
        axis == .sideBySide ? x : y
    }

    func length(along axis: BoardAxis) -> Double {
        axis == .sideBySide ? width : height
    }
}

/// The measurements arranging the board works with, in points.
public struct BoardMetrics: Hashable, Sendable {
    /// The gap between tiles.
    public var spacing: Double
    /// The smallest a tile can be made. Smaller than this, a tile has no room to say anything.
    public var minTile: BoardSize
    /// How close to the board's edge a dragged tile comes before it runs along that whole side.
    public var edgeZone: Double
    /// How close a bar comes to a tidy place before it settles there.
    public var snapDistance: Double

    public init(spacing: Double = 20, minTile: BoardSize = BoardSize(width: 280, height: 140), edgeZone: Double = 28, snapDistance: Double = 10) {
        self.spacing = spacing
        self.minTile = minTile
        self.edgeZone = edgeZone
        self.snapDistance = snapDistance
    }

    public static let standard = BoardMetrics()
}

/// The two shapes an iPad's board takes. Each keeps an arrangement of its own, since a
/// layout made for a wide screen does not suit a tall one.
public enum BoardShape: String, Codable, Sendable, CaseIterable {
    /// Wider than it is tall, as on an iPad on its side.
    case wide
    /// Taller than it is wide, as on an upright iPad.
    case tall

    public init(width: Double, height: Double) {
        self = width > height ? .wide : .tall
    }

    /// The columns Aurora uses when it lays the tiles out itself.
    public var automaticColumns: Int {
        self == .wide ? 3 : 2
    }
}

// MARK: Arrangement

/// How tiles share the home board: one tile, or pieces lying side by side or stacked,
/// each of them a tile or a split of its own.
///
/// Three columns are a side-by-side split of three stacks. A wide tile above two
/// narrow ones is a stack of a tile and a side-by-side split. Every arrangement fills
/// the board, with no holes and no overlaps, whatever is moved or resized.
///
/// Arrangements are kept tidy: a split has at least two parts, a part is never a split
/// lying the same way as its parent, and a split's shares add up to one.
public enum BoardNode: Hashable, Sendable {
    /// A tile, by its module's identifier.
    case tile(String)
    case split(BoardAxis, [BoardPart])
}

/// One piece of a split, and its share of the split's length.
public struct BoardPart: Hashable, Sendable {
    public var share: Double
    public var node: BoardNode

    public init(share: Double, node: BoardNode) {
        self.share = share
        self.node = node
    }
}

/// A bar between two pieces of a split. Dragging it gives one piece more room and the
/// other less.
public struct BoardDivider: Identifiable, Hashable, Sendable {
    /// The way down the arrangement to the bar's split: which part to enter at each level.
    public var path: [Int]
    /// The bar sits after this part of the split.
    public var index: Int
    /// The way the bar moves: sideways between pieces side by side, up and down between stacked ones.
    public var axis: BoardAxis
    /// The gap the bar sits in.
    public var rect: BoardRect
    /// The tiles in the piece before the bar, and in the piece after it.
    public var before: [String]
    public var after: [String]

    public var id: String {
        path.map(String.init).joined(separator: ".") + ":\(index)"
    }
}

/// Where a dragged tile can be let go.
public enum BoardDrop: Hashable, Sendable {
    /// On the middle of another tile: the two trade places and sizes.
    case swap(String)
    /// On one side of another tile: it takes that half of the other tile's place.
    case beside(String, BoardEdge)
    /// At the edge of the board: it runs along that whole side.
    case alongBoard(BoardEdge)
}

/// What letting go of a dragged tile would do.
public struct BoardLanding: Hashable, Sendable {
    public var drop: BoardDrop
    /// The arrangement once the tile lands.
    public var arrangement: BoardNode
    /// The tile's place in that arrangement.
    public var frame: BoardRect
}

extension BoardNode {
    // MARK: Reading

    /// The tiles in reading order: across pieces side by side, and down stacked ones.
    public var tileIDs: [String] {
        switch self {
        case .tile(let id): [id]
        case .split(_, let parts): parts.flatMap { $0.node.tileIDs }
        }
    }

    public func contains(_ id: String) -> Bool {
        switch self {
        case .tile(let own): own == id
        case .split(_, let parts): parts.contains { $0.node.contains(id) }
        }
    }

    /// Whether two arrangements place the same tiles the same way, give or take rounding.
    public func matches(_ other: BoardNode, tolerance: Double = 1e-6) -> Bool {
        switch (self, other) {
        case (.tile(let lhs), .tile(let rhs)):
            return lhs == rhs
        case (.split(let lhsAxis, let lhs), .split(let rhsAxis, let rhs)):
            return lhsAxis == rhsAxis && lhs.count == rhs.count && zip(lhs, rhs).allSatisfy {
                abs($0.share - $1.share) <= tolerance && $0.node.matches($1.node, tolerance: tolerance)
            }
        default:
            return false
        }
    }

    // MARK: Tidying

    /// The same arrangement, tidied: empty splits dropped, a split of one replaced by its
    /// part, a split inside another lying the same way folded into it, a tile listed twice
    /// kept once, and shares made to add up to one. Nil when no tile is left.
    public func normalized() -> BoardNode? {
        var seen = Set<String>()
        return normalized(seen: &seen)
    }

    private func normalized(seen: inout Set<String>) -> BoardNode? {
        switch self {
        case .tile(let id):
            return seen.insert(id).inserted ? self : nil
        case .split(let axis, let parts):
            // A share that makes no sense, as a damaged file might hold, takes an even one.
            let sound = parts.map(\.share).filter { $0.isFinite && $0 > 0 }
            let even = sound.isEmpty ? 1 : sound.reduce(0, +) / Double(sound.count)
            var flat: [BoardPart] = []
            for part in parts {
                guard let node = part.node.normalized(seen: &seen) else { continue }
                let share = part.share.isFinite && part.share > 0 ? part.share : even
                if case .split(let inner, let innerParts) = node, inner == axis {
                    flat += innerParts.map { BoardPart(share: $0.share * share, node: $0.node) }
                } else {
                    flat.append(BoardPart(share: share, node: node))
                }
            }
            guard flat.count > 1 else { return flat.first?.node }
            let total = flat.reduce(0) { $0 + $1.share }
            if abs(total - 1) < 1e-12 { return .split(axis, flat) }
            return .split(axis, flat.map { BoardPart(share: $0.share / total, node: $0.node) })
        }
    }

    // MARK: Aurora's own layout

    /// The arrangement Aurora chooses when the family has not made one: columns of even
    /// width, the tiles shared out so no column is much fuller than the others, and each
    /// tile as tall as its weight asks.
    public static func automatic(ids: [String], weights: [Double], columnCount: Int) -> BoardNode? {
        let weights = ids.indices.map { $0 < weights.count ? max(weights[$0], 0.01) : 1 }
        let columns = BoardLayout.columns(for: Array(ids.indices), weights: weights, columnCount: columnCount)
        let parts = columns.map { column in
            BoardPart(share: 1, node: .split(.stacked, column.map { BoardPart(share: weights[$0], node: .tile(ids[$0])) }))
        }
        return BoardNode.split(.sideBySide, parts).normalized()
    }

    // MARK: Sizes

    /// The least room the arrangement needs along one direction for every tile to keep
    /// its smallest size.
    func minLength(along axis: BoardAxis, metrics: BoardMetrics) -> Double {
        switch self {
        case .tile:
            return metrics.minTile.length(along: axis)
        case .split(let own, let parts):
            let lengths = parts.map { $0.node.minLength(along: axis, metrics: metrics) }
            if own == axis {
                return lengths.reduce(0, +) + metrics.spacing * Double(max(parts.count - 1, 0))
            }
            return lengths.max() ?? 0
        }
    }

    /// The smallest board the arrangement fits on with every tile at least its smallest size.
    public func minSize(metrics: BoardMetrics = .standard) -> BoardSize {
        BoardSize(
            width: minLength(along: .sideBySide, metrics: metrics),
            height: minLength(along: .stacked, metrics: metrics)
        )
    }

    /// Whether every tile can have at least its smallest size on a board this big.
    public func fits(_ size: BoardSize, metrics: BoardMetrics = .standard) -> Bool {
        let needed = minSize(metrics: metrics)
        return needed.width <= size.width + 0.5 && needed.height <= size.height + 0.5
    }

    /// Shares `total` out among the parts of a split by their shares, with no part
    /// shorter than its minimum. The parts that would fall short take their minimum, and
    /// the rest share what is left. When even the minimums do not fit, every part is
    /// squeezed alike.
    static func lengths(shares: [Double], minimums: [Double], total: Double) -> [Double] {
        let count = shares.count
        guard count > 0 else { return [] }
        let total = max(total, 0)
        let needed = minimums.reduce(0, +)
        if needed >= total {
            return needed > 0 ? minimums.map { $0 / needed * total } : Array(repeating: total / Double(count), count: count)
        }
        var lengths = Array(repeating: 0.0, count: count)
        var isFree = Array(repeating: true, count: count)
        var remaining = total
        while true {
            let free = (0..<count).filter { isFree[$0] }
            guard !free.isEmpty else { break }
            let freeShares = free.reduce(0) { $0 + shares[$1] }
            var short: [Int] = []
            for index in free {
                let length = freeShares > 0 ? shares[index] / freeShares * remaining : remaining / Double(free.count)
                lengths[index] = length
                if length < minimums[index] { short.append(index) }
            }
            if short.isEmpty { break }
            for index in short {
                lengths[index] = minimums[index]
                remaining -= minimums[index]
                isFree[index] = false
            }
        }
        return lengths
    }

    /// The rectangles the parts of a split get inside `rect`.
    private static func rects(for parts: [BoardPart], axis: BoardAxis, in rect: BoardRect, metrics: BoardMetrics) -> [BoardRect] {
        let gaps = metrics.spacing * Double(max(parts.count - 1, 0))
        let lengths = lengths(
            shares: parts.map(\.share),
            minimums: parts.map { $0.node.minLength(along: axis, metrics: metrics) },
            total: rect.length(along: axis) - gaps
        )
        var rects: [BoardRect] = []
        var offset = rect.start(along: axis)
        for length in lengths {
            rects.append(
                axis == .sideBySide
                    ? BoardRect(x: offset, y: rect.y, width: length, height: rect.height)
                    : BoardRect(x: rect.x, y: offset, width: rect.width, height: length)
            )
            offset += length + metrics.spacing
        }
        return rects
    }

    private static func whole(_ size: BoardSize) -> BoardRect {
        BoardRect(x: 0, y: 0, width: size.width, height: size.height)
    }

    /// Where each tile sits on a board of the given size.
    public func frames(in size: BoardSize, metrics: BoardMetrics = .standard) -> [String: BoardRect] {
        var frames: [String: BoardRect] = [:]
        place(in: Self.whole(size), metrics: metrics) { frames[$0] = $1 }
        return frames
    }

    private func place(in rect: BoardRect, metrics: BoardMetrics, tile: (String, BoardRect) -> Void) {
        switch self {
        case .tile(let id):
            tile(id, rect)
        case .split(let axis, let parts):
            for (part, partRect) in zip(parts, Self.rects(for: parts, axis: axis, in: rect, metrics: metrics)) {
                part.node.place(in: partRect, metrics: metrics, tile: tile)
            }
        }
    }

    /// The bars between pieces, each in the gap it can be dragged along.
    public func dividers(in size: BoardSize, metrics: BoardMetrics = .standard) -> [BoardDivider] {
        var found: [BoardDivider] = []
        collectDividers(path: [], in: Self.whole(size), metrics: metrics, into: &found)
        return found
    }

    private func collectDividers(path: [Int], in rect: BoardRect, metrics: BoardMetrics, into found: inout [BoardDivider]) {
        guard case .split(let axis, let parts) = self else { return }
        let rects = Self.rects(for: parts, axis: axis, in: rect, metrics: metrics)
        for index in parts.indices {
            if index + 1 < parts.count {
                let gap = axis == .sideBySide
                    ? BoardRect(x: rects[index].maxX, y: rect.y, width: metrics.spacing, height: rect.height)
                    : BoardRect(x: rect.x, y: rects[index].maxY, width: rect.width, height: metrics.spacing)
                found.append(BoardDivider(
                    path: path,
                    index: index,
                    axis: axis,
                    rect: gap,
                    before: parts[index].node.tileIDs,
                    after: parts[index + 1].node.tileIDs
                ))
            }
            parts[index].node.collectDividers(path: path + [index], in: rects[index], metrics: metrics, into: &found)
        }
    }

    /// The same arrangement with each share set to the room its part really gets on a
    /// board this size, where a small part was held at its smallest size.
    public func fitted(to size: BoardSize, metrics: BoardMetrics = .standard) -> BoardNode {
        fitted(in: Self.whole(size), metrics: metrics)
    }

    private func fitted(in rect: BoardRect, metrics: BoardMetrics) -> BoardNode {
        guard case .split(let axis, var parts) = self else { return self }
        let rects = Self.rects(for: parts, axis: axis, in: rect, metrics: metrics)
        let lengths = rects.map { $0.length(along: axis) }
        let total = lengths.reduce(0, +)
        let needed = parts.reduce(0) { $0 + $1.node.minLength(along: axis, metrics: metrics) }
        for index in parts.indices {
            // On a board too small for it, the split is squeezed, which says nothing
            // about the shares the family chose.
            if total > 0, needed < total { parts[index].share = lengths[index] / total }
            parts[index].node = parts[index].node.fitted(in: rects[index], metrics: metrics)
        }
        return .split(axis, parts)
    }

    // MARK: Resizing

    /// Drags a bar by `delta` points: the piece before it grows by that much and the one
    /// after it shrinks, neither past its smallest size. Near a tidy place, such as even
    /// halves or level with a bar in the next column, the bar settles there.
    ///
    /// Pass a bar from `dividers(in:metrics:)` of this arrangement, and the distance
    /// dragged since the drag began.
    public func resizing(_ divider: BoardDivider, by delta: Double, in size: BoardSize, metrics: BoardMetrics = .standard, snaps: Bool = true) -> BoardNode {
        var targets: [Double] = []
        if snaps {
            // Bars inside the two pieces being resized move with them, so they are no guide.
            let inside = [divider.path + [divider.index], divider.path + [divider.index + 1]]
            for other in dividers(in: size, metrics: metrics) where other.axis == divider.axis && other.id != divider.id {
                if inside.contains(where: { other.path.starts(with: $0) }) { continue }
                targets.append(other.axis == .sideBySide ? other.rect.midX : other.rect.midY)
            }
        }
        return resizing(path: divider.path[...], index: divider.index, by: delta, in: Self.whole(size), metrics: metrics, snaps: snaps, targets: targets)
    }

    private func resizing(path: ArraySlice<Int>, index: Int, by delta: Double, in rect: BoardRect, metrics: BoardMetrics, snaps: Bool, targets: [Double]) -> BoardNode {
        guard case .split(let axis, var parts) = self else { return self }
        let rects = Self.rects(for: parts, axis: axis, in: rect, metrics: metrics)
        if let next = path.first {
            guard parts.indices.contains(next) else { return self }
            parts[next].node = parts[next].node.resizing(path: path.dropFirst(), index: index, by: delta, in: rects[next], metrics: metrics, snaps: snaps, targets: targets)
            return .split(axis, parts)
        }
        guard index >= 0, index + 1 < parts.count else { return self }
        var lengths = rects.map { $0.length(along: axis) }
        let minimums = parts.map { $0.node.minLength(along: axis, metrics: metrics) }
        let pair = lengths[index] + lengths[index + 1]
        let shortest = minimums[index]
        let longest = pair - minimums[index + 1]
        // With both pieces at their smallest, there is nothing to give either way.
        guard longest > shortest else { return self }

        var wanted = lengths[index] + delta
        if snaps {
            let start = rects[index].start(along: axis)
            let centre = start + wanted + metrics.spacing / 2
            // Even halves, thirds and quarters of the split, and all its parts alike.
            var tidy = targets
            for count in Set([2, 3, 4, parts.count]).sorted() {
                for step in 1..<count {
                    tidy.append(rect.start(along: axis) + Double(step) * (rect.length(along: axis) + metrics.spacing) / Double(count) - metrics.spacing / 2)
                }
            }
            if let nearest = tidy.min(by: { abs($0 - centre) < abs($1 - centre) }), abs(nearest - centre) <= metrics.snapDistance {
                wanted = nearest - metrics.spacing / 2 - start
            }
        }
        lengths[index] = min(max(wanted, shortest), longest)
        lengths[index + 1] = pair - lengths[index]
        let total = lengths.reduce(0, +)
        guard total > 0 else { return self }
        for position in parts.indices {
            parts[position].share = lengths[position] / total
        }
        return .split(axis, parts)
    }

    // MARK: Moving

    /// The arrangement without a tile. Its neighbours take up its room. Nil when it was the only tile.
    public func removing(_ id: String) -> BoardNode? {
        switch self {
        case .tile(let own):
            return own == id ? nil : self
        case .split(let axis, let parts):
            let kept = parts.compactMap { part in
                part.node.removing(id).map { BoardPart(share: part.share, node: $0) }
            }
            return BoardNode.split(axis, kept).normalized()
        }
    }

    /// Two tiles trade places, each taking the other's size.
    public func swapping(_ first: String, _ second: String) -> BoardNode {
        switch self {
        case .tile(let id):
            return .tile(id == first ? second : id == second ? first : id)
        case .split(let axis, let parts):
            return .split(axis, parts.map { BoardPart(share: $0.share, node: $0.node.swapping(first, second)) })
        }
    }

    /// Puts a tile on one side of another, taking that half of the other's place.
    ///
    /// Two tiles that already sit in the same row or column, moved along it, only change
    /// order and keep their sizes. Nil when `target` is not on the board, or is the tile itself.
    public func placing(_ id: String, beside target: String, on edge: BoardEdge) -> BoardNode? {
        guard id != target, contains(target) else { return nil }
        if let reordered = reordering(id, beside: target, on: edge) { return reordered }
        guard let rest = contains(id) ? removing(id) : self else { return nil }
        return rest.splitting(target, with: id, on: edge).normalized()
    }

    private func reordering(_ id: String, beside target: String, on edge: BoardEdge) -> BoardNode? {
        guard case .split(let axis, var parts) = self else { return nil }
        if axis == edge.axis,
           let from = parts.firstIndex(where: { $0.node == .tile(id) }),
           parts.contains(where: { $0.node == .tile(target) }) {
            let moved = parts.remove(at: from)
            guard let anchor = parts.firstIndex(where: { $0.node == .tile(target) }) else { return nil }
            parts.insert(moved, at: edge.comesFirst ? anchor : anchor + 1)
            return .split(axis, parts)
        }
        for index in parts.indices {
            if let changed = parts[index].node.reordering(id, beside: target, on: edge) {
                parts[index].node = changed
                return .split(axis, parts)
            }
        }
        return nil
    }

    private func splitting(_ target: String, with id: String, on edge: BoardEdge) -> BoardNode {
        switch self {
        case .tile(let own):
            guard own == target else { return self }
            let new = BoardPart(share: 0.5, node: .tile(id))
            let old = BoardPart(share: 0.5, node: self)
            return .split(edge.axis, edge.comesFirst ? [new, old] : [old, new])
        case .split(let axis, let parts):
            return .split(axis, parts.map { BoardPart(share: $0.share, node: $0.node.splitting(target, with: id, on: edge)) })
        }
    }

    /// Runs a tile along one whole side of the board: a new column at the left or right,
    /// or a new row across the top or bottom.
    public func placing(_ id: String, alongBoard edge: BoardEdge) -> BoardNode? {
        guard let rest = contains(id) ? removing(id) : self else { return .tile(id) }
        let new: BoardPart
        let others: [BoardPart]
        if case .split(let axis, let parts) = rest, axis == edge.axis {
            // One more column among the columns: it takes an even share, and the rest
            // keep their proportions.
            let share = 1 / Double(parts.count + 1)
            new = BoardPart(share: share, node: .tile(id))
            others = parts.map { BoardPart(share: $0.share * (1 - share), node: $0.node) }
        } else {
            // A row across columns, or a column beside rows: a third of the board, or
            // half when there is only one other tile.
            let share: Double
            if case .tile = rest { share = 0.5 } else { share = 1.0 / 3 }
            new = BoardPart(share: share, node: .tile(id))
            others = [BoardPart(share: 1 - share, node: rest)]
        }
        return BoardNode.split(edge.axis, edge.comesFirst ? [new] + others : others + [new]).normalized()
    }

    /// The arrangement after `id` is let go on `drop`. Nil when the drop makes no sense
    /// for this arrangement.
    public func applying(_ drop: BoardDrop, moving id: String) -> BoardNode? {
        switch drop {
        case .swap(let other):
            return id != other && contains(id) && contains(other) ? swapping(id, other) : nil
        case .beside(let target, let edge):
            return contains(id) ? placing(id, beside: target, on: edge) : nil
        case .alongBoard(let edge):
            return contains(id) ? placing(id, alongBoard: edge) : nil
        }
    }

    /// What letting go of tile `id` at `point` would do, or nil when it would change
    /// nothing, as over the tile's own place.
    ///
    /// Near the board's edge the tile runs along that whole side. Over another tile, the
    /// middle trades places with it, and nearer a side takes that half of its place. A
    /// drop that would leave a tile smaller than its smallest size is not offered; the
    /// two trade places instead.
    public func landing(for id: String, at point: BoardPoint, in size: BoardSize, metrics: BoardMetrics = .standard) -> BoardLanding? {
        guard contains(id) else { return nil }
        let frames = frames(in: size, metrics: metrics)
        guard frames.count > 1 else { return nil }
        // A board already too small for its tiles cannot be made to fit by refusing drops.
        let mustFit = fits(size, metrics: metrics)
        let point = BoardPoint(x: min(max(point.x, 0), size.width), y: min(max(point.y, 0), size.height))

        func landing(_ drop: BoardDrop) -> BoardLanding? {
            guard let result = applying(drop, moving: id), !result.matches(self) else { return nil }
            guard !mustFit || result.fits(size, metrics: metrics) else { return nil }
            guard let frame = result.frames(in: size, metrics: metrics)[id] else { return nil }
            return BoardLanding(drop: drop, arrangement: result, frame: frame)
        }

        // The nearest edge of the board, when the point is right up against one.
        let edges: [(BoardEdge, Double)] = [
            (.left, point.x), (.right, size.width - point.x), (.top, point.y), (.bottom, size.height - point.y),
        ]
        if let nearest = edges.min(by: { $0.1 < $1.1 }), nearest.1 <= metrics.edgeZone, let found = landing(.alongBoard(nearest.0)) {
            return found
        }

        // The tile under the point, or the nearest one when the point is in a gap.
        let order = tileIDs
        guard let target = order.min(by: { (frames[$0]?.distance(to: point) ?? .infinity) < (frames[$1]?.distance(to: point) ?? .infinity) }),
              target != id, let frame = frames[target], frame.width > 0, frame.height > 0
        else { return nil }
        let across = min(max((point.x - frame.x) / frame.width, 0), 1)
        let down = min(max((point.y - frame.y) / frame.height, 0), 1)
        let fromSide = min(across, 1 - across)
        let fromEnd = min(down, 1 - down)
        if fromSide < 0.3 || fromEnd < 0.3 {
            let edge: BoardEdge = fromSide < fromEnd ? (across < 0.5 ? .left : .right) : (down < 0.5 ? .top : .bottom)
            if let found = landing(.beside(target, edge)) { return found }
        }
        return landing(.swap(target))
    }

    // MARK: Keeping up with Settings

    /// The arrangement with exactly the tiles in `ids`: tiles switched off are taken
    /// out, and tiles switched on since are given half of the roomiest tile's place.
    /// Nil when no tile is left.
    public func reconciled(with ids: [String], in size: BoardSize, metrics: BoardMetrics = .standard) -> BoardNode? {
        let wanted = Set(ids)
        var node = normalized()
        for id in node?.tileIDs ?? [] where !wanted.contains(id) {
            node = node?.removing(id)
        }
        var seen = Set<String>()
        for id in ids where seen.insert(id).inserted {
            guard let current = node else {
                node = .tile(id)
                continue
            }
            if !current.contains(id) {
                node = current.adding(id, in: size, metrics: metrics)
            }
        }
        return node
    }

    /// Makes room for a new tile by halving the biggest one, across whichever way leaves
    /// both halves the better shape.
    private func adding(_ id: String, in size: BoardSize, metrics: BoardMetrics) -> BoardNode {
        let frames = frames(in: size, metrics: metrics)
        // Among tiles of one size, the later in reading order gives up the room.
        var biggest: (id: String, rect: BoardRect)?
        for tile in tileIDs {
            guard let rect = frames[tile] else { continue }
            if let current = biggest, rect.area < current.rect.area - 1e-6 { continue }
            biggest = (tile, rect)
        }
        guard let biggest else { return .tile(id) }
        let sideways = biggest.rect.width / max(metrics.minTile.width, 1) >= biggest.rect.height / max(metrics.minTile.height, 1)
        return placing(id, beside: biggest.id, on: sideways ? .right : .bottom) ?? self
    }
}

// MARK: Saving

extension BoardNode: Codable {
    private enum CodingKeys: String, CodingKey {
        case tile, axis, parts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let tile = try container.decodeIfPresent(String.self, forKey: .tile) {
            self = .tile(tile)
        } else {
            self = .split(
                try container.decode(BoardAxis.self, forKey: .axis),
                try container.decode([BoardPart].self, forKey: .parts)
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .tile(let id):
            try container.encode(id, forKey: .tile)
        case .split(let axis, let parts):
            try container.encode(axis, forKey: .axis)
            try container.encode(parts, forKey: .parts)
        }
    }
}

/// A part is saved as its node with the share alongside: `{"share": 0.4, "tile": "calendar"}`.
extension BoardPart: Codable {
    private enum CodingKeys: String, CodingKey {
        case share
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        share = (try? container.decodeIfPresent(Double.self, forKey: .share)) ?? 1
        node = try BoardNode(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(share, forKey: .share)
        try node.encode(to: encoder)
    }
}

// MARK: The list on a phone

/// How tall a tile is in the list a phone shows, where tiles stack and the list scrolls.
public enum TileHeight: String, Codable, Sendable, CaseIterable {
    case short
    case medium
    case tall
    case taller
    case tallest

    /// The height a tile takes when the family has not chosen one, from the weight its
    /// module asks for: small tiles are medium, the weather tall, the calendar taller.
    public init(weight: Double) {
        switch weight {
        case ..<0.75: self = .short
        case ..<1.3: self = .medium
        case ..<1.8: self = .tall
        case ..<2.5: self = .taller
        default: self = .tallest
        }
    }

    /// The tile's height in points.
    public var points: Double {
        switch self {
        case .short: 195
        case .medium: 270
        case .tall: 360
        case .taller: 420
        case .tallest: 570
        }
    }

    public var title: String {
        switch self {
        case .short: "Short"
        case .medium: "Medium"
        case .tall: "Tall"
        case .taller: "Taller"
        case .tallest: "Tallest"
        }
    }
}

// MARK: Settings

/// How the family arranged the home board.
public struct BoardSettings: Hashable, Codable, Sendable {
    /// The arrangement of a wide board, as on an iPad on its side. Nil leaves the layout to Aurora.
    public var wide: BoardNode?
    /// The arrangement of a tall board, as on an upright iPad. Nil leaves the layout to Aurora.
    public var tall: BoardNode?
    /// Heights chosen for tiles in the list a phone shows, by module identifier.
    public var listHeights: [String: TileHeight]
    /// Stops touch and hold from arranging, so little hands cannot move the tiles.
    public var isLocked: Bool

    public init(wide: BoardNode? = nil, tall: BoardNode? = nil, listHeights: [String: TileHeight] = [:], isLocked: Bool = false) {
        self.wide = wide
        self.tall = tall
        self.listHeights = listHeights
        self.isLocked = isLocked
    }

    enum CodingKeys: String, CodingKey {
        case wide, tall, listHeights, isLocked
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // An arrangement that cannot be read is dropped, and Aurora lays the board out itself.
        wide = container.value(.wide, default: BoardNode?.none)?.normalized()
        tall = container.value(.tall, default: BoardNode?.none)?.normalized()
        listHeights = container.value(.listHeights, default: [:])
        isLocked = container.value(.isLocked, default: false)
    }

    public subscript(shape: BoardShape) -> BoardNode? {
        get { shape == .wide ? wide : tall }
        set {
            if shape == .wide {
                wide = newValue
            } else {
                tall = newValue
            }
        }
    }

    /// True when the family has arranged anything themselves.
    public var isCustomized: Bool {
        wide != nil || tall != nil || !listHeights.isEmpty
    }
}
