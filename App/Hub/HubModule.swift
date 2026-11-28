import AuroraCore
import SwiftUI

/// One feature of the hub: a tile on the home board, a full screen behind it, and
/// optionally a page in Settings.
///
/// To add a feature:
/// 1. Create a folder under `App/Modules` with a class that conforms to `HubModule`.
/// 2. Add it to `ModuleRegistry.makeModules(hub:)` below.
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
    /// How much height the tile wants next to others on its column. Small tiles use 1;
    /// the calendar and parks lists use 2.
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
    /// A banner across the top of the home board, for news that cannot wait, such as a
    /// tornado warning. Nil when there is nothing to say.
    func banner() -> AnyView?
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
    func banner() -> AnyView? { nil }
    func ambient() -> AnyView? { nil }
    func start() {}
    func stop() {}
    func refresh() async {}
}

@MainActor
enum ModuleRegistry {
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

    func start(every interval: TimeInterval, work: @escaping @MainActor () async -> RefreshOutcome) {
        stop()
        task = Task { @MainActor in
            var failures = 0
            while !Task.isCancelled {
                let delay: TimeInterval
                switch await work() {
                case .ok:
                    failures = 0
                    delay = interval
                case .failed:
                    failures += 1
                    delay = min(RetryDelay.seconds(afterFailures: failures), max(interval, 60))
                case .rateLimited:
                    failures += 1
                    delay = max(interval, 900)
                }
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }
}

extension Error {
    /// A short sentence a family member can act on.
    var friendlyMessage: String {
        (self as? FeedError)?.errorDescription ?? localizedDescription
    }
}
