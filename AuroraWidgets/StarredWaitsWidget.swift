import AppIntents
import AuroraCore
import SwiftUI
import WidgetKit

/// The starred rides' waits on the Lock Screen and the Home Screen.
struct StarredWaitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: StarredWaitsState.widgetKind, provider: StarredWaitsProvider()) { entry in
            StarredWaitsWidgetView(entry: entry)
        }
        .configurationDisplayName("Starred waits")
        .description("The waits for the rides you starred in Aurora.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct StarredWaitsEntry: TimelineEntry {
    let date: Date
    let state: StarredWaitsState
    var thresholds = WaitBandThresholds()
    var timeStyle = TimeStyle.system
}

struct StarredWaitsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StarredWaitsEntry

    var body: some View {
        StarredWaitsContent(state: entry.state, size: size, thresholds: entry.thresholds, timeStyle: entry.timeStyle) {
            Button(intent: RefreshWaitsIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh the waits")
        }
        .fontDesign(.rounded)
        .widgetURL(URL(string: "aurora://parks"))
        .containerBackground(for: .widget) {
            StarredWaitsBackground.sky
        }
    }

    private var size: StarredWaitsSize {
        switch family {
        case .systemMedium: .medium
        case .systemLarge: .large
        case .accessoryRectangular: .lockScreen
        case .accessoryInline: .inline
        default: .small
        }
    }
}

/// The arrow on the widget. iOS reloads the widget once this has run, and doesn't count it
/// against the refreshes the widget gets in a day.
struct RefreshWaitsIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh the Waits"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        // The feed keeps its answers for a minute, so asking again sooner finds nothing new.
        await StarredWaitsLoader.refresh(ifOlderThan: 60)
        return .result()
    }
}

struct StarredWaitsProvider: TimelineProvider {
    func placeholder(in context: Context) -> StarredWaitsEntry {
        StarredWaitsEntry(date: Date(), state: .waits(.sample(), isOld: false))
    }

    /// What shows while someone is choosing the widget: their own rides, or made-up waits.
    func getSnapshot(in context: Context, completion: @escaping (StarredWaitsEntry) -> Void) {
        let now = Date()
        let entry = StarredWaitsLoader.entries(at: now)[0]
        if case .waits = entry.state {
            completion(entry)
        } else {
            completion(StarredWaitsEntry(date: now, state: context.isPreview ? .waits(.sample(at: now), isOld: false) : entry.state))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StarredWaitsEntry>) -> Void) {
        Task {
            await StarredWaitsLoader.refresh(ifOlderThan: 180)
            let now = Date()
            completion(Timeline(entries: StarredWaitsLoader.entries(at: now), policy: .after(StarredWaitsLoader.nextRefresh(after: now))))
        }
    }
}

/// Fetches the waits for the widget, and holds them up against the ride alerts while it is
/// at it, which gives an alert more chances than the app alone gets in the background.
enum StarredWaitsLoader {
    /// Fetches the waits, unless the last ones are newer than this many seconds and have every
    /// ride: the app leaves its own when a ride is starred and as it goes off screen.
    static func refresh(ifOlderThan age: TimeInterval) async {
        guard let setup = SharedFolder.widgetSetupFile?.load() else { return }
        let previous = SharedFolder.starredWaitsFile?.load()
        if let previous, previous.covers(setup), (0..<age).contains(Date().timeIntervalSince(previous.updatedAt)) { return }

        let watch = rideWatch(for: setup, at: Date())
        let wanted = Set(setup.destinationIDs).union(watch?.destinationIDs(followed: setup.destinationIDs) ?? [])
        let live = await withTaskGroup(of: DestinationLive?.self, returning: [DestinationLive].self) { group in
            for id in wanted {
                group.addTask { try? await ThemeParksWikiClient().live(destinationID: id) }
            }
            var found: [DestinationLive] = []
            for await destination in group {
                if let destination { found.append(destination) }
            }
            return found
        }
        guard !live.isEmpty else { return }

        let now = Date()
        if let waits = StarredWaits.make(setup, live: live, previous: previous, now: now, homeTimeZone: .current) {
            try? SharedFolder.starredWaitsFile?.save(waits)
        }
        if watch?.waiting.isEmpty == false {
            let style = setup.timeStyle
            await SharedFolder.rideWatchFile?.check(live.flatMap(\.attractions), now: now) { fired in
                await RideAlertNotice.send(fired, style: style)
            }
        }
    }

    /// The ride alerts to look out for, which are none while they may not go out as
    /// notifications. The app clears out the ones whose day is over, but only while it is open.
    private static func rideWatch(for setup: WidgetSetup, at now: Date) -> RideWatch? {
        guard setup.notifiesRideAlerts, var watch = SharedFolder.rideWatchFile?.load() else { return nil }
        watch.tidy(at: now)
        return watch
    }

    /// What to show now, and the same waits marked as old for when iOS puts a refresh off.
    static func entries(at now: Date) -> [StarredWaitsEntry] {
        guard let setup = SharedFolder.widgetSetupFile?.load() else {
            return [StarredWaitsEntry(date: now, state: .notSetUp)]
        }
        func entry(_ state: StarredWaitsState, at date: Date) -> StarredWaitsEntry {
            StarredWaitsEntry(date: date, state: state, thresholds: setup.thresholds, timeStyle: setup.timeStyle)
        }
        guard !setup.rides.isEmpty else { return [entry(.noStars, at: now)] }
        guard let waits = SharedFolder.starredWaitsFile?.load()?.onlyStarred(in: setup), !waits.rides.isEmpty else { return [entry(.offline, at: now)] }
        guard !waits.isOld(at: now) else { return [entry(.waits(waits, isOld: true), at: now)] }
        return [
            entry(.waits(waits, isOld: false), at: now),
            entry(.waits(waits, isOld: true), at: waits.updatedAt.addingTimeInterval(StarredWaits.oldAfter)),
        ]
    }

    /// A quarter of an hour while rides run or an alert is waiting, and an hour otherwise.
    static func nextRefresh(after now: Date) -> Date {
        let watch = SharedFolder.widgetSetupFile?.load().flatMap { rideWatch(for: $0, at: now) }
        if watch?.waiting.isEmpty == false { return now.addingTimeInterval(900) }
        return SharedFolder.starredWaitsFile?.load()?.nextUpdate(after: now) ?? now.addingTimeInterval(3600)
    }
}
