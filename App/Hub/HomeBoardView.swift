import AuroraCore
import SwiftUI

/// The screen the hub rests on: the clock and date on top, tiles beneath.
struct HomeBoardView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        GeometryReader { proxy in
            let columns = BoardLayout.columns(
                for: hub.enabledModules.map { $0.id },
                columnCount: columnCount(for: proxy.size)
            )
            VStack(spacing: 20) {
                HeaderView(isCompact: proxy.size.width < 700)
                if columns.isEmpty {
                    emptyBoard
                } else {
                    HStack(alignment: .top, spacing: 20) {
                        ForEach(Array(columns.enumerated()), id: \.offset) { _, moduleIDs in
                            VStack(spacing: 20) {
                                ForEach(moduleIDs, id: \.self) { id in
                                    if let module = hub.module(id) {
                                        TileCard(module: module)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(AuroraBackground(theme: hub.theme))
    }

    /// Three columns in landscape, two in portrait, one when the window is narrow.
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
struct HeaderView: View {
    @Environment(HubModel.self) private var hub
    let isCompact: Bool

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting(at: timeline.date))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(timeline.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.system(size: isCompact ? 24 : 36, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 8)
                if !isCompact {
                    FamilyStrip()
                }
                Text(ClockText.time(timeline.date, style: hub.settings.timeStyle))
                    .font(.system(size: isCompact ? 34 : 64, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                Button {
                    hub.isShowingSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.title2)
                        .frame(width: 52, height: 52)
                        .background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }
        }
    }

    private func greeting(at date: Date) -> String {
        Greeting.text(hour: Calendar.current.component(.hour, from: date))
    }
}

/// The family's emoji, each on its own color.
struct FamilyStrip: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        HStack(spacing: -8) {
            ForEach(hub.settings.family) { member in
                Text(member.emoji)
                    .font(.system(size: 28))
                    .frame(width: 52, height: 52)
                    .background(Color(member.color), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 2))
                    .accessibilityLabel(member.name)
            }
        }
    }
}

/// A module's tile: its name and icon on top, its summary beneath. Tapping opens the module.
struct TileCard: View {
    @Environment(HubModel.self) private var hub
    let module: any HubModule

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: module.symbol)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color(module.tint), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(module.title)
                    .font(.title2.weight(.bold))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.headline)
                    .foregroundStyle(.tertiary)
            }
            module.tile()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hubCard()
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .onTapGesture { hub.open(module) }
        .accessibilityAction(named: "Open \(module.title)") { hub.open(module) }
    }
}
