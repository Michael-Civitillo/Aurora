import Foundation
import Testing
@testable import AuroraCore

/// Numbers that never change from run to run, for the test that arranges at random.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private func row(_ parts: (Double, BoardNode)...) -> BoardNode {
    .split(.sideBySide, parts.map { BoardPart(share: $0.0, node: $0.1) })
}

private func stack(_ parts: (Double, BoardNode)...) -> BoardNode {
    .split(.stacked, parts.map { BoardPart(share: $0.0, node: $0.1) })
}

private func close(_ lhs: Double, _ rhs: Double, within tolerance: Double = 0.001) -> Bool {
    abs(lhs - rhs) <= tolerance
}

/// Whether two boards put every tile in the same place, give or take rounding.
private func sameFrames(_ lhs: [String: BoardRect], _ rhs: [String: BoardRect]) -> Bool {
    lhs.keys.sorted() == rhs.keys.sorted() && lhs.allSatisfy { id, rect in
        guard let other = rhs[id] else { return false }
        return close(rect.x, other.x) && close(rect.y, other.y) && close(rect.width, other.width) && close(rect.height, other.height)
    }
}

@Suite struct BoardArrangementTests {
    private let metrics = BoardMetrics.standard
    /// The room the tiles get on an 11-inch iPad on its side, and on a 13-inch one.
    private let board = BoardSize(width: 1146, height: 642)
    private let bigBoard = BoardSize(width: 1318, height: 850)
    private let everyTile = ["calendar", "weather", "meals", "parks", "traffic", "countdowns"]

    /// The calendar down the left, weather over meals, and three small tiles on the right.
    private var threeColumns: BoardNode {
        row(
            (1.0 / 3, .tile("calendar")),
            (1.0 / 3, stack((0.6, .tile("weather")), (0.4, .tile("meals")))),
            (1.0 / 3, stack((1.0 / 3, .tile("parks")), (1.0 / 3, .tile("traffic")), (1.0 / 3, .tile("countdowns"))))
        )
    }

    // MARK: Checks every arrangement must pass

    private func expectTidy(_ node: BoardNode, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
        func check(_ node: BoardNode, parent: BoardAxis?) {
            guard case .split(let axis, let parts) = node else { return }
            #expect(parts.count >= 2, comment, sourceLocation: sourceLocation)
            #expect(axis != parent, comment, sourceLocation: sourceLocation)
            #expect(parts.allSatisfy { $0.share > 0 && $0.share.isFinite }, comment, sourceLocation: sourceLocation)
            #expect(close(parts.reduce(0) { $0 + $1.share }, 1, within: 1e-9), comment, sourceLocation: sourceLocation)
            for part in parts {
                check(part.node, parent: axis)
            }
        }
        check(node, parent: nil)
        #expect(Set(node.tileIDs).count == node.tileIDs.count, comment, sourceLocation: sourceLocation)
    }

    /// The tiles and the gaps between them cover the board exactly, and no two tiles overlap.
    private func expectFills(_ node: BoardNode, _ size: BoardSize, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) {
        let frames = node.frames(in: size, metrics: metrics)
        #expect(frames.count == node.tileIDs.count, comment, sourceLocation: sourceLocation)
        let gaps = node.dividers(in: size, metrics: metrics).reduce(0) { $0 + $1.rect.area }
        let covered = frames.values.reduce(0) { $0 + $1.area }
        #expect(close(covered + gaps, size.width * size.height, within: 0.5), comment, sourceLocation: sourceLocation)
        let rects = frames.sorted { $0.key < $1.key }.map(\.value)
        for rect in rects {
            #expect(rect.x >= -1e-6 && rect.y >= -1e-6 && rect.maxX <= size.width + 1e-6 && rect.maxY <= size.height + 1e-6, comment, sourceLocation: sourceLocation)
            #expect(rect.width > 0 && rect.height > 0, comment, sourceLocation: sourceLocation)
        }
        for (index, first) in rects.enumerated() {
            for second in rects[(index + 1)...] {
                let overlapsAcross = first.x < second.maxX - 1e-6 && second.x < first.maxX - 1e-6
                let overlapsDown = first.y < second.maxY - 1e-6 && second.y < first.maxY - 1e-6
                #expect(!(overlapsAcross && overlapsDown), comment, sourceLocation: sourceLocation)
            }
        }
    }

    // MARK: Aurora's own layout

    @Test func theAutomaticLayoutMatchesTheColumnsAuroraHasAlwaysDrawn() throws {
        let weights = [2, 1.6, 1, 1, 1, 1]
        let node = try #require(BoardNode.automatic(ids: everyTile, weights: weights, columnCount: 3))
        expectTidy(node)
        expectFills(node, board)
        #expect(node.tileIDs == everyTile)
        #expect(node.matches(row(
            (1.0 / 3, .tile("calendar")),
            (1.0 / 3, stack((1.6 / 2.6, .tile("weather")), (1 / 2.6, .tile("meals")))),
            (1.0 / 3, stack((1.0 / 3, .tile("parks")), (1.0 / 3, .tile("traffic")), (1.0 / 3, .tile("countdowns"))))
        )))

        let frames = node.frames(in: board, metrics: metrics)
        let column = (board.width - 40) / 3
        let calendar = try #require(frames["calendar"])
        #expect(close(calendar.x, 0) && close(calendar.y, 0) && close(calendar.width, column) && close(calendar.height, board.height))
        // A column's tiles share its height, less the gaps, by weight.
        let weather = try #require(frames["weather"])
        let meals = try #require(frames["meals"])
        #expect(close(weather.x, column + 20) && close(weather.height, (board.height - 20) * 1.6 / 2.6))
        #expect(close(meals.y, weather.maxY + 20) && close(meals.maxY, board.height))
        let traffic = try #require(frames["traffic"])
        #expect(close(traffic.x, 2 * (column + 20)) && close(traffic.height, (board.height - 40) / 3) && close(traffic.maxX, board.width))
    }

    @Test func theAutomaticLayoutHandlesFewTilesAndColumns() throws {
        #expect(BoardNode.automatic(ids: [], weights: [], columnCount: 3) == nil)
        #expect(BoardNode.automatic(ids: ["calendar"], weights: [2], columnCount: 3) == .tile("calendar"))
        // One column is a plain stack, as a narrow window shows.
        let one = try #require(BoardNode.automatic(ids: ["a", "b"], weights: [1, 3], columnCount: 1))
        #expect(one.matches(stack((0.25, .tile("a")), (0.75, .tile("b")))))
        // Two tiles in three columns sit side by side.
        let two = try #require(BoardNode.automatic(ids: ["a", "b"], weights: [], columnCount: 3))
        #expect(two.matches(row((0.5, .tile("a")), (0.5, .tile("b")))))
        // The upright board uses two columns.
        let upright = try #require(BoardNode.automatic(ids: everyTile, weights: [2, 1.6, 1, 1, 1, 1], columnCount: BoardShape.tall.automaticColumns))
        #expect(upright.tileIDs == everyTile)
        expectTidy(upright)
        expectFills(upright, BoardSize(width: 786, height: 972))
    }

    @Test func theBoardsShapeFollowsItsSize() {
        #expect(BoardShape(width: 1146, height: 642) == .wide)
        #expect(BoardShape(width: 786, height: 972) == .tall)
        #expect(BoardShape(width: 800, height: 800) == .tall)
        #expect(BoardShape.wide.automaticColumns == 3)
    }

    // MARK: Sizes

    @Test func smallPartsKeepTheirSmallestSize() throws {
        let node = stack((0.9, .tile("a")), (0.05, .tile("b")), (0.05, .tile("c")))
        let frames = node.frames(in: board, metrics: metrics)
        // By share, b and c would be 30 points tall. They take 140 each, and a takes the rest.
        #expect(close(try #require(frames["b"]).height, 140))
        #expect(close(try #require(frames["c"]).height, 140))
        #expect(close(try #require(frames["a"]).height, board.height - 40 - 280))
        expectFills(node, board)
        #expect(node.fits(board, metrics: metrics))
    }

    @Test func aBoardTooSmallForItsTilesSqueezesThemAlike() throws {
        let node = stack((0.6, .tile("a")), (0.1, .tile("b")), (0.1, .tile("c")), (0.1, .tile("d")), (0.1, .tile("e")))
        #expect(!node.fits(board, metrics: metrics))
        let frames = node.frames(in: board, metrics: metrics)
        for id in ["a", "b", "c", "d", "e"] {
            #expect(close(try #require(frames[id]).height, (board.height - 80) / 5))
        }
        expectFills(node, board)
    }

    @Test func theSmallestBoardCountsGapsAndTheWiderOfStackedPieces() {
        let size = threeColumns.minSize(metrics: metrics)
        #expect(close(size.width, 3 * 280 + 40))
        // The tallest column is the one with three tiles.
        #expect(close(size.height, 3 * 140 + 40))
        #expect(threeColumns.fits(board, metrics: metrics))
        #expect(!threeColumns.fits(BoardSize(width: 800, height: 642), metrics: metrics))
        #expect(BoardNode.tile("a").minSize(metrics: metrics) == metrics.minTile)
    }

    @Test func sharesAreSharedOutInOrderWhateverTheyAre() {
        #expect(BoardNode.lengths(shares: [], minimums: [], total: 100).isEmpty)
        #expect(BoardNode.lengths(shares: [1, 1], minimums: [0, 0], total: 100) == [50, 50])
        #expect(BoardNode.lengths(shares: [3, 1], minimums: [0, 40], total: 100) == [60, 40])
        // Nothing to share out, or less than nothing.
        #expect(BoardNode.lengths(shares: [1, 1], minimums: [10, 10], total: -5) == [0, 0])
        #expect(BoardNode.lengths(shares: [1, 1], minimums: [0, 0], total: 0) == [0, 0])
        // Shares of zero fall back on an even split of what the minimums leave.
        #expect(BoardNode.lengths(shares: [0, 0], minimums: [10, 10], total: 100) == [50, 50])
    }

    // MARK: Tidying

    @Test func tidyingFoldsEmptySingleAndRepeatedPieces() throws {
        // A stack inside a stack folds into it, keeping each tile's room.
        let nested = stack((0.5, .tile("a")), (0.5, stack((0.5, .tile("b")), (0.5, .tile("c")))))
        #expect(try #require(nested.normalized()).matches(stack((0.5, .tile("a")), (0.25, .tile("b")), (0.25, .tile("c")))))
        // A split of one is just its part, and an empty split is nothing.
        #expect(BoardNode.split(.stacked, [BoardPart(share: 1, node: .tile("a"))]).normalized() == .tile("a"))
        #expect(BoardNode.split(.stacked, []).normalized() == nil)
        #expect(row((0.5, .tile("a")), (0.5, .split(.stacked, []))).normalized() == .tile("a"))
        // A tile listed twice is kept where it comes first.
        let twice = row((0.5, .tile("a")), (0.25, .tile("a")), (0.25, .tile("b")))
        #expect(try #require(twice.normalized()).matches(row((2.0 / 3, .tile("a")), (1.0 / 3, .tile("b")))))
        // Shares are made to add up to one, and one that makes no sense takes an even share.
        #expect(try #require(row((2, .tile("a")), (6, .tile("b"))).normalized()).matches(row((0.25, .tile("a")), (0.75, .tile("b")))))
        let damaged = row((0.5, .tile("a")), (.nan, .tile("b")), (-1, .tile("c")), (0.5, .tile("d")))
        let mended = try #require(damaged.normalized())
        expectTidy(mended)
        #expect(mended.matches(row((0.25, .tile("a")), (0.25, .tile("b")), (0.25, .tile("c")), (0.25, .tile("d")))))
        // A tidy arrangement is left exactly as it is.
        #expect(threeColumns.normalized() == threeColumns)
    }

    // MARK: Resizing

    @Test func draggingABarMovesOnlyItsTwoNeighbours() throws {
        let node = row((1.0 / 3, .tile("a")), (1.0 / 3, .tile("b")), (1.0 / 3, .tile("c")))
        let size = BoardSize(width: 1240, height: 600)
        let bars = node.dividers(in: size, metrics: metrics)
        #expect(bars.count == 2)
        let first = try #require(bars.first)
        #expect(first.axis == .sideBySide && first.before == ["a"] && first.after == ["b"])
        #expect(close(first.rect.x, 400) && close(first.rect.width, 20) && close(first.rect.height, 600))

        let wider = node.resizing(first, by: 55, in: size, metrics: metrics, snaps: false)
        expectTidy(wider)
        expectFills(wider, size)
        let frames = wider.frames(in: size, metrics: metrics)
        #expect(close(try #require(frames["a"]).width, 455))
        #expect(close(try #require(frames["b"]).width, 345))
        #expect(close(try #require(frames["c"]).width, 400))
        #expect(close(try #require(frames["c"]).x, 840))
    }

    @Test func aBarStopsWhenATileReachesItsSmallestSize() throws {
        let node = row((1.0 / 3, .tile("a")), (1.0 / 3, .tile("b")), (1.0 / 3, .tile("c")))
        let size = BoardSize(width: 1240, height: 600)
        let first = try #require(node.dividers(in: size, metrics: metrics).first)
        let far = node.resizing(first, by: 5000, in: size, metrics: metrics).frames(in: size, metrics: metrics)
        #expect(close(try #require(far["b"]).width, 280))
        #expect(close(try #require(far["a"]).width, 520))
        let back = node.resizing(first, by: -5000, in: size, metrics: metrics).frames(in: size, metrics: metrics)
        #expect(close(try #require(back["a"]).width, 280))
        #expect(close(try #require(back["b"]).width, 520))

        // With both neighbours at their smallest, the bar has nowhere to go.
        let tight = stack((0.5, .tile("a")), (0.5, .tile("b")))
        let small = BoardSize(width: 400, height: 300)
        let bar = try #require(tight.dividers(in: small, metrics: metrics).first)
        #expect(tight.resizing(bar, by: 40, in: small, metrics: metrics) == tight)
    }

    @Test func aBarSettlesLevelWithTheBarInTheNextColumn() throws {
        let node = row(
            (0.5, stack((0.35, .tile("a")), (0.65, .tile("b")))),
            (0.5, stack((0.6, .tile("c")), (0.4, .tile("d"))))
        )
        let bars = node.dividers(in: board, metrics: metrics)
        let left = try #require(bars.first { $0.before == ["a"] })
        let right = try #require(bars.first { $0.before == ["c"] })
        #expect(left.axis == .stacked && left.path == [0] && right.path == [1])
        // Dragged to within a few points of the left column's bar, it lines up exactly.
        let delta = left.rect.midY - right.rect.midY + 6
        let level = node.resizing(right, by: delta, in: board, metrics: metrics)
        let frames = level.frames(in: board, metrics: metrics)
        #expect(close(try #require(frames["c"]).maxY, try #require(frames["a"]).maxY))
        #expect(close(try #require(frames["d"]).y, try #require(frames["b"]).y))
        // Without settling, it stays where it was put.
        let loose = node.resizing(right, by: delta, in: board, metrics: metrics, snaps: false).frames(in: board, metrics: metrics)
        #expect(close(try #require(loose["c"]).maxY, try #require(frames["a"]).maxY + 6))
        // Farther off than the settling distance, it is left alone too.
        let far = node.resizing(right, by: delta + 20, in: board, metrics: metrics).frames(in: board, metrics: metrics)
        #expect(close(try #require(far["c"]).maxY, try #require(frames["a"]).maxY + 26))
    }

    @Test func aBarSettlesOnEvenSizes() throws {
        let node = stack((0.7, .tile("a")), (0.3, .tile("b")))
        let bar = try #require(node.dividers(in: board, metrics: metrics).first)
        let even = (board.height - 20) / 2
        let start = try #require(node.frames(in: board, metrics: metrics)["a"]).height
        let halves = node.resizing(bar, by: even - start + 7, in: board, metrics: metrics).frames(in: board, metrics: metrics)
        #expect(close(try #require(halves["a"]).height, even))
        #expect(close(try #require(halves["b"]).height, even))

        // Three columns settle on thirds.
        let columns = row((0.5, .tile("a")), (0.2, .tile("b")), (0.3, .tile("c")))
        let third = (board.width - 40) / 3
        let first = try #require(columns.dividers(in: board, metrics: metrics).first)
        let width = try #require(columns.frames(in: board, metrics: metrics)["a"]).width
        let thirds = columns.resizing(first, by: third - width - 8, in: board, metrics: metrics).frames(in: board, metrics: metrics)
        #expect(close(try #require(thirds["a"]).width, third))
    }

    @Test func aBarInsideAColumnIsFoundByItsPath() throws {
        let bars = threeColumns.dividers(in: board, metrics: metrics)
        #expect(bars.count == 5)
        #expect(Set(bars.map(\.id)).count == 5)
        let column = (board.width - 40) / 3
        let weatherBar = try #require(bars.first { $0.before == ["weather"] })
        #expect(weatherBar.path == [1] && weatherBar.index == 0 && weatherBar.axis == .stacked)
        #expect(close(weatherBar.rect.x, column + 20) && close(weatherBar.rect.width, column) && close(weatherBar.rect.height, 20))
        let columnBar = try #require(bars.first { $0.before == ["calendar"] })
        #expect(columnBar.path.isEmpty && columnBar.after == ["weather", "meals"])

        let taller = threeColumns.resizing(weatherBar, by: 33, in: board, metrics: metrics, snaps: false)
        expectTidy(taller)
        let before = threeColumns.frames(in: board, metrics: metrics)
        let after = taller.frames(in: board, metrics: metrics)
        #expect(close(try #require(after["weather"]).height, try #require(before["weather"]).height + 33))
        #expect(close(try #require(after["meals"]).height, try #require(before["meals"]).height - 33))
        for id in ["calendar", "parks", "traffic", "countdowns"] {
            #expect(after[id] == before[id])
        }
        // A bar that is not there changes nothing.
        var missing = weatherBar
        missing.path = [0]
        #expect(threeColumns.resizing(missing, by: 33, in: board, metrics: metrics) == threeColumns)
        missing.path = [7]
        #expect(threeColumns.resizing(missing, by: 33, in: board, metrics: metrics) == threeColumns)
    }

    @Test func fittingSetsSharesToTheRoomEachPartGets() throws {
        let node = stack((0.9, .tile("a")), (0.05, .tile("b")), (0.05, .tile("c")))
        let fitted = node.fitted(to: board, metrics: metrics)
        expectTidy(fitted)
        let available = board.height - 40
        #expect(fitted.matches(stack(((available - 280) / available, .tile("a")), (140 / available, .tile("b")), (140 / available, .tile("c")))))
        #expect(sameFrames(fitted.frames(in: board, metrics: metrics), node.frames(in: board, metrics: metrics)))
        // Fitting again changes nothing, and nor does fitting an arrangement with room to spare.
        #expect(fitted.fitted(to: board, metrics: metrics).matches(fitted, tolerance: 1e-12))
        #expect(threeColumns.fitted(to: board, metrics: metrics).matches(threeColumns, tolerance: 1e-12))
        // On a board too small for it, the family's shares are kept as they are.
        let cramped = stack((0.6, .tile("a")), (0.1, .tile("b")), (0.1, .tile("c")), (0.1, .tile("d")), (0.1, .tile("e")))
        #expect(cramped.fitted(to: board, metrics: metrics) == cramped)
    }

    // MARK: Moving

    @Test func takingATileAwayGivesItsRoomToItsNeighbours() throws {
        // A column left with one tile is just that tile.
        let withoutMeals = try #require(threeColumns.removing("meals"))
        expectTidy(withoutMeals)
        #expect(withoutMeals.matches(row(
            (1.0 / 3, .tile("calendar")),
            (1.0 / 3, .tile("weather")),
            (1.0 / 3, stack((1.0 / 3, .tile("parks")), (1.0 / 3, .tile("traffic")), (1.0 / 3, .tile("countdowns"))))
        )))
        // A column that goes altogether leaves the others to share the width.
        let withoutCalendar = try #require(threeColumns.removing("calendar"))
        expectTidy(withoutCalendar)
        #expect(withoutCalendar.tileIDs == ["weather", "meals", "parks", "traffic", "countdowns"])
        let frames = withoutCalendar.frames(in: board, metrics: metrics)
        #expect(close(try #require(frames["weather"]).width, (board.width - 20) / 2))
        // A stack folds into the stack around it when the row between them is gone.
        let deep = stack((0.5, .tile("a")), (0.5, row((0.5, .tile("b")), (0.5, stack((0.5, .tile("c")), (0.5, .tile("d")))))))
        #expect(try #require(deep.removing("b")).matches(stack((0.5, .tile("a")), (0.25, .tile("c")), (0.25, .tile("d")))))
        #expect(BoardNode.tile("a").removing("a") == nil)
        #expect(BoardNode.tile("a").removing("b") == .tile("a"))
        #expect(threeColumns.removing("nothing") == threeColumns)
    }

    @Test func aTileDroppedOnTheSideOfAnotherTakesHalfItsPlace() throws {
        // Countdowns under the calendar: the calendar's column becomes a stack of two.
        let under = try #require(threeColumns.placing("countdowns", beside: "calendar", on: .bottom))
        expectTidy(under)
        expectFills(under, board)
        #expect(under.matches(row(
            (1.0 / 3, stack((0.5, .tile("calendar")), (0.5, .tile("countdowns")))),
            (1.0 / 3, stack((0.6, .tile("weather")), (0.4, .tile("meals")))),
            (1.0 / 3, stack((0.5, .tile("parks")), (0.5, .tile("traffic"))))
        )))
        // Traffic to the right of weather: weather's place becomes a row inside its column.
        let beside = try #require(threeColumns.placing("traffic", beside: "weather", on: .right))
        expectTidy(beside)
        #expect(beside.matches(row(
            (1.0 / 3, .tile("calendar")),
            (1.0 / 3, stack((0.6, row((0.5, .tile("weather")), (0.5, .tile("traffic")))), (0.4, .tile("meals")))),
            (1.0 / 3, stack((0.5, .tile("parks")), (0.5, .tile("countdowns"))))
        )))
        // Into a stack, above one of its tiles: the stack stays flat, and only that tile gives up room.
        let above = try #require(threeColumns.placing("calendar", beside: "meals", on: .top))
        expectTidy(above)
        #expect(above.matches(row(
            (0.5, stack((0.6, .tile("weather")), (0.2, .tile("calendar")), (0.2, .tile("meals")))),
            (0.5, stack((1.0 / 3, .tile("parks")), (1.0 / 3, .tile("traffic")), (1.0 / 3, .tile("countdowns"))))
        )))
        // A tile not yet on the board can be placed too.
        let added = try #require(BoardNode.tile("a").placing("b", beside: "a", on: .left))
        #expect(added.matches(row((0.5, .tile("b")), (0.5, .tile("a")))))
        #expect(threeColumns.placing("meals", beside: "meals", on: .top) == nil)
        #expect(threeColumns.placing("meals", beside: "nothing", on: .top) == nil)
    }

    @Test func movingATileAlongItsColumnKeepsEverySize() throws {
        let column = stack((0.5, .tile("a")), (0.25, .tile("b")), (0.25, .tile("c")))
        #expect(try #require(column.placing("c", beside: "a", on: .top)) == stack((0.25, .tile("c")), (0.5, .tile("a")), (0.25, .tile("b"))))
        #expect(try #require(column.placing("a", beside: "c", on: .bottom)) == stack((0.25, .tile("b")), (0.25, .tile("c")), (0.5, .tile("a"))))
        // Put back where it already is, nothing changes.
        #expect(try #require(column.placing("b", beside: "a", on: .bottom)) == column)
        // Sideways, it is a move like any other: a takes half of c's place.
        let sideways = try #require(column.placing("a", beside: "c", on: .left))
        #expect(sideways.matches(stack((0.5, .tile("b")), (0.5, row((0.5, .tile("a")), (0.5, .tile("c")))))))
        // Tiles in the same column, deeper in the board, are found.
        let moved = try #require(threeColumns.placing("countdowns", beside: "parks", on: .top))
        #expect(moved.tileIDs == ["calendar", "weather", "meals", "countdowns", "parks", "traffic"])
        #expect(moved.frames(in: board, metrics: metrics).values.map(\.area).sorted() == threeColumns.frames(in: board, metrics: metrics).values.map(\.area).sorted())
    }

    @Test func aTileCanRunAlongAWholeSideOfTheBoard() throws {
        // One more column among the columns takes an even share.
        let left = try #require(threeColumns.placing("meals", alongBoard: .left))
        expectTidy(left)
        #expect(left.matches(row(
            (0.25, .tile("meals")),
            (0.25, .tile("calendar")),
            (0.25, .tile("weather")),
            (0.25, stack((1.0 / 3, .tile("parks")), (1.0 / 3, .tile("traffic")), (1.0 / 3, .tile("countdowns"))))
        )))
        // Across the top of the columns, it takes a third of the height.
        let top = try #require(threeColumns.placing("meals", alongBoard: .top))
        expectTidy(top)
        expectFills(top, board)
        guard case .split(.stacked, let parts) = top else {
            Issue.record("A row across the top should make the board a stack")
            return
        }
        #expect(parts.count == 2 && parts[0].node == .tile("meals") && close(parts[0].share, 1.0 / 3))
        // A third would leave the column of three tiles too short, so the row takes what that column can spare.
        let frame = try #require(top.frames(in: board, metrics: metrics)["meals"])
        #expect(close(frame.width, board.width) && close(frame.y, 0) && close(frame.height, board.height - 20 - (3 * 140 + 40)))
        let roomy = try #require(top.frames(in: bigBoard, metrics: metrics)["meals"])
        #expect(close(roomy.height, (bigBoard.height - 20) / 3))
        let bottom = try #require(threeColumns.placing("meals", alongBoard: .bottom))
        #expect(bottom.tileIDs.last == "meals")
        // Two tiles share the board evenly.
        #expect(try #require(row((0.8, .tile("a")), (0.2, .tile("b"))).placing("a", alongBoard: .bottom)).matches(stack((0.5, .tile("b")), (0.5, .tile("a")))))
        #expect(BoardNode.tile("a").placing("a", alongBoard: .top) == .tile("a"))
    }

    @Test func twoTilesTradePlacesAndSizes() {
        let swapped = threeColumns.swapping("calendar", "traffic")
        expectTidy(swapped)
        #expect(swapped.tileIDs == ["traffic", "weather", "meals", "parks", "calendar", "countdowns"])
        let before = threeColumns.frames(in: board, metrics: metrics)
        let after = swapped.frames(in: board, metrics: metrics)
        #expect(after["traffic"] == before["calendar"])
        #expect(after["calendar"] == before["traffic"])
        #expect(after["meals"] == before["meals"])
        #expect(threeColumns.swapping("calendar", "nothing").tileIDs.first == "nothing")
        #expect(threeColumns.applying(.swap("nothing"), moving: "calendar") == nil)
        #expect(threeColumns.applying(.swap("calendar"), moving: "calendar") == nil)
        #expect(threeColumns.applying(.beside("weather", .top), moving: "nothing") == nil)
        #expect(threeColumns.applying(.alongBoard(.top), moving: "nothing") == nil)
    }

    // MARK: Letting go of a dragged tile

    @Test func theMiddleOfATileTradesPlacesAndItsSidesTakeHalf() throws {
        let frames = threeColumns.frames(in: board, metrics: metrics)
        let weather = try #require(frames["weather"])

        let middle = try #require(threeColumns.landing(for: "parks", at: BoardPoint(x: weather.midX, y: weather.midY), in: board, metrics: metrics))
        #expect(middle.drop == .swap("weather"))
        #expect(middle.frame == weather)
        #expect(middle.arrangement == threeColumns.swapping("parks", "weather"))

        // Near the top of weather, parks goes above it, in the same column.
        let top = try #require(threeColumns.landing(for: "parks", at: BoardPoint(x: weather.midX, y: weather.y + 60), in: board, metrics: metrics))
        #expect(top.drop == .beside("weather", .top))
        expectTidy(top.arrangement)
        expectFills(top.arrangement, board)
        #expect(top.arrangement.tileIDs == ["calendar", "parks", "weather", "meals", "traffic", "countdowns"])
        #expect(close(top.frame.x, weather.x) && close(top.frame.y, 0) && close(top.frame.width, weather.width))
        #expect(top.frame == top.arrangement.frames(in: board, metrics: metrics)["parks"])

        let bottom = try #require(threeColumns.landing(for: "parks", at: BoardPoint(x: weather.midX, y: weather.maxY - 30), in: board, metrics: metrics))
        #expect(bottom.drop == .beside("weather", .bottom))

        // Halving weather's width would leave two tiles too narrow to use, so they trade places instead.
        let side = try #require(threeColumns.landing(for: "parks", at: BoardPoint(x: weather.x + 30, y: weather.midY), in: board, metrics: metrics))
        #expect(side.drop == .swap("weather"))
        // On a bigger iPad there is room, and parks takes the left half.
        let bigWeather = try #require(threeColumns.frames(in: bigBoard, metrics: metrics)["weather"])
        let wide = row((0.6, .tile("weather")), (0.4, stack((0.5, .tile("parks")), (0.5, .tile("meals")))))
        let wideWeather = try #require(wide.frames(in: bigBoard, metrics: metrics)["weather"])
        let roomy = try #require(wide.landing(for: "parks", at: BoardPoint(x: wideWeather.x + 40, y: wideWeather.midY), in: bigBoard, metrics: metrics))
        #expect(roomy.drop == .beside("weather", .left))
        #expect(bigWeather.width > 280)
    }

    @Test func lettingGoOverTheTilesOwnPlaceChangesNothing() throws {
        let frames = threeColumns.frames(in: board, metrics: metrics)
        let parks = try #require(frames["parks"])
        #expect(threeColumns.landing(for: "parks", at: BoardPoint(x: parks.midX, y: parks.midY), in: board, metrics: metrics) == nil)
        // Nor does a drop that would put it back exactly where it is.
        let traffic = try #require(frames["traffic"])
        #expect(threeColumns.landing(for: "parks", at: BoardPoint(x: traffic.midX, y: traffic.y + 10), in: board, metrics: metrics)?.drop == .swap("traffic"))
        #expect(threeColumns.landing(for: "nothing", at: BoardPoint(x: 10, y: 10), in: board, metrics: metrics) == nil)
        #expect(BoardNode.tile("a").landing(for: "a", at: BoardPoint(x: 10, y: 10), in: board, metrics: metrics) == nil)
    }

    @Test func theEdgeOfTheBoardRunsATileAlongThatSide() throws {
        // Across the top: allowed, since the tallest column still fits beneath it.
        let top = try #require(threeColumns.landing(for: "meals", at: BoardPoint(x: 600, y: 6), in: board, metrics: metrics))
        #expect(top.drop == .alongBoard(.top))
        #expect(close(top.frame.width, board.width) && close(top.frame.y, 0))
        expectFills(top.arrangement, board)
        #expect(top.arrangement.fits(board, metrics: metrics))

        // A fourth column does not fit an 11-inch iPad, so the tile under the finger is used:
        // halving the calendar would not fit either, so the two trade places.
        let left = try #require(threeColumns.landing(for: "meals", at: BoardPoint(x: 6, y: 300), in: board, metrics: metrics))
        #expect(left.drop == .swap("calendar"))
        // A 13-inch iPad has room for the column.
        let roomy = try #require(threeColumns.landing(for: "meals", at: BoardPoint(x: 6, y: 300), in: bigBoard, metrics: metrics))
        #expect(roomy.drop == .alongBoard(.left))
        #expect(close(roomy.frame.x, 0) && close(roomy.frame.height, bigBoard.height) && close(roomy.frame.width, (bigBoard.width - 60) / 4))
        // A finger dragged past the board counts as at its edge.
        let beyond = try #require(threeColumns.landing(for: "meals", at: BoardPoint(x: 600, y: -80), in: board, metrics: metrics))
        #expect(beyond.drop == .alongBoard(.top))
        // The calendar already runs down the left side, so there is nothing to offer at its own edge.
        #expect(threeColumns.landing(for: "calendar", at: BoardPoint(x: 6, y: 300), in: board, metrics: metrics) == nil)
    }

    @Test func aPointInAGapBelongsToTheNearestTile() throws {
        let frames = threeColumns.frames(in: board, metrics: metrics)
        let calendar = try #require(frames["calendar"])
        // Just right of the calendar, in the gap before weather's column: nearer the calendar.
        let landing = try #require(threeColumns.landing(for: "parks", at: BoardPoint(x: calendar.maxX + 4, y: 320), in: board, metrics: metrics))
        #expect(landing.drop == .swap("calendar"))
    }

    @Test func aBoardAlreadyTooSmallStillLetsTilesMove() throws {
        let small = BoardSize(width: 700, height: 400)
        #expect(!threeColumns.fits(small, metrics: metrics))
        let weather = try #require(threeColumns.frames(in: small, metrics: metrics)["weather"])
        let landing = try #require(threeColumns.landing(for: "parks", at: BoardPoint(x: weather.midX, y: weather.y + weather.height * 0.2), in: small, metrics: metrics))
        #expect(landing.drop == .beside("weather", .top))
        // Right at the top of the board, it runs across the top instead.
        #expect(threeColumns.landing(for: "parks", at: BoardPoint(x: weather.midX, y: 5), in: small, metrics: metrics)?.drop == .alongBoard(.top))
    }

    // MARK: Keeping up with Settings

    @Test func switchedOffTilesLeaveAndNewOnesHalveTheRoomiestTile() throws {
        let fewer = try #require(threeColumns.reconciled(with: ["calendar", "weather", "parks", "countdowns"], in: board, metrics: metrics))
        expectTidy(fewer)
        #expect(fewer.matches(row(
            (1.0 / 3, .tile("calendar")),
            (1.0 / 3, .tile("weather")),
            (1.0 / 3, stack((0.5, .tile("parks")), (0.5, .tile("countdowns"))))
        )))
        // Switched back on, meals takes the lower half of a full-height tile. Of the two
        // the same size, the later in reading order gives up the room.
        let again = try #require(fewer.reconciled(with: ["calendar", "weather", "parks", "countdowns", "meals"], in: board, metrics: metrics))
        expectTidy(again)
        expectFills(again, board)
        #expect(again.matches(row(
            (1.0 / 3, .tile("calendar")),
            (1.0 / 3, stack((0.5, .tile("weather")), (0.5, .tile("meals")))),
            (1.0 / 3, stack((0.5, .tile("parks")), (0.5, .tile("countdowns"))))
        )))
        // A wide tile is halved side by side.
        let wide = stack((0.5, .tile("a")), (0.5, row((0.5, .tile("b")), (0.5, .tile("c")))))
        let widened = try #require(wide.reconciled(with: ["a", "b", "c", "d"], in: board, metrics: metrics))
        #expect(widened.matches(stack((0.5, row((0.5, .tile("a")), (0.5, .tile("d")))), (0.5, row((0.5, .tile("b")), (0.5, .tile("c")))))))
        // Unchanged when it already holds exactly these tiles, in any order.
        #expect(threeColumns.reconciled(with: everyTile.reversed(), in: board, metrics: metrics) == threeColumns)
        #expect(threeColumns.reconciled(with: [], in: board, metrics: metrics) == nil)
        // Every tile switched off and others on: the board is built afresh.
        let fresh = try #require(threeColumns.reconciled(with: ["x", "y", "x"], in: board, metrics: metrics))
        expectTidy(fresh)
        #expect(Set(fresh.tileIDs) == ["x", "y"])
    }

    // MARK: Saving

    @Test func arrangementsAreSavedAsReadableJSON() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let node = row((0.4, .tile("calendar")), (0.6, stack((0.5, .tile("weather")), (0.5, .tile("meals")))))
        let json = try #require(String(data: try encoder.encode(node), encoding: .utf8))
        #expect(json == #"{"axis":"sideBySide","parts":[{"share":0.4,"tile":"calendar"},{"axis":"stacked","parts":[{"share":0.5,"tile":"weather"},{"share":0.5,"tile":"meals"}],"share":0.6}]}"#)
        #expect(try JSONDecoder().decode(BoardNode.self, from: Data(json.utf8)) == node)
        #expect(try JSONDecoder().decode(BoardNode.self, from: try encoder.encode(threeColumns)) == threeColumns)
        // A part saved without its share takes an even one.
        let bare = try JSONDecoder().decode(BoardNode.self, from: Data(#"{"axis":"stacked","parts":[{"tile":"a"},{"tile":"b"}]}"#.utf8))
        #expect(try #require(bare.normalized()).matches(stack((0.5, .tile("a")), (0.5, .tile("b")))))
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(BoardNode.self, from: Data(#"{"axis":"diagonal","parts":[]}"#.utf8))
        }
    }

    @Test func boardSettingsSurviveOlderAndDamagedFiles() throws {
        // A file from before the board could be arranged.
        let older = try JSONDecoder().decode(HubSettings.self, from: Data(#"{"themeID":"lagoon"}"#.utf8))
        #expect(older.board == BoardSettings())
        #expect(!older.board.isCustomized && !older.board.isLocked)

        var settings = HubSettings()
        settings.board.wide = threeColumns
        settings.board.listHeights = ["calendar": .tallest, "meals": .short]
        settings.board.isLocked = true
        let data = try JSONEncoder().encode(settings)
        let loaded = try JSONDecoder().decode(HubSettings.self, from: data)
        #expect(loaded == settings)
        #expect(loaded.board[.wide] == threeColumns && loaded.board[.tall] == nil && loaded.board.isCustomized)

        // An arrangement that cannot be read is dropped; the rest of the settings load.
        let damaged = #"{"themeID":"candy","board":{"wide":{"axis":"diagonal","parts":7},"tall":{"axis":"stacked","parts":[{"share":3,"tile":"a"},{"share":1,"tile":"b"},{"share":1,"tile":"a"}]},"listHeights":{"meals":"enormous"},"isLocked":"yes"}}"#
        let mended = try JSONDecoder().decode(HubSettings.self, from: Data(damaged.utf8))
        #expect(mended.themeID == "candy")
        #expect(mended.board.wide == nil)
        // The upright arrangement is tidied as it loads: the repeated tile goes, and shares add up to one.
        #expect(try #require(mended.board.tall).matches(stack((0.75, .tile("a")), (0.25, .tile("b")))))
        #expect(mended.board.listHeights.isEmpty && !mended.board.isLocked)

        var board = BoardSettings()
        board[.tall] = .tile("a")
        #expect(board.tall == .tile("a") && board.wide == nil && board.isCustomized)
        board[.wide] = .tile("b")
        board[.tall] = nil
        #expect(board.wide == .tile("b") && board.tall == nil)
    }

    // MARK: The list on a phone

    @Test func listHeightsMatchTheHeightsThePhoneHasAlwaysUsed() {
        // The list used to be 120 points plus 150 for each unit of weight, from 1 to 2.
        for weight in [1.0, 1.6, 2.0] {
            #expect(TileHeight(weight: weight).points == 120 + 150 * weight)
        }
        #expect(TileHeight(weight: 1) == .medium && TileHeight(weight: 1.6) == .tall && TileHeight(weight: 2) == .taller)
        #expect(TileHeight(weight: 0.5) == .short && TileHeight(weight: 3) == .tallest)
        #expect(TileHeight.allCases.map(\.points) == TileHeight.allCases.map(\.points).sorted())
        #expect(Set(TileHeight.allCases.map(\.title)).count == TileHeight.allCases.count)
    }

    @Test func tilesMoveUpAndDownTheListPastSwitchedOffOnes() {
        var settings = HubSettings(modules: [
            ModuleSlot(id: "a"), ModuleSlot(id: "b", isEnabled: false), ModuleSlot(id: "c"), ModuleSlot(id: "d"),
        ])
        #expect(!settings.canMoveModule("a", by: -1) && settings.canMoveModule("a", by: 1))
        #expect(settings.canMoveModule("d", by: -1) && !settings.canMoveModule("d", by: 1))
        #expect(!settings.canMoveModule("b", by: 1) && !settings.canMoveModule("nothing", by: 1) && !settings.canMoveModule("a", by: 0))

        settings.moveModule("a", by: 1)
        #expect(settings.enabledModuleIDs == ["c", "a", "d"])
        #expect(settings.modules.map(\.id) == ["b", "c", "a", "d"])
        settings.moveModule("d", by: -1)
        #expect(settings.enabledModuleIDs == ["c", "d", "a"])
        // At either end, and for a tile that is not there, nothing moves.
        let before = settings
        settings.moveModule("c", by: -1)
        settings.moveModule("a", by: 1)
        settings.moveModule("nothing", by: 1)
        settings.moveModule("d", by: 0)
        #expect(settings == before)
        // Stepping over a switched-off tile on the way up.
        var other = HubSettings(modules: [ModuleSlot(id: "a"), ModuleSlot(id: "b", isEnabled: false), ModuleSlot(id: "c")])
        other.moveModule("c", by: -1)
        #expect(other.modules.map(\.id) == ["c", "a", "b"])
    }

    @Test func arrangingTheBoardSetsTheOrderOfTheList() {
        var settings = HubSettings(modules: [
            ModuleSlot(id: "a"), ModuleSlot(id: "b", isEnabled: false), ModuleSlot(id: "c"), ModuleSlot(id: "d"),
        ])
        settings.orderModules(first: ["d", "nothing", "a", "c"])
        #expect(settings.modules.map(\.id) == ["d", "a", "c", "b"])
        #expect(settings.modules.first { $0.id == "b" }?.isEnabled == false)
        settings.orderModules(first: [])
        #expect(settings.modules.map(\.id) == ["d", "a", "c", "b"])
    }

    // MARK: Anything a family might do

    @Test func whateverIsDraggedTheBoardStaysWhole() throws {
        var random = SplitMix64(state: 20_261_203)
        let sizes = [board, bigBoard, BoardSize(width: 786, height: 972), BoardSize(width: 976, height: 1180)]
        for size in sizes {
            var node = try #require(BoardNode.automatic(ids: everyTile, weights: [2, 1.6, 1, 1, 1, 1], columnCount: BoardShape(width: size.width, height: size.height).automaticColumns))
            for step in 0..<400 {
                let note: Comment = "step \(step) on \(Int(size.width))×\(Int(size.height)): \(node)"
                switch Int.random(in: 0..<10, using: &random) {
                case 0..<5:
                    // Drag a tile somewhere and let go.
                    let id = everyTile[Int.random(in: 0..<everyTile.count, using: &random)]
                    let point = BoardPoint(
                        x: Double.random(in: -40...(size.width + 40), using: &random),
                        y: Double.random(in: -40...(size.height + 40), using: &random)
                    )
                    if let landing = node.landing(for: id, at: point, in: size, metrics: metrics) {
                        #expect(landing.frame == landing.arrangement.frames(in: size, metrics: metrics)[id], note)
                        #expect(landing.arrangement.fits(size, metrics: metrics) || !node.fits(size, metrics: metrics), note)
                        node = landing.arrangement.fitted(to: size, metrics: metrics)
                    }
                case 5..<9:
                    // Drag a bar.
                    let bars = node.dividers(in: size, metrics: metrics)
                    guard !bars.isEmpty else { continue }
                    let bar = bars[Int.random(in: 0..<bars.count, using: &random)]
                    let before = node.frames(in: size, metrics: metrics)
                    node = node.resizing(bar, by: Double.random(in: -400...400, using: &random), in: size, metrics: metrics, snaps: Bool.random(using: &random))
                    // Only the tiles on either side of the bar change.
                    let after = node.frames(in: size, metrics: metrics)
                    for id in everyTile where !bar.before.contains(id) && !bar.after.contains(id) {
                        let was = try #require(before[id]), now = try #require(after[id])
                        #expect(close(was.x, now.x) && close(was.y, now.y) && close(was.width, now.width) && close(was.height, now.height), note)
                    }
                default:
                    // Switch a tile off and on again in Settings.
                    let id = everyTile[Int.random(in: 0..<everyTile.count, using: &random)]
                    let without = try #require(node.reconciled(with: everyTile.filter { $0 != id }, in: size, metrics: metrics))
                    #expect(!without.contains(id), note)
                    expectTidy(without, note)
                    node = try #require(without.reconciled(with: everyTile, in: size, metrics: metrics))
                }
                expectTidy(node, note)
                expectFills(node, size, note)
                #expect(Set(node.tileIDs) == Set(everyTile), note)
                if node.fits(size, metrics: metrics) {
                    for rect in node.frames(in: size, metrics: metrics).values {
                        #expect(rect.width >= metrics.minTile.width - 0.01 && rect.height >= metrics.minTile.height - 0.01, note)
                    }
                }
                // Saved and loaded, it is the same arrangement.
                if step % 40 == 0 {
                    let loaded = try JSONDecoder().decode(BoardNode.self, from: try JSONEncoder().encode(node))
                    #expect(loaded.matches(node, tolerance: 1e-9), note)
                }
            }
        }
    }
}
