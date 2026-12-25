import AuroraCore
import Observation
import SwiftUI

extension BoardRect {
    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

/// A drag under way on the board. It is kept apart from the board's own state, so
/// following a finger redraws only the marker under it and not every tile.
@MainActor
@Observable
final class BoardDrag {
    /// The tile being moved, if any.
    var tileID: String?
    /// Where the finger is, measured from the board's top-left corner.
    var point = CGPoint.zero
    /// What letting go now would do.
    var landing: BoardLanding?
    /// The bar being dragged, if any.
    var barID: String?
    /// The arrangement as the bar is dragged, before it is saved.
    var resized: BoardNode?

    func clear() {
        tileID = nil
        landing = nil
        barID = nil
        resized = nil
    }
}

/// The tiles on an iPad's home board, each in the place the family gave it, or the
/// place Aurora chose.
///
/// While the family arranges the board, a tile dragged onto another trades places
/// with it or takes half its room, a tile dragged to the board's edge runs along that
/// whole side, and the bars between tiles drag to resize them. `BoardNode` in
/// AuroraCore works out where everything goes; this view draws it and follows the finger.
struct BoardCanvas: View {
    @Environment(HubModel.self) private var hub
    /// Whether the board is wide or tall. Each shape keeps an arrangement of its own.
    let shape: BoardShape
    @State private var drag = BoardDrag()
    /// True while a finger is dragging. It goes back to false by itself however the drag ends,
    /// a call or a system gesture that takes the touch over included.
    @GestureState private var isDragging = false

    /// Drags are measured from the board's top-left corner, wherever their tile is.
    private static let space = NamedCoordinateSpace.named("board")

    var body: some View {
        GeometryReader { proxy in
            let size = BoardSize(width: Double(proxy.size.width), height: Double(proxy.size.height))
            if let saved = hub.arrangement(for: shape, in: size) {
                board(saved: saved, size: size)
            }
        }
        // A drag cut short leaves nothing behind: when the photo frame starts, when the board
        // is turned, or when the system takes the touch over, which `onEnded` never hears of.
        .onChange(of: hub.isArranging) { drag.clear() }
        .onChange(of: shape) { drag.clear() }
        .onChange(of: isDragging) { _, isDragging in
            if !isDragging { drag.clear() }
        }
    }

    private func board(saved: BoardNode, size: BoardSize) -> some View {
        // While a bar is dragged the tiles follow it, before anything is saved.
        let shown = drag.resized ?? saved
        let frames = shown.frames(in: size)
        let isArranging = hub.isArranging
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(shown.tileIDs, id: \.self) { id in
                if let module = hub.module(id), let frame = frames[id] {
                    tile(module, frame: frame.cgRect, saved: saved, size: size)
                }
            }
            if isArranging {
                LandingMarker(drag: drag, titles: titles)
                ForEach(shown.dividers(in: size)) { divider in
                    bar(divider, saved: saved, size: size)
                }
                DragChip(drag: drag)
            }
        }
        .coordinateSpace(Self.space)
        .animation(.snappy(duration: 0.3), value: isArranging)
    }

    private var titles: [String: String] {
        var titles: [String: String] = [:]
        for module in hub.modules {
            titles[module.id] = module.title
        }
        return titles
    }

    private func title(_ id: String) -> String {
        hub.module(id)?.title ?? id
    }

    // MARK: Tiles

    private func tile(_ module: any HubModule, frame: CGRect, saved: BoardNode, size: BoardSize) -> some View {
        let isArranging = hub.isArranging
        let isMoving = drag.tileID == module.id
        return TileCard(module: module)
            // While arranging, a touch on a tile moves it, so nothing inside it responds.
            .allowsHitTesting(!isArranging)
            .accessibilityHidden(isArranging)
            .opacity(isMoving ? 0.35 : 1)
            .overlay {
                if isArranging {
                    TileGrip(tint: module.tint)
                        .gesture(moveGesture(module.id, saved: saved, size: size))
                        .accessibilityElement()
                        .accessibilityLabel("\(module.title) tile")
                        .accessibilityHint("Drag to move it, or use the actions to trade places with another tile.")
                        .accessibilityActions {
                            tradeActions(for: module.id, saved: saved, size: size)
                        }
                        .accessibilityIdentifier("arrange-\(module.id)")
                }
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }

    /// Follows the finger and shows where the tile would land. Letting go puts it there.
    private func moveGesture(_ id: String, saved: BoardNode, size: BoardSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: Self.space)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                let point = BoardPoint(x: Double(value.location.x), y: Double(value.location.y))
                let landing = saved.landing(for: id, at: point, in: size)
                if drag.tileID != id { drag.tileID = id }
                drag.point = value.location
                if drag.landing != landing { drag.landing = landing }
            }
            .onEnded { _ in
                let landing = drag.tileID == id ? drag.landing : nil
                withAnimation(.snappy(duration: 0.35)) {
                    if let landing {
                        hub.setArrangement(landing.arrangement.fitted(to: size), for: shape)
                    }
                    drag.tileID = nil
                    drag.landing = nil
                }
            }
    }

    /// VoiceOver cannot drag a tile, so each tile offers to trade places with the others.
    private func tradeActions(for id: String, saved: BoardNode, size: BoardSize) -> some View {
        ForEach(saved.tileIDs.filter { $0 != id }, id: \.self) { other in
            Button("Trade places with \(title(other))") {
                hub.setArrangement(saved.swapping(id, other).fitted(to: size), for: shape)
            }
        }
    }

    // MARK: Bars

    /// The bar in the gap between two pieces of the board. Dragging it resizes them.
    private func bar(_ divider: BoardDivider, saved: BoardNode, size: BoardSize) -> some View {
        let isSideways = divider.axis == .sideBySide
        let gap = divider.rect.cgRect
        let isActive = drag.barID == divider.id
        // The bar answers a touch a little beyond the gap it sits in, so a finger can find it.
        let reach: CGFloat = 12
        let touchWidth = gap.width + (isSideways ? reach * 2 : 0)
        let touchHeight = gap.height + (isSideways ? 0 : reach * 2)
        let thickness: CGFloat = isActive ? 8 : 6
        let length: CGFloat = 52
        let color = isActive ? Color(PaletteColor.grape) : Color.primary.opacity(0.5)
        return Capsule()
            .fill(color)
            .frame(width: isSideways ? thickness : length, height: isSideways ? length : thickness)
            .frame(width: touchWidth, height: touchHeight)
            .contentShape(Rectangle())
            .gesture(barGesture(divider, saved: saved, size: size))
            .accessibilityElement()
            .accessibilityLabel(barLabel(divider))
            .accessibilityHint("Swipe up or down to resize the tiles on either side.")
            .accessibilityAdjustableAction { direction in
                nudge(divider, direction: direction, saved: saved, size: size)
            }
            .accessibilityIdentifier("board-bar-\(divider.id)")
            .position(x: gap.midX, y: gap.midY)
    }

    private func barGesture(_ divider: BoardDivider, saved: BoardNode, size: BoardSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: Self.space)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                // The distance is measured from where the bar was when the drag began.
                guard let start = saved.dividers(in: size).first(where: { $0.id == divider.id }) else { return }
                let distance = start.axis == .sideBySide ? value.translation.width : value.translation.height
                if drag.barID != divider.id { drag.barID = divider.id }
                drag.resized = saved.resizing(start, by: Double(distance), in: size)
            }
            .onEnded { _ in
                if let resized = drag.resized {
                    hub.setArrangement(resized.fitted(to: size), for: shape)
                }
                drag.resized = nil
                drag.barID = nil
            }
    }

    /// Moves a bar one step for VoiceOver, which cannot drag it.
    private func nudge(_ divider: BoardDivider, direction: AccessibilityAdjustmentDirection, saved: BoardNode, size: BoardSize) {
        let step: Double
        switch direction {
        case .increment: step = 40
        case .decrement: step = -40
        @unknown default: return
        }
        guard let bar = saved.dividers(in: size).first(where: { $0.id == divider.id }) else { return }
        hub.setArrangement(saved.resizing(bar, by: step, in: size, snaps: false).fitted(to: size), for: shape)
    }

    private func barLabel(_ divider: BoardDivider) -> String {
        let before = divider.before.map { title($0) }.joined(separator: ", ")
        let after = divider.after.map { title($0) }.joined(separator: ", ")
        return "Bar between \(before) and \(after)"
    }
}

/// What a tile wears while the board is arranged: a dashed outline, and a grip in its corner.
private struct TileGrip: View {
    let tint: PaletteColor

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        shape
            .strokeBorder(Color(tint), style: StrokeStyle(lineWidth: 2, dash: [9, 7]))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.headline.weight(.bold))
                    .frame(width: 40, height: 40)
                    .background(.regularMaterial, in: Circle())
                    .overlay {
                        Circle().strokeBorder(Color(tint), lineWidth: 1.5)
                    }
                    .padding(14)
            }
            // The whole tile can be picked up, not only its outline.
            .contentShape(shape)
    }
}

/// Lights up the place a dragged tile would take, and says what letting go would do.
private struct LandingMarker: View {
    let drag: BoardDrag
    let titles: [String: String]

    var body: some View {
        if let landing = drag.landing {
            let frame = landing.frame.cgRect
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            let color = Color(PaletteColor.grape)
            shape
                .fill(color.opacity(0.35))
                .overlay {
                    shape.strokeBorder(color, lineWidth: 3)
                }
                .overlay {
                    Text(caption(for: landing.drop))
                        .font(.headline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(8)
                }
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .animation(.snappy(duration: 0.2), value: landing.frame)
        }
    }

    private func name(_ id: String) -> String {
        titles[id] ?? id
    }

    private func caption(for drop: BoardDrop) -> String {
        switch drop {
        case .swap(let other):
            return "Trade places with \(name(other))"
        case .beside(let other, let edge):
            switch edge {
            case .top: return "Above \(name(other))"
            case .bottom: return "Below \(name(other))"
            case .left: return "Left of \(name(other))"
            case .right: return "Right of \(name(other))"
            }
        case .alongBoard(let edge):
            switch edge {
            case .top: return "Across the top"
            case .bottom: return "Across the bottom"
            case .left: return "Down the left side"
            case .right: return "Down the right side"
            }
        }
    }
}

/// The name of the tile being moved, riding just above the finger.
private struct DragChip: View {
    @Environment(HubModel.self) private var hub
    let drag: BoardDrag

    var body: some View {
        if let id = drag.tileID, let module = hub.module(id) {
            HStack(spacing: 10) {
                IconChip(symbol: module.symbol, tint: module.tint, size: 32)
                Text(module.title)
                    .font(.headline)
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color(module.tint), lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
            .fixedSize()
            .position(x: drag.point.x, y: drag.point.y - 44)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
