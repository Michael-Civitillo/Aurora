import AuroraCore
import BackgroundTasks
import Observation
import UIKit
import UserNotifications

/// Whether ride alerts may go out as notifications, which is how they reach a phone in a
/// pocket, and what happens when one is tapped.
@MainActor
@Observable
final class RideAlertNotifier: NSObject {
    /// What the family answered. Nil until iOS has been asked.
    private(set) var permission: UNAuthorizationStatus?

    /// Opens a ride, as when its notification is tapped.
    @ObservationIgnored var onOpen: (@MainActor (_ rideID: String?) -> Void)?

    var isAllowed: Bool {
        permission.map(RideAlertNotice.isAllowed) ?? false
    }

    var isDenied: Bool {
        permission == .denied
    }

    /// Call as the app starts, so a tap that opened it is not missed.
    func start() {
        UNUserNotificationCenter.current().delegate = self
        Task { await refresh() }
    }

    /// Looks up the family's answer again, as they can change it in the Settings app.
    func refresh() async {
        permission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Shows the system's question, unless it has been answered already or nobody is looking.
    func askIfNeeded() async {
        await refresh()
        guard permission == .notDetermined, UIApplication.shared.applicationState == .active else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    /// Opens Aurora's page in the Settings app, where a "no" can be changed.
    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

extension RideAlertNotifier: UNUserNotificationCenterDelegate {
    /// While Aurora is open too: on a phone, a tile's screen can cover the board and its banner.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let rideID = response.notification.request.content.userInfo[RideAlertNotice.rideIDKey] as? String
        Task { @MainActor in
            self.onOpen?(rideID)
            completionHandler()
        }
    }
}

/// Looks at the waits for the ride alerts while Aurora is in the background. iOS decides
/// when, from how the phone is used and its battery: it can be every quarter of an hour,
/// or hours apart. The widget looks too, whenever it refreshes.
enum BackgroundAlerts {
    /// Also listed in Config/Aurora-Info.plist, as iOS requires.
    static let taskID = "aurora.ride-alerts"

    /// Tells iOS what to run when it lets Aurora look, which it has to hear before the app has
    /// finished launching.
    ///
    /// SwiftUI's `.backgroundTask` does the same in a line. In an app that also reads the
    /// scene phase it can crash at launch, though, which an Apple engineer puts down to a bug
    /// in SwiftUI: https://developer.apple.com/forums/thread/775497
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: .main) { task in
            let look = Task { @MainActor in
                await run()
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { look.cancel() }
        }
    }

    /// Asks iOS for a look, a quarter of an hour from now at the soonest.
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 900)
        // A simulator has no background refresh, and the family can switch it off.
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
    }

    /// One look, for which iOS gives half a minute.
    private static func run() async {
        // Before a phone that restarted is first unlocked, nothing can be read. That is no sign
        // that there are no alerts, so iOS is asked for another look.
        guard SiriData.canReadSettings else {
            schedule()
            return
        }
        let settings = SiriData.settings()
        let file = SiriData.rideWatchFile
        guard settings.parks.notifiesRideAlerts, settings.enabledModuleIDs.contains("parks"), await RideAlertNotice.isAllowedNow() else { return }
        // The next look is asked for first, in case this one is cut short.
        schedule()
        DeviceSync.takeUpAlerts(in: file, settings: settings, now: Date())
        var watch = file.load() ?? RideWatch()
        watch.tidy(at: Date())
        guard !watch.waiting.isEmpty else {
            // Nothing to look at. Only another device could set an alert before Aurora opens.
            if !(CloudBackup.isBuiltIn && settings.backup.sharesWithDevices) { cancel() }
            return
        }

        let destinationIDs = watch.destinationIDs(followed: settings.parks.destinationIDs)
        let rides = await withTaskGroup(of: [LiveAttraction].self, returning: [LiveAttraction].self) { group in
            for id in destinationIDs {
                group.addTask { (try? await ThemeParksWikiClient().live(destinationID: id))?.attractions ?? [] }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }
        let style = settings.timeStyle
        await file.check(rides, now: Date()) { fired in
            await RideAlertNotice.send(fired, style: style)
        }
    }
}
