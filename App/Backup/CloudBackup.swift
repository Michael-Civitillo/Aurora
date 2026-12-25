import AuroraCore
import Foundation
import Observation

/// Keeps a copy of the settings in the family's own iCloud, so a new install of Aurora
/// gets its setup back.
///
/// The copy goes in iCloud's key-value store, which belongs to the Apple team that built
/// the app and the iCloud account on the device. Aurora has no server of its own. Every
/// copy of Aurora that team builds shares the store, so one installed under another
/// bundle identifier still finds the backup. `SettingsBackups` in AuroraCore holds the
/// rules: which backup a new install takes up, and which old ones are cleared out.
///
/// iCloud needs an entitlement that only a paid Apple Developer membership can sign, so
/// it is switched on when the app is built: `AURORA_ICLOUD = YES` in Config/Local.xcconfig.
@MainActor
@Observable
final class CloudBackup {
    /// True in a copy of Aurora that was built with iCloud.
    nonisolated static var isBuiltIn: Bool {
        #if AURORA_ICLOUD
        return true
        #else
        return false
        #endif
    }

    /// Every backup in iCloud, newest first.
    private(set) var backups: [SettingsBackup] = []
    /// A backup from before this copy was installed, found after something had already
    /// been set up here. The family chooses whether it replaces that.
    private(set) var offer: SettingsBackup?
    /// The backup a new install took up by itself, until the family has been told.
    private(set) var restoredNotice: SettingsBackup?
    /// Why the last backup could not be saved, if it could not.
    private(set) var problem: String?
    /// What this copy remembers about itself. Nil until it first runs with backups.
    private(set) var install: BackupInstall?

    @ObservationIgnored private weak var hub: HubModel?
    private let settingsFile: URL
    private let isDemo: Bool
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    private static let installKey = "AuroraBackupInstall"

    /// Only touched in a copy built with iCloud.
    private var store: NSUbiquitousKeyValueStore { .default }

    /// - Parameters:
    ///   - canRead: False while nothing kept on disk can be read, what this copy remembers
    ///     about itself included. It must not be taken for a first run then.
    ///   - lostSettings: True when the settings were found damaged just now, so the hub starts
    ///     from defaults, and this copy's own backup is the family's setup.
    init(settingsFile: URL, isDemo: Bool, canRead: Bool, lostSettings: Bool) {
        self.settingsFile = settingsFile
        self.isDemo = isDemo
        guard Self.isBuiltIn, !isDemo, canRead else { return }
        if let data = UserDefaults.standard.data(forKey: Self.installKey),
           let saved = try? JSONDecoder().decode(BackupInstall.self, from: data) {
            install = saved
        } else {
            // This runs before anything can be saved, so a settings file means this copy
            // was set up before it had backups.
            install = BackupInstall.firstRun(hasSettings: hasSettingsFile, now: Date())
            saveInstall()
        }
        if lostSettings {
            // Kept until it is settled, as the damaged file is only found once.
            install?.lostSettings(at: Date())
            saveInstall()
        }
    }

    /// Call once, as the hub is made.
    func attach(to hub: HubModel) {
        self.hub = hub
    }

    /// True when this copy can use iCloud: it was built with it, and is not the demo.
    var isOn: Bool {
        Self.isBuiltIn && !isDemo
    }

    /// When this copy's settings were last handed to iCloud.
    var lastSavedAt: Date? {
        guard let install else { return nil }
        return backups.first { $0.id == install.id }?.savedAt
    }

    /// Backups other than this copy's own, which are the ones worth restoring.
    var otherBackups: [SettingsBackup] {
        backups.filter { $0.id != install?.id }
    }

    /// Whether these settings, the emergency page among them, are in iCloud too: in this
    /// copy's own backup, or in one an earlier install left there.
    var hasCopyInICloud: Bool {
        isOn && (hub?.settings.backup.savesToICloud == true || !backups.isEmpty)
    }

    /// True for this copy's own backup, which it takes up when its settings were damaged.
    func isOwn(_ backup: SettingsBackup) -> Bool {
        install?.id == backup.id
    }

    /// True for the backup this copy's settings last came from.
    func isRestored(_ backup: SettingsBackup) -> Bool {
        install?.restoredBackupSavedAt == backup.savedAt
    }

    // MARK: Keeping current

    /// Call as the app comes to the front. Reads what iCloud holds, restores a backup
    /// onto a new install, and saves this copy's settings if they have changed.
    func start() {
        guard isOn else { return }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: store,
                queue: .main
            ) { [weak self] notification in
                let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                Task { @MainActor in self?.storeChanged(reason: reason) }
            }
            // Asks iCloud for what it holds. On a new install the backups arrive a moment
            // later, and the notice above reports them.
            store.synchronize()
        }
        refresh()
    }

    /// Call after the settings change. Saves once they have been still for a few
    /// seconds, so typing a name or dragging a tile is saved once, not at every step.
    func settingsChanged() {
        guard isOn, let hub else { return }
        pendingSave?.cancel()
        pendingSave = nil
        guard hub.settings.backup.savesToICloud else {
            offer = nil
            removeOwnBackup()
            return
        }
        pendingSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.pendingSave = nil
            self?.saveIfNeeded()
        }
    }

    /// Call as the app leaves the screen, so a change made a moment ago is not left waiting.
    func flush() {
        guard pendingSave != nil else { return }
        pendingSave?.cancel()
        pendingSave = nil
        saveIfNeeded()
    }

    // MARK: Restoring

    /// Replaces this copy's settings with a backup's.
    ///
    /// - Parameter isChosen: True when the family picked it from the list in Settings, to have
    ///   things as they were then, on their other devices too. False for the one a new install
    ///   finds, which may be older than what those devices share.
    func restore(_ backup: SettingsBackup, isChosen: Bool) {
        guard isOn, let hub, var install else { return }
        pendingSave?.cancel()
        pendingSave = nil
        install.settled()
        install.restoredBackupSavedAt = backup.savedAt
        self.install = install
        saveInstall()
        offer = nil
        restoredNotice = nil
        var settings = backup.settings
        // It came from iCloud, so it carries on being saved there.
        settings.backup.savesToICloud = true
        hub.restore(settings, isChosen: isChosen)
        saveIfNeeded()
    }

    /// Takes up the backup on offer, and then whatever the family has changed on their other
    /// devices since it was saved.
    func acceptOffer() {
        guard let offer else { return }
        restore(offer, isChosen: false)
        hub?.deviceSync.look()
    }

    /// Keeps what has been set up on this copy and stops offering the backup. It can
    /// still be restored from Settings.
    func declineOffer() {
        offer = nil
        settle()
    }

    /// Stops waiting for a backup to restore.
    private func settle() {
        guard var install else { return }
        install.settled()
        self.install = install
        saveInstall()
    }

    func dismissRestoredNotice() {
        restoredNotice = nil
    }

    /// Removes every backup from iCloud, those of other devices included.
    func deleteAllBackups() {
        guard isOn else { return }
        pendingSave?.cancel()
        pendingSave = nil
        for key in store.dictionaryRepresentation.keys where SettingsBackups.isBackupKey(key) {
            store.removeObject(forKey: key)
        }
        store.synchronize()
        backups = []
        offer = nil
    }

    // MARK: Reading and writing

    private var hasSettingsFile: Bool {
        FileManager.default.fileExists(atPath: settingsFile.path)
    }

    private func storeChanged(reason: Int?) {
        if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
            problem = "iCloud has no room left for Aurora's backups."
        }
        refresh()
        // After the backups, so a new install has its own settings back before it takes up
        // what the family's other devices share.
        hub?.deviceSync.look()
    }

    private func refresh() {
        guard let install, let hub else { return }
        let values = store.dictionaryRepresentation.compactMapValues { $0 as? Data }
        backups = SettingsBackups.all(in: values)
        // With backups switched off here, one is only restored by hand, from Settings.
        guard hub.settings.backup.savesToICloud else {
            offer = nil
            return
        }
        let candidate = SettingsBackups.candidate(in: backups, for: install, device: ThisDevice.name)
        switch SettingsBackups.decision(for: install, candidate: candidate, isUntouched: !hasSettingsFile) {
        case .restore(let backup):
            restore(backup, isChosen: false)
            restoredNotice = backup
        case .offer(let backup):
            offer = backup
            saveIfNeeded()
        case .nothing:
            offer = nil
            // This copy's own backup would be here already, so after its settings were damaged
            // there is none to wait for.
            if install.lostSettingsAt != nil { settle() }
            saveIfNeeded()
        }
    }

    private func saveIfNeeded() {
        // Settings that only stand in for ones that couldn't be read are no backup of them.
        guard isOn, let hub, !hub.hasUnreadSettings, let install, hub.settings.backup.savesToICloud else { return }
        // Its own backup from before its settings were damaged stays until the family has
        // said whether to restore it.
        guard !SettingsBackups.holdsOwn(for: install, in: backups, device: ThisDevice.name) else { return }
        // A copy with nothing set up has nothing worth keeping yet.
        guard hasSettingsFile, SettingsBackups.needsSaving(hub.settings, as: install, in: backups) else { return }
        let backup = SettingsBackup(id: install.id, device: ThisDevice.name, savedAt: Date(), settings: hub.settings)
        do {
            let data = try SettingsBackups.encode(backup)
            guard data.count <= SettingsBackups.maxBytes else {
                problem = "These settings are too large for iCloud to keep."
                return
            }
            store.set(data, forKey: SettingsBackups.key(for: install.id))
            problem = nil
            backups = [backup] + backups.filter { $0.id != install.id }
            // While a backup is on offer, nothing is cleared out from under the family.
            if !install.awaitsRestore {
                for stale in SettingsBackups.stale(in: backups, installID: install.id) {
                    store.removeObject(forKey: SettingsBackups.key(for: stale.id))
                    backups.removeAll { $0.id == stale.id }
                }
            }
            store.synchronize()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func removeOwnBackup() {
        guard let install, backups.contains(where: { $0.id == install.id }) else { return }
        store.removeObject(forKey: SettingsBackups.key(for: install.id))
        store.synchronize()
        backups.removeAll { $0.id == install.id }
    }

    private func saveInstall() {
        guard let install, let data = try? JSONEncoder().encode(install) else { return }
        UserDefaults.standard.set(data, forKey: Self.installKey)
    }
}
