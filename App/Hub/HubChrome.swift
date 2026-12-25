import AuroraCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// MARK: Night dimming

private struct NightDimming: ViewModifier {
    @Environment(HubModel.self) private var hub

    func body(content: Content) -> some View {
        content.overlay {
            Color.black
                .opacity(hub.isDimmed ? hub.settings.hubMode.nightDimming : 0)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 1.2), value: hub.isDimmed)
        }
    }
}

extension View {
    /// Darkens the view at night until someone touches the screen.
    func nightDimming() -> some View {
        modifier(NightDimming())
    }
}

// MARK: Touch observing

/// Reports every touch anywhere in the window without consuming it.
///
/// The hub uses this to know when someone is at the screen: touches wake a dimmed
/// display and restart the countdown that returns to the home board.
struct TouchObserver: UIViewRepresentable {
    let onTouch: () -> Void

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.isUserInteractionEnabled = false
        view.onTouch = onTouch
        return view
    }

    func updateUIView(_ view: ObserverView, context: Context) {
        view.onTouch = onTouch
    }

    final class ObserverView: UIView {
        var onTouch: (() -> Void)?
        private var recognizer: PassiveTouchRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let recognizer {
                recognizer.view?.removeGestureRecognizer(recognizer)
                self.recognizer = nil
            }
            guard let window else { return }
            let recognizer = PassiveTouchRecognizer(target: nil, action: nil)
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.onTouch = { [weak self] in self?.onTouch?() }
            window.addGestureRecognizer(recognizer)
            self.recognizer = recognizer
        }
    }
}

/// Sees touches begin, then fails at once so no other gesture is affected.
private final class PassiveTouchRecognizer: UIGestureRecognizer {
    var onTouch: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?()
        state = .failed
    }
}

// MARK: Shared pieces

/// "Updated 3 min ago", a spinner before the first load, or what went wrong.
struct FreshnessLabel: View {
    let updated: Date?
    let problem: String?
    /// On a tile, nothing shows while the data is younger than this, so the board only
    /// mentions freshness when something is old or wrong.
    var quietFor: TimeInterval?
    /// The room to leave above the label. A label that keeps quiet takes none, so a tile's
    /// rows have the whole tile until there is something to say.
    var gapAbove: CGFloat = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            if let quietFor, problem == nil, let updated, timeline.date.timeIntervalSince(updated) < quietFor {
                EmptyView()
            } else {
                label(now: timeline.date)
                    .padding(.top, gapAbove)
            }
        }
    }

    private func label(now: Date) -> some View {
        HStack(spacing: 6) {
            if let problem {
                Image(systemName: "wifi.exclamationmark")
                Text(updated.map { "\(problem) Last updated \(RelativeAge.text(from: $0, to: now))." } ?? problem)
            } else if let updated {
                Image(systemName: "arrow.triangle.2.circlepath")
                Text("Updated \(RelativeAge.text(from: updated, to: now))")
            } else {
                ProgressView()
                    .controlSize(.small)
                Text("Loading…")
            }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.subdued)
        .lineLimit(2)
    }
}

/// A tile's rows. When they all fit they are shown as they are. When they don't, they
/// scroll, and the bottom edge fades to say there are more.
struct TileRows<Rows: View>: View {
    private let rows: Rows

    init(@ViewBuilder rows: () -> Rows) {
        self.rows = rows()
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows
            ScrollView {
                rows
                    .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .fadesBottomEdge()
        }
    }
}

extension View {
    /// Fades the top edge of a list, so rows scroll out of sight softly under whatever sits
    /// above it, rather than being cut in a line. The rest of the list shows to the edges
    /// of the screen, as it does without this.
    ///
    /// - Parameter coversTopSafeArea: True for a list that scrolls under the status bar,
    ///   which is then part of the fade.
    func fadesTopEdge(_ height: CGFloat = 12, coversTopSafeArea: Bool = false) -> some View {
        mask {
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    // Under the status bar, rows are gone by the time they reach its clock.
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: coversTopSafeArea ? 0.5 : 0),
                            .init(color: .black, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: height + (coversTopSafeArea ? proxy.safeAreaInsets.top : 0))
                    Color.black
                }
                .ignoresSafeArea(edges: coversTopSafeArea ? .all : [.horizontal, .bottom])
            }
        }
    }

    /// Fades the bottom edge of a scrolling tile, so a row cut off by the tile's edge
    /// reads as "there is more" rather than as a mistake.
    func fadesBottomEdge(_ height: CGFloat = 28) -> some View {
        mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: height)
            }
        }
    }
}

/// Lays its views out in a row, moving to a new line when the row is full, as words
/// wrap in a sentence. Rows of pills use it, so they fit a phone as well as an iPad.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0, x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// A small rounded label, used for hints and chips.
struct Pill: View {
    let text: String
    var symbol: String?
    var color: Color = .gray

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
            }
            Text(text)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(color.opacity(0.18), in: Capsule())
        .foregroundStyle(.ink(color))
    }
}
