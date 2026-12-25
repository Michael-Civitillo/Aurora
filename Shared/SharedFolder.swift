import AuroraCore
import Foundation

/// The folder the app and its widget both see. The app leaves the widget its starred
/// rides there, and both keep the ride alerts there, so either can find that a line got
/// short.
///
/// It belongs to an app group named after the bundle prefix in Config/Local.xcconfig.
enum SharedFolder {
    /// Nil in a copy that was signed without the app group.
    static let url: URL? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "AuroraAppGroup") as? String, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("Aurora", isDirectory: true)
    }()

    /// The ride alerts, waiting and gone off.
    static var rideWatchFile: JSONFile<RideWatch>? { file("ride-watch.json") }

    /// The starred rides and how to show them, left by the app.
    static var widgetSetupFile: JSONFile<WidgetSetup>? { file("widget.json") }

    /// The waits the widget showed last, or that the app had as it left the screen.
    static var starredWaitsFile: JSONFile<StarredWaits>? { file("starred-waits.json") }

    private static func file<Value: Codable>(_ name: String) -> JSONFile<Value>? {
        url.map { JSONFile(url: $0.appendingPathComponent(name)) }
    }
}
