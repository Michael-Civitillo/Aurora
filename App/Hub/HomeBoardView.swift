import AuroraCore
import SwiftUI

/// The screen the hub rests on: the clock and date on top, tiles beneath. On an iPad the
/// tiles share the screen; on a phone, or any narrow window, they stack in a list to scroll.
///
/// Touch and hold a tile to arrange the board. On an iPad, tiles are dragged to new
/// places and the bars between them dragged to resize (see `BoardCanvas`). In the list,
/// the tiles shrink to rows with arrows to reorder them and a menu for their height.
struct HomeBoardView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        // Every minute the board looks at its notices again, so one that has ended gives its
        // place back to the tiles, even when nothing else changes.
        TimelineView(.everyMinute) { timeline in
            Board(minute: timeline.date)
        }
        // The tiles have fixed sizes, and each opens a screen that scrolls.
        .capsTextSize()
        // The photo frame and night clock cover the board, so its sky holds still under them.
        .background(AuroraBackground(theme: hub.theme, isPaused: hub.idleScreen != .none))
        // A light tap under the finger as arranging begins and ends, on a device that can give one.
        .sensoryFeedback(.selection, trigger: hub.isArranging)
    }
}

/// The header, the notices in effect, and the tiles.
private struct Board: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The minute on the clock, which draws the board again as it changes. The notices don't
    /// go by it: one can come at any moment in between, and is on the board at once.
    let minute: Date

    var body: some View {
        if sizeClass == .compact {
            compactBoard
        } else {
            regularBoard
        }
    }

    // MARK: Narrow screens

    private var compactBoard: some View {
        ScrollView {
            VStack(spacing: 16) {
                if hub.isArranging {
                    ArrangeHeader(shape: nil)
                } else {
                    CompactHeader()
                    NoticeStack(notices: notices, perRow: 1)
                    if hasBackupNews {
                        BackupBanner()
                    }
                }
                let ids = hub.enabledModules.map { $0.id }
                if ids.isEmpty {
                    emptyBoard
                        .frame(height: 320)
                }
                ForEach(ids, id: \.self) { id in
                    if let module = hub.module(id) {
                        if hub.isArranging {
                            ArrangeRow(module: module)
                        } else {
                            TileCard(module: module)
                                .frame(height: CGFloat(hub.listHeight(for: module).points))
                                // A tile that scrolled inside the list would catch the thumb that
                                // means to scroll the list. Its screen shows the rest.
                                .scrollDisabled(true)
                        }
                    }
                }
            }
            .padding(16)
            .animation(.snappy(duration: 0.3), value: hub.isArranging)
        }
        .scrollIndicators(.hidden)
        // The list is pulled down to fetch everything again.
        .refreshable { await hub.refreshAll() }
        // Tiles fade away under the status bar, whose clock they would otherwise run into.
        .fadesTopEdge(8, coversTopSafeArea: true)
    }

    // MARK: Wide screens

    private var regularBoard: some View {
        GeometryReader { proxy in
            if proxy.size.width < 700 {
                // Tiles side by side would be squeezed in a window this narrow, so a
                // narrow iPad window gets the list to scroll instead.
                compactBoard
            } else {
                // Landscape and portrait each keep an arrangement of their own.
                let shape = BoardShape(width: Double(proxy.size.width), height: Double(proxy.size.height))
                VStack(spacing: 20) {
                    ZStack {
                        // The greeting keeps its room while it is out of sight, so the
                        // tiles do not jump as arranging begins and ends.
                        HeaderView()
                            .opacity(hub.isArranging ? 0 : 1)
                            .allowsHitTesting(!hub.isArranging)
                            .accessibilityHidden(hub.isArranging)
                        if hub.isArranging {
                            ArrangeHeader(shape: shape)
                                .transition(.opacity)
                        }
                    }
                    // An iPad on its side is short of height, so notices share rows there.
                    NoticeStack(notices: notices, perRow: shape == .wide ? 2 : 1)
                    if hasBackupNews {
                        BackupBanner()
                    }
                    if hub.enabledModules.isEmpty {
                        emptyBoard
                    } else {
                        BoardCanvas(shape: shape)
                    }
                }
                .adaptivePadding(24)
                .animation(.snappy(duration: 0.3), value: hub.isArranging)
            }
        }
    }

    /// Urgent news from the tiles, such as a tornado warning.
    private var notices: [AnyView] {
        let now = Date()
        return hub.enabledModules.flatMap { $0.notices(at: now) }
    }

    /// A backup in iCloud to bring back, word that one was, or that the settings are lost.
    private var hasBackupNews: Bool {
        hub.cloudBackup.offer != nil || hub.cloudBackup.restoredNotice != nil || hub.hasStartedOver
    }

    private var emptyBoard: some View {
        ContentUnavailableView {
            Label("Your board is empty", systemImage: "square.grid.2x2")
        } description: {
            Text("Switch tiles on in Settings.")
        } actions: {
            Button("Open Settings") { hub.isShowingSettings = true }
                .prominentButtonStyle()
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
                        FamilyStrip(size: 34)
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

/// The family's photos or emoji, each on its own color. Tapping one opens the calendar with only
/// that person's events.
struct FamilyStrip: View {
    @Environment(HubModel.self) private var hub
    var size: CGFloat = 52

    var body: some View {
        let family = hub.settings.family
        // With the calendar tile switched off there is nowhere to go, so they are only pictures.
        let opensCalendar = hub.settings.enabledModuleIDs.contains("calendar")
        // Big avatars overlap, and so does a big family, to save room. Small ones stand
        // apart, so each is easy to hit.
        let overlaps = size >= 50 || family.count > 5
        HStack(spacing: overlaps ? -size * 0.15 : 6) {
            ForEach(family) { member in
                let name = member.name.isEmpty ? "Someone" : member.name
                if opensCalendar {
                    Button {
                        hub.openCalendar(for: member)
                    } label: {
                        avatar(member)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(name)'s calendar")
                    .accessibilityHint("Shows only their events.")
                } else {
                    avatar(member)
                        .accessibilityLabel(name)
                }
            }
        }
    }

    private func avatar(_ member: FamilyMember) -> some View {
        MemberAvatar(member, size: size, outline: 2)
            .contentShape(Circle())
    }
}

/// A module's tile: its name and icon on top, its summary beneath. Tapping opens the
/// module, and touch and hold starts arranging the board.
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
        // The tap comes first: with it in place, a list of tiles still scrolls under a
        // finger that lands on one, and the hold only wins when the finger stays put.
        .onTapGesture {
            // Lifting the finger that started arranging must not open the tile as well.
            if !hub.isArranging { hub.open(module) }
        }
        .onLongPressGesture(minimumDuration: 0.5) { arrange() }
        .accessibilityAction(named: "Open \(module.title)") { hub.open(module) }
        .accessibilityAction(named: "Arrange the board") { arrange() }
    }

    /// Touch and hold arranges the board, as on the iPad's own home screen, unless the
    /// family locked the layout in Settings.
    private func arrange() {
        guard !hub.settings.board.isLocked else { return }
        hub.startArranging()
    }
}
