import AuroraCore
import Foundation
import UserNotifications

/// A ride alert as a notification, for when Aurora isn't on screen. The app and its
/// widget send the same one, so if both ever do, the second replaces the first.
enum RideAlertNotice {
    /// Where a notification keeps its ride, for when it is tapped.
    static let rideIDKey = "rideID"

    /// Whether iOS lets Aurora send notifications.
    static func isAllowed(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    /// The same, asking iOS what the family's answer is now.
    static func isAllowedNow() async -> Bool {
        isAllowed(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }

    /// Tells the family that an alert went off. Returns false when iOS wouldn't take the
    /// notification, so the alert can keep waiting for the app.
    static func send(_ fired: FiredWaitAlert, style: TimeStyle) async -> Bool {
        guard await isAllowedNow() else { return false }
        let content = UNMutableNotificationContent()
        content.title = WaitAlerts.headline(fired)
        content.body = WaitAlerts.notice(fired, time: ClockText.time(fired.firedAt, style: style))
        content.sound = .default
        content.threadIdentifier = "ride-alerts"
        content.userInfo = [rideIDKey: fired.alert.rideID]
        let id = "ride-alert-\(fired.alert.rideID)-\(Int(fired.alert.setAt.timeIntervalSince1970))"
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            return true
        } catch {
            return false
        }
    }
}
