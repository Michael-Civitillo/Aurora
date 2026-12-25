import Foundation

/// What Aurora keeps in the family's own iCloud. Only a copy of Aurora built with iCloud
/// can, so none of this changes anything in a copy built without it.
public struct BackupSettings: Hashable, Codable, Sendable {
    /// Save a copy of the settings to iCloud whenever they change.
    public var savesToICloud: Bool
    /// Share the family, parks, starred rides and ride alerts with Aurora on the family's
    /// other devices. See `SharedSetup`.
    public var sharesWithDevices: Bool

    /// - Parameter sharesWithDevices: The same as `savesToICloud` unless given, so a family
    ///   that kept its settings out of iCloud before Aurora could share them still does.
    public init(savesToICloud: Bool = true, sharesWithDevices: Bool? = nil) {
        self.savesToICloud = savesToICloud
        self.sharesWithDevices = sharesWithDevices ?? savesToICloud
    }

    enum CodingKeys: String, CodingKey {
        case savesToICloud, sharesWithDevices
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        savesToICloud = container.value(.savesToICloud, default: true)
        sharesWithDevices = container.value(.sharesWithDevices, default: savesToICloud)
    }
}

/// One copy of Aurora's settings, as kept in iCloud. Every installed copy of Aurora
/// keeps a backup of its own, so an iPad and an iPhone never overwrite each other's.
public struct SettingsBackup: Identifiable, Hashable, Codable, Sendable {
    /// The installed copy of Aurora that saved it.
    public var id: UUID
    /// The kind of device it came from: "iPad" or "iPhone".
    public var device: String
    public var savedAt: Date
    public var settings: HubSettings

    public init(id: UUID, device: String, savedAt: Date, settings: HubSettings) {
        self.id = id
        self.device = device
        self.savedAt = savedAt
        self.settings = settings
    }
}

/// What an installed copy of Aurora remembers about itself for backups. It stays with
/// that copy and is never backed up, so a copy that restores a backup keeps its own.
public struct BackupInstall: Hashable, Codable, Sendable {
    public var id: UUID
    /// When this copy first ran.
    public var installedAt: Date
    /// True from a first run with nothing set up, until a backup is restored or turned down.
    public var awaitsRestore: Bool
    /// When the backup this copy restored was saved, if it restored one.
    public var restoredBackupSavedAt: Date?
    /// When this copy found its settings damaged, until its own backup from before has been
    /// restored or turned down.
    public var lostSettingsAt: Date?

    public init(
        id: UUID = UUID(),
        installedAt: Date,
        awaitsRestore: Bool,
        restoredBackupSavedAt: Date? = nil,
        lostSettingsAt: Date? = nil
    ) {
        self.id = id
        self.installedAt = installedAt
        self.awaitsRestore = awaitsRestore
        self.restoredBackupSavedAt = restoredBackupSavedAt
        self.lostSettingsAt = lostSettingsAt
    }

    /// Notes that the settings here were damaged, so that this copy looks for its own backup.
    public mutating func lostSettings(at now: Date) {
        awaitsRestore = true
        lostSettingsAt = now
    }

    /// Notes that a backup was restored or turned down, so there is nothing left to wait for.
    public mutating func settled() {
        awaitsRestore = false
        lostSettingsAt = nil
    }

    /// The record for a copy running with backups for the first time. A copy that has
    /// been set up already keeps what it has. One with nothing yet looks for a backup.
    public static func firstRun(hasSettings: Bool, now: Date) -> BackupInstall {
        BackupInstall(installedAt: now, awaitsRestore: !hasSettings)
    }
}

/// What to do about the backups in iCloud as a copy of Aurora starts, or as they arrive.
public enum RestoreDecision: Hashable, Sendable {
    case nothing
    /// Nothing has been set up on this copy yet, so the backup goes in by itself.
    case restore(SettingsBackup)
    /// Something has been set up on this copy since it was installed, so the family
    /// is asked before the backup replaces it.
    case offer(SettingsBackup)
}

/// The rules for keeping settings in iCloud's key-value store: one value for each
/// installed copy of Aurora, under a key made from that copy's id.
public enum SettingsBackups {
    static let keyPrefix = "backup."

    /// The store holds one megabyte in all. A backup beyond this size is not saved,
    /// which leaves room for the backups of other devices.
    public static let maxBytes = 200_000

    public static func key(for id: UUID) -> String {
        keyPrefix + id.uuidString
    }

    public static func isBackupKey(_ key: String) -> Bool {
        key.hasPrefix(keyPrefix)
    }

    public static func encode(_ backup: SettingsBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(backup)
    }

    /// Every backup among the store's values that can be read, newest first.
    public static func all(in values: [String: Data]) -> [SettingsBackup] {
        values
            .filter { isBackupKey($0.key) }
            .compactMap { try? JSONDecoder().decode(SettingsBackup.self, from: $0.value) }
            .sorted(by: isNewer)
    }

    /// The backup a newly installed copy takes up: the newest from the same kind of
    /// device that was saved before this copy first ran. A backup saved since then
    /// belongs to another device that is in use, so it is only restored by hand.
    ///
    /// A copy whose settings were damaged takes up its own, from before that happened, or none.
    public static func candidate(in backups: [SettingsBackup], for install: BackupInstall, device: String) -> SettingsBackup? {
        if let lostAt = install.lostSettingsAt {
            return backups.first { $0.id == install.id && $0.savedAt < lostAt }
        }
        return backups
            .filter { $0.id != install.id && $0.device == device && $0.savedAt < install.installedAt }
            .min(by: isNewer)
    }

    /// Whether to restore `candidate`. `isUntouched` is true while nothing has been
    /// saved on this copy, so there is nothing a restore could replace.
    public static func decision(for install: BackupInstall, candidate: SettingsBackup?, isUntouched: Bool) -> RestoreDecision {
        guard install.awaitsRestore, let candidate else { return .nothing }
        return isUntouched ? .restore(candidate) : .offer(candidate)
    }

    /// Whether this copy's own backup is the one it may still take up. Until the family has
    /// answered, saving the settings there are now would lose it.
    public static func holdsOwn(for install: BackupInstall, in backups: [SettingsBackup], device: String) -> Bool {
        install.awaitsRestore && candidate(in: backups, for: install, device: device)?.id == install.id
    }

    /// Whether this copy's settings differ from the backup it last saved.
    public static func needsSaving(_ settings: HubSettings, as install: BackupInstall, in backups: [SettingsBackup]) -> Bool {
        backups.first { $0.id == install.id }?.settings != settings
    }

    /// Backups to clear out, so iCloud holds at most `limit` from each kind of device.
    /// The oldest go, and this copy's own always stays. Each reinstall leaves a backup
    /// behind, and without this they would fill the store.
    public static func stale(in backups: [SettingsBackup], keeping limit: Int = 3, installID: UUID) -> [SettingsBackup] {
        Dictionary(grouping: backups, by: \.device).values.flatMap { sameDevice -> [SettingsBackup] in
            let own = sameDevice.filter { $0.id == installID }
            let others = sameDevice.filter { $0.id != installID }.sorted(by: isNewer)
            return Array(others.dropFirst(max(limit - own.count, 0)))
        }
        .sorted(by: isNewer)
    }

    private static func isNewer(_ first: SettingsBackup, than second: SettingsBackup) -> Bool {
        (first.savedAt, first.id.uuidString) > (second.savedAt, second.id.uuidString)
    }
}
