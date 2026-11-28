import AuroraCore
import SwiftUI

/// The screen the hub rests on: the clock and date on top, tiles beneath. On an iPad the
/// tiles share the screen; on a phone, or any narrow window, they stack in a list to scroll.
struct HomeBoardView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .compact {
                compactBoard
            } else {
                regularBoard
            }
        }
        // The photo frame and night clock cover the board, so its sky holds still under them.
        .background(AuroraBackground(theme: hub.theme, isPaused: hub.idleScreen != .none))
    }

    // MARK: Narrow screens

    private var compactBoard: some View {
        ScrollView {
            VStack(spacing: 16) {
                CompactHeader()
                ForEach(Array(banners.enumerated()), id: \.offset) { _, banner in
                    banner
                }
                let ids = hub.enabledModules.map { $0.id }
                if ids.isEmpty {
                    emptyBoard
                        .frame(height: 320)
                }
                ForEach(ids, id: \.self) { id in
                    if let module = hub.module(id) {
                        TileCard(module: module)
                            .frame(height: Self.compactHeight(forWeight: module.boardWeight))
                            // A tile that scrolled inside the list would catch the thumb that
                            // means to scroll the list. Its screen shows the rest.
                            .scrollDisabled(true)
                    }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
        // The list is pulled down to fetch everything again.
        .refreshable { await hub.refreshAll() }
    }

    /// A tile's height in the list: taller for the tiles that list more, such as the calendar.
    static func compactHeight(forWeight weight: Double) -> CGFloat {
        CGFloat(120 + 150 * min(max(weight, 1), 2))
    }

    // MARK: Wide screens

    private var regularBoard: some View {
        GeometryReader { proxy in
            let count = columnCount(for: proxy.size)
            if count == 1 {
                // One column would squeeze every tile into the window's height, so a narrow
                // iPad window gets the list to scroll instead.
                compactBoard
            } else {
                let modules = hub.enabledModules
                let columns = BoardLayout.columns(
                    for: modules.map { $0.id },
                    weights: modules.map { $0.boardWeight },
                    columnCount: count
                )
                VStack(spacing: 20) {
                    HeaderView()
                    ForEach(Array(banners.enumerated()), id: \.offset) { _, banner in
                        banner
                    }
                    if columns.isEmpty {
                        emptyBoard
                    } else {
                        HStack(alignment: .top, spacing: 20) {
                            ForEach(Array(columns.enumerated()), id: \.offset) { _, moduleIDs in
                                BoardColumn(modules: moduleIDs.compactMap { hub.module($0) })
                            }
                        }
                    }
                }
                .adaptivePadding(24)
            }
        }
    }

    /// Urgent news from the tiles, such as a tornado warning.
    private var banners: [AnyView] {
        hub.enabledModules.compactMap { $0.banner() }
    }

    /// Three columns in landscape, two in portrait, and one, shown as the list, when the
    /// window is narrow.
    private func columnCount(for size: CGSize) -> Int {
        if size.width < 700 { return 1 }
        return size.width > size.height ? 3 : 2
    }

    private var emptyBoard: some View {
        ContentUnavailableView {
            Label("Your board is empty", systemImage: "square.grid.2x2")
        } description: {
            Text("Switch tiles on in Settings.")
        } actions: {
            Button("Open Settings") { hub.isShowingSettings = true }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .hubCard()
    }
}

/// Greeting, date, family, clock, and the way into Settings.
///
/// The header tries a few arrangements, widest first, and uses the first one that
/// fits the window: the family moves under the date, then the clock shrinks.
struct HeaderView: View {
    var body: some View {
        TimelineView(.everyMinute) { timeline in
            ViewThatFits(in: .horizontal) {
                HeaderRow(now: timeline.date, layout: .wide)
                HeaderRow(now: timeline.date, layout: .familyBelowDate)
                HeaderRow(now: timeline.date, layout: .smallerClock)
                HeaderRow(now: timeline.date, layout: .compact)
            }
        }
    }
}

private struct HeaderRow: View {
    enum Layout {
        /// Everything on one line.
        case wide
        /// The family moves under the date.
        case familyBelowDate
        /// As above, with a smaller date and clock.
        case smallerClock
        /// A narrow window: no family, small type.
        case compact
    }

    @Environment(HubModel.self) private var hub
    let now: Date
    let layout: Layout

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Greeting.text(hour: Calendar.current.component(.hour, from: now)))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.subdued)
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.system(size: dateSize, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(layout == .compact ? 0.6 : 1)
                if layout == .familyBelowDate || layout == .smallerClock {
                    FamilyStrip(size: 40)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 16)
            if layout == .wide {
                FamilyStrip(size: 52)
            }
            let clock = ClockText.time(now, style: hub.settings.timeStyle)
            Text(clock)
                .font(.system(size: clockSize, weight: .heavy))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.6), value: clock)
            EmergencyButton()
            SettingsButton()
        }
    }

    private var dateSize: CGFloat {
        switch layout {
        case .wide, .familyBelowDate: 36
        case .smallerClock: 30
        case .compact: 24
        }
    }

    private var clockSize: CGFloat {
        switch layout {
        case .wide, .familyBelowDate: 64
        case .smallerClock: 50
        case .compact: 34
        }
    }
}

/// The header on a narrow screen: the greeting and time, the date, and the family on
/// the left, and the buttons on the right.
private struct CompactHeader: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    // A phone shows the time in its status bar; a narrow iPad window doesn't.
                    let greeting = Greeting.text(hour: Calendar.current.component(.hour, from: timeline.date))
                    Text(hub.isPhone ? greeting : "\(greeting)  ·  \(ClockText.time(timeline.date, style: hub.settings.timeStyle))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.subdued)
                        .lineLimit(1)
                    Text(timeline.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.title2.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !hub.settings.family.isEmpty {
                        FamilyStrip(size: 30)
                            .padding(.top, 4)
                    }
                }
                Spacer(minLength: 8)
                EmergencyButton(size: 44)
                SettingsButton(size: 44)
            }
        }
    }
}

/// The round button that opens Settings.
struct SettingsButton: View {
    @Environment(HubModel.self) private var hub
    var size: CGFloat = 52

    var body: some View {
        Button {
            hub.isShowingSettings = true
        } label: {
            Image(systemName: "gearshape.fill")
                .font(size < 52 ? Font.title3 : Font.title2)
                .frame(width: size, height: size)
                .background(.regularMaterial, in: Circle())
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }
}

/// The family's emoji, each on its own color.
struct FamilyStrip: View {
    @Environment(HubModel.self) private var hub
    var size: CGFloat = 52

    var body: some View {
        HStack(spacing: -size * 0.15) {
            ForEach(hub.settings.family) { member in
                Text(member.emoji)
                    .font(.system(size: size * 0.54))
                    .frame(width: size, height: size)
                    .background(Color(member.color), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 2))
                    .accessibilityLabel(member.name)
            }
        }
    }
}

/// A column of tiles, each as tall as its share of the column's weight.
private struct BoardColumn: View {
    let modules: [any HubModule]
    private let spacing: CGFloat = 20

    var body: some View {
        GeometryReader { proxy in
            let total = modules.reduce(0) { $0 + $1.boardWeight }
            let usable = max(0, proxy.size.height - spacing * CGFloat(max(modules.count - 1, 0)))
            VStack(spacing: spacing) {
                ForEach(modules.indices, id: \.self) { index in
                    let module = modules[index]
                    TileCard(module: module)
                        .frame(height: total > 0 ? usable * module.boardWeight / total : usable)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A module's tile: its name and icon on top, its summary beneath. Tapping opens the module.
struct TileCard: View {
    @Environment(HubModel.self) private var hub
    let module: any HubModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconChip(symbol: module.symbol, tint: module.tint, size: 36)
                Text(module.title)
                    .font(.title3.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            // The tile may only use the room it was given; anything more is cut off,
            // so a crowded board never pushes one tile over another.
            module.tile()
                .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
        .adaptivePadding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Each tile is washed with its own color, so the board reads at a glance.
        .hubCard(tint: module.tint)
        .environment(\.hubTint, module.tint)
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .onTapGesture { hub.open(module) }
        .accessibilityAction(named: "Open \(module.title)") { hub.open(module) }
    }
}
