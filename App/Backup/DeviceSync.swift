import AuroraCore
import Foundation
import Observation

/// Keeps the family, the parks, the starred rides and the ride alerts the same on every
/// device the family uses, through the iCloud key-value store the backups go in.
///
/// `SharedSetup` in AuroraCore holds the rules. This hands it what iCloud has, gives the
/// hub what comes of it, and puts back what iCloud was missing. Like the backups, it needs
/// a copy of Aurora built with iCloud, and does nothing without.
@MainActor
@Observable
final class DeviceSync {
    /// Why sharing isn't working, if it isn't.
    private(set) var problem: String?
    /// When this device last looked at the shared copy.
    private(set) var lastLookedAt: Date?
    /// True while iCloud holds a shared copy, whichever device wrote it.
    private(set) var isInICloud = false

    @ObservationIgnored private weak var hub: HubModel?
    private let isDemo: Bool
    @ObservationIgnored private var sharing: DeviceSharing?
    @ObservationIgnored private var pendingLook: Task<Void, Never>?

    /// Only touched in a copy built with iCloud.
    private var store: NSUbiquitousKeyValueStore { .default }

    init(isDemo: Bool) {
        self.isDemo = isDemo
    }

    /// Call once, as the hub is made.
    func attach(to hub: HubModel) {
        self.hub = hub
    }

    /// True when this device shares with the family's others.
    var isOn: Bool {
        CloudBackup.isBuiltIn && !isDemo && hub?.settings.backup.sharesWithDevices == true
    }

    // MARK: Looking at iCloud

    /// Call as the app comes to the front, and whenever iCloud says something changed.
    /// Always after the backups have looked, so a new install takes up its backup first and
    /// then whatever has changed since.
    func look(at now: Date = Date()) {
        pendingLook?.cancel()
        pendingLook = nil
        guard CloudBackup.isBuiltIn, !isDemo else { return }
        let stored = store.data(forKey: DeviceSharing.storeKey)
        isInICloud = stored != nil
        guard isOn, let hub else { return }

        var sharing = self.sharing ?? DeviceSharing(device: Self.deviceID, setup: Self.file.load() ?? SharedSetup())
        let before = sharing.setup
        let alerts = hub.module(of: ParksModule.self)?.store
        let outcome = sharing.exchange(stored: stored, settings: hub.settings, waiting: alerts?.waitAlerts ?? [], now: now)
        self.sharing = sharing
        lastLookedAt = now
        guard !outcome.needsUpdate else {
            problem = "Another of your devices has a newer version of Aurora. Update this one to share with it."
            return
        }
        problem = nil
        // This device's copy is kept first, so a change taken up is never taken for one made here.
        if sharing.setup != before {
            try? Self.file.save(sharing.setup)
        }
        hub.takeUpShared(outcome.settings)
        alerts?.takeUpShared(outcome.alerts, at: now)
        if let upload = outcome.upload {
            guard upload.count <= SettingsBackups.maxBytes else {
                problem = "There is too much to share for iCloud to keep."
                return
            }
            store.set(upload, forKey: DeviceSharing.storeKey)
            store.synchronize()
            isInICloud = true
        }
    }

    /// Call as the app leaves the screen, so a change made a moment ago is not left waiting.
    func flush() {
        guard pendingLook != nil else { return }
        look()
    }

    /// Looks once things have been still for a few seconds, so typing a name is shared once,
    /// not at every letter.
    private func lookSoon() {
        pendingLook?.cancel()
        pendingLook = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.look()
        }
    }

    // MARK: Changes on this device

    /// Call after the family changes something in Settings, but not after taking up what
    /// another device changed.
    func settingsChanged(from old: HubSettings, to new: HubSettings) {
        guard CloudBackup.isBuiltIn, !isDemo else { return }
        if old.backup.sharesWithDevices != new.backup.sharesWithDevices {
            // Switched off, this device forgets its copy. Switched on again, it joins afresh
            // with what it has.
            pendingLook?.cancel()
            pendingLook = nil
            sharing = nil
            problem = nil
            try? FileManager.default.removeItem(at: Self.file.url)
            if new.backup.sharesWithDevices { look() }
            return
        }
        noteChange { $0.note(from: old, to: new, at: Date()) }
    }

    func alertSet(_ alert: WaitAlert) {
        noteChange {
            $0.note(alert: alert, at: Date())
            return true
        }
    }

    func alertStopped(rideID: String) {
        noteChange {
            $0.noteStopped(rideID: rideID, at: Date())
            return true
        }
    }

    /// Writes a change down on this device at once, and shares it in a moment.
    private func noteChange(_ change: (inout DeviceSharing) -> Bool) {
        // Before the first look, what is here counts as set up before sharing.
        guard isOn, var sharing else { return }
        guard change(&sharing) else { return }
        self.sharing = sharing
        try? Self.file.save(sharing.setup)
        lookSoon()
    }

    /// Takes the shared copy out of iCloud. A device that still shares puts its own back.
    func removeFromICloud() {
        guard CloudBackup.isBuiltIn, !isDemo else { return }
        store.removeObject(forKey: DeviceSharing.storeKey)
        store.synchronize()
        isInICloud = false
    }

    // MARK: On disk

    /// This device's copy of what is shared.
    nonisolated private static var file: JSONFile<SharedSetup> {
        JSONFile(url: SiriData.folder.appendingPathComponent("shared-setup.json"))
    }

    /// How this device signs its changes. It stays with this copy of Aurora, and isn't part
    /// of a backup, so two devices never sign alike.
    private static var deviceID: String {
        let key = "AuroraSharingDevice"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: key)
        return new
    }

    /// While Aurora is in the background: the alerts the family set on their other devices,
    /// as far as iCloud has brought them here, so one set on the iPad reaches the phone.
    nonisolated static func takeUpAlerts(in watchFile: JSONFile<RideWatch>, settings: HubSettings, now: Date) {
        guard CloudBackup.isBuiltIn, settings.backup.sharesWithDevices, let mine = file.load(),
              let stored = NSUbiquitousKeyValueStore.default.data(forKey: DeviceSharing.storeKey),
              let theirs = DeviceSharing.decode(stored)
        else { return }
        let saved = watchFile.load() ?? RideWatch()
        var watch = saved
        watch.takeUp(mine.merged(with: theirs).liveAlerts(at: now), now: now)
        if watch != saved {
            try? watchFile.save(watch)
        }
    }
}
