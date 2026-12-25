import AuroraCore
import SwiftUI

/// One feature of the hub: a tile on the home board, a full screen behind it, and
/// optionally a page in Settings.
///
/// To add a feature:
/// 1. Create a folder under `App/Modules` with a class that conforms to `HubModule`.
/// 2. Add it to `ModuleRegistry.makeModules(hub:)` below, and its `id` to `ModuleRegistry.ids`.
///
/// The home board, the Settings list, and saved tile order pick it up from there.
/// See CONTRIBUTING.md for a walkthrough.
@MainActor
protocol HubModule: AnyObject {
    /// A stable identifier. It is written to saved settings, so never change it.
    var id: String { get }
    var title: String { get }
    /// An SF Symbol name.
    var symbol: String { get }
    var tint: PaletteColor { get }
    /// How much height the tile wants next to others on its column, and how tall it
    /// starts in the list a phone shows. Small tiles use 1; the calendar uses 2. It
    /// applies until the family arranges the board themselves.
    var boardWeight: Double { get }
    /// True when the module's screen puts its own controls in the middle of the title
    /// bar, as the calendar does with its choice of view. The screen's icon and name are
    /// left out of the title bar then.
    var hasTitleBarControls: Bool { get }

    /// The glanceable summary shown on the home board.
    func tile() -> AnyView
    /// The full screen shown when the tile is tapped.
    func detail() -> AnyView
    /// A page for this module's options, or nil if it has none.
    func settingsPane() -> AnyView?
    /// Notices for the top of the home board, for news that cannot wait, such as a tornado
    /// warning, the most urgent first. The board asks every minute, so leave out what has
    /// ended by `now`: each notice here is given a place, whatever it draws. Give each the
    /// `noticeCard` shape. On an iPad on its side two share a row, so one has to read well at
    /// half the board's width.
    func notices(at now: Date) -> [AnyView]
    /// A short line for the photo frame, such as tonight's dinner. Nil to stay out of it.
    func ambient() -> AnyView?

    /// Called when the tile is on the board and the app is in front. Start refreshing here.
    func start()
    /// Called when the app leaves the screen or the tile is switched off.
    func stop()
    /// Fetches the tile's data again now, for pull to refresh.
    func refresh() async
}

extension HubModule {
    var boardWeight: Double { 1 }
    var hasTitleBarControls: Bool { false }
    func settingsPane() -> AnyView? { nil }
    func notices(at now: Date) -> [AnyView] { [] }
    func ambient() -> AnyView? { nil }
    func start() {}
    func stop() {}
    func refresh() async {}
}

@MainActor
enum ModuleRegistry {
    /// The identifiers of the modules `makeModules(hub:)` makes, in the same order, for
    /// Siri, which reads the settings without making the modules. Keep the two in step.
    nonisolated static let ids = ["calendar", "weather", "meals", "parks", "traffic", "countdowns"]

    /// Every module in the app, in the order a new install shows them.
    static func makeModules(hub: HubModel) -> [any HubModule] {
        [
            CalendarModule(hub: hub),
            WeatherModule(hub: hub),
            MealsModule(hub: hub),
            ParksModule(hub: hub),
            TrafficModule(hub: hub),
            CountdownsModule(hub: hub),
        ]
    }
}

/// Identifies the module whose full screen is open.
struct ModuleReference: Identifiable, Hashable {
    let id: String
}

/// What one refresh attempt achieved, which decides how soon to try again.
enum RefreshOutcome {
    case ok
    case failed
    case rateLimited
}

/// Repeats a refresh on a timer: every `interval` while things work, sooner after a
/// failure (backing off), and much later if the service says it is being asked too often.
@MainActor
final class RefreshLoop {
    private var task: Task<Void, Never>?
    private var work: (@MainActor () async -> RefreshOutcome)?
    private var interval: TimeInterval = 60
    private var failures = 0
    /// Refreshes under way. Usually none or one, but a restart can briefly overlap two.
    private var running = 0
    /// Counts starts and stops, so a refresh that ends after either leaves the loop alone.
    private var generation = 0
    /// Until when the service has asked Aurora to slow down.
    private var pausedUntil: Date?
    /// Set when a refresh is asked for while one is running, so another follows it.
    private var rerunRequested = false

    nonisolated init() {}

    func start(every interval: TimeInterval, work: @escaping @MainActor () async -> RefreshOutcome) {
        stop()
        generation += 1
        self.interval = interval
        self.work = work
        // A pause the service asked for still holds after a restart. It is capped at the
        // pause's own length, in case the clock was moved back.
        let paused = min(max(0, pausedUntil?.timeIntervalSinceNow ?? 0), max(interval, 900))
        if paused == 0 { failures = 0 }
        schedule(after: paused)
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        work = nil
    }

    /// Refreshes now, as when the board is pulled down, and carries on the usual rhythm
    /// from there. Does nothing while a refresh is already running, while the service
    /// has asked Aurora to slow down, or when the loop isn't running.
    func refreshNow() async {
        guard let work, task != nil, running == 0 else { return }
        if let pausedUntil, pausedUntil > Date() { return }
        let started = generation
        task?.cancel()
        let delay = await run(work)
        // The loop may have been stopped, or started afresh, while the refresh ran.
        guard generation == started else { return }
        schedule(after: delay)
    }

    /// Refreshes now, or straight after the refresh already running, as when a setting
    /// changes what to fetch. Like `refreshNow()`, it does nothing while the service has
    /// asked Aurora to slow down, or when the loop isn't running.
    func refreshSoon() async {
        guard task != nil else { return }
        if running > 0 {
            rerunRequested = true
        } else {
            await refreshNow()
        }
    }

    private func schedule(after delay: TimeInterval) {
        task?.cancel()
        task = Task { @MainActor [weak self] in
            var wait = delay
            while !Task.isCancelled {
                if wait > 0 {
                    try? await Task.sleep(for: .seconds(wait))
                }
                guard !Task.isCancelled, let self, let work = self.work else { return }
                wait = await self.run(work)
            }
        }
    }

    /// Runs the work once and says how long to wait before the next time.
    private func run(_ work: @MainActor () async -> RefreshOutcome) async -> TimeInterval {
        running += 1
        defer { running -= 1 }
        // This run reads the settings afresh, so it covers any request made before it.
        rerunRequested = false
        let started = generation
        let delay: TimeInterval
        switch await work() {
        case .ok:
            failures = 0
            pausedUntil = nil
            delay = interval
        case .failed:
            failures += 1
            delay = min(RetryDelay.seconds(afterFailures: failures), max(interval, 60))
        case .rateLimited:
            failures += 1
            delay = max(interval, 900)
            pausedUntil = Date().addingTimeInterval(delay)
        }
        // Asked for while this ran: go again at once, unless the service asked Aurora to
        // slow down. A loop stopped or restarted meanwhile leaves it to its next run.
        if rerunRequested, generation == started {
            rerunRequested = false
            if pausedUntil.map({ $0 <= Date() }) ?? true { return 0 }
        }
        return delay
    }
}

extension Error {
    /// A short sentence a family member can act on.
    var friendlyMessage: String {
        (self as? FeedError)?.errorDescription ?? localizedDescription
    }
}
