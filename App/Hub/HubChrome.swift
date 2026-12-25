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

/// A tile's rows. When they all fit they are shown as they are. When they don't, they are
/// drawn tighter, and scroll if need be, with the bottom edge faded to say there are more.
///
/// The closure is told when to draw tight rows, for a tile that can say less in each to fit
/// more of them. A tile whose rows are as short as they get can ignore it.
struct TileRows<Rows: View>: View {
    private let rows: (_ isTight: Bool) -> Rows

    init(@ViewBuilder rows: @escaping (_ isTight: Bool) -> Rows) {
        self.rows = rows
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows(false)
            rows(true)
            ScrollView {
                rows(true)
                    .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .fadesBottomEdge()
        }
    }
}

/// Facts on one line, as many as it has room for. The last ones are left out whole, where a
/// plain text would shrink or stop in the middle of one, so put the ones that matter first.
struct FactsThatFit: View {
    let facts: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: facts.count, through: 1, by: -1)), id: \.self) { count in
                Text(FactLine.text(Array(facts.prefix(count))))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    // One fact that is still too long keeps its end, where a show's time is.
                    .truncationMode(.middle)
            }
        }
    }
}

// MARK: Larger text

extension View {
    /// For a part of the screen whose size is fixed, such as the board, a month's days or a
    /// row of hours. Its text grows to the largest of the ordinary sizes, which is as much as
    /// it holds, and no further. The accessibility sizes are for reading at length, which is
    /// done on the screens that scroll, and those follow them all the way.
    func capsTextSize() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

extension EnvironmentValues {
    /// True at the accessibility text sizes on a phone, or in any window as narrow. Words need
    /// the whole width there, so what is side by side elsewhere goes one above the other.
    var stacksForText: Bool {
        dynamicTypeSize.isAccessibilitySize && horizontalSizeClass == .compact
    }
}

/// A badge with words beside it, or above them where the words need the whole width.
struct BadgeRow<Badge: View, Words: View>: View {
    @Environment(\.stacksForText) private var isStacked
    private let spacing: CGFloat
    private let badge: Badge
    private let words: Words

    init(spacing: CGFloat, @ViewBuilder badge: () -> Badge, @ViewBuilder words: () -> Words) {
        self.spacing = spacing
        self.badge = badge()
        self.words = words()
    }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: spacing))
        layout {
            badge
            words
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: Notices

extension View {
    /// The shape of every notice across the top of the home board, such as a storm warning
    /// or tonight's pick: two lines of text on a band of color. It fills the height it is
    /// given, so two that share a row match, whatever they say.
    func noticeCard(_ fill: some View, glow: Color) -> some View {
        frame(minHeight: 44, maxHeight: .infinity)
            .padding(.vertical, 12)
            .background { fill.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)) }
            .shadow(color: glow.opacity(0.35), radius: 14, y: 6)
    }
}

/// The notices across the top of a wide board. On an iPad on its side two share a row, to
/// leave the tiles their height, and an odd one out has the first row to itself.
struct NoticeStack: View {
    let notices: [AnyView]
    let perRow: Int

    var body: some View {
        if !notices.isEmpty {
            VStack(spacing: 12) {
                ForEach(NoticeRows.rows(count: notices.count, perRow: perRow), id: \.self) { row in
                    HStack(spacing: 12) {
                        ForEach(row, id: \.self) { index in
                            notices[index]
                                .frame(maxWidth: .infinity)
                        }
                    }
                    // As tall as the tallest of them, and no taller.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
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
    /// reads as "there is more" rather than as a mistake. On a short tile the fade is
    /// short too, or it would dim the only row there is.
    func fadesBottomEdge() -> some View {
        mask {
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: min(28, proxy.size.height * 0.16))
                }
            }
        }
    }
}

extension View {
    /// The capsule behind each choice in a row of them, such as the parks' tabs: frosted, and
    /// filled with color on the one that is picked. The color goes over the frost rather than
    /// in its place, so the capsule doesn't blink out for a moment between the two.
    func choiceCapsule(isPicked: Bool, color: PaletteColor = .grape) -> some View {
        background {
            Capsule().fill(.regularMaterial)
            Capsule().fill(Color(color)).opacity(isPicked ? 1 : 0)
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
