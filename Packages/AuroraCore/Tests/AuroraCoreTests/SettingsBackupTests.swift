import Foundation
import Testing
@testable import AuroraCore

private let installedAt = instant(nov26UTC)

private func backup(_ name: String, device: String = "iPad", savedDaysBeforeInstall days: Double, id: UUID = UUID()) -> SettingsBackup {
    var settings = HubSettings()
    settings.family = [FamilyMember(name: name, emoji: "🙂", color: .sky)]
    return SettingsBackup(id: id, device: device, savedAt: installedAt.addingTimeInterval(-days * 86_400), settings: settings)
}

private func names(_ backups: [SettingsBackup]) -> [String] {
    backups.map { $0.settings.family.first?.name ?? "" }
}

/// Keeping the settings in iCloud, and getting them back on a new install.
@Suite struct SettingsBackupTests {
    @Test func aBackupSurvivesTheStore() throws {
        var settings = HubSettings()
        settings.family = [FamilyMember(name: "Mia", emoji: "🦄", color: .orchid, calendarIDs: ["mia"])]
        settings.emergency.address = "45 Sample Lane"
        settings.countdowns.localCountdowns = [LocalCountdown(title: "Beach week", firstDay: LocalDay(year: 2026, month: 12, day: 20))]
        let saved = SettingsBackup(id: UUID(), device: "iPad", savedAt: installedAt, settings: settings)
        let values = [SettingsBackups.key(for: saved.id): try SettingsBackups.encode(saved)]
        #expect(SettingsBackups.all(in: values) == [saved])
        #expect(SettingsBackups.key(for: saved.id).utf8.count <= 64)   // the store's limit for a key
        #expect(try SettingsBackups.encode(saved).count < SettingsBackups.maxBytes)
    }

    @Test func onlyReadableBackupsAreListedNewestFirst() throws {
        let old = backup("Old", savedDaysBeforeInstall: 9)
        let new = backup("New", savedDaysBeforeInstall: 1)
        let values = [
            SettingsBackups.key(for: old.id): try SettingsBackups.encode(old),
            SettingsBackups.key(for: new.id): try SettingsBackups.encode(new),
            SettingsBackups.key(for: UUID()): Data("not a backup".utf8),
            "something-else": try SettingsBackups.encode(backup("Stray", savedDaysBeforeInstall: 0)),
        ]
        #expect(names(SettingsBackups.all(in: values)) == ["New", "Old"])
    }

    @Test func settingsFromBeforeBackupsStillLoad() throws {
        let settings = try JSONDecoder().decode(HubSettings.self, from: Data(#"{"units":"metric"}"#.utf8))
        #expect(settings.backup.savesToICloud)
    }

    @Test func aCopyThatIsAlreadySetUpDoesNotLookForABackup() {
        let setUp = BackupInstall.firstRun(hasSettings: true, now: installedAt)
        #expect(!setUp.awaitsRestore)
        let fresh = BackupInstall.firstRun(hasSettings: false, now: installedAt)
        #expect(fresh.awaitsRestore)
        #expect(fresh.installedAt == installedAt)
        #expect(fresh.id != setUp.id)
    }

    @Test func aNewInstallTakesUpTheNewestBackupFromItsKindOfDevice() {
        let install = BackupInstall.firstRun(hasSettings: false, now: installedAt)
        let backups = [
            backup("Last month", savedDaysBeforeInstall: 30),
            backup("Yesterday", savedDaysBeforeInstall: 1),
            backup("Phone", device: "iPhone", savedDaysBeforeInstall: 0.1),
            // Saved after this copy was installed, so it is another iPad that is in use.
            backup("Other iPad", savedDaysBeforeInstall: -2),
            backup("Own", savedDaysBeforeInstall: 0.5, id: install.id),
        ]
        #expect(SettingsBackups.candidate(in: backups, for: install, device: "iPad")?.settings.family.first?.name == "Yesterday")
        #expect(SettingsBackups.candidate(in: backups, for: install, device: "iPhone")?.settings.family.first?.name == "Phone")
        #expect(SettingsBackups.candidate(in: [], for: install, device: "iPad") == nil)
    }

    @Test func aBackupGoesInByItselfOnlyWhileNothingIsSetUp() {
        let waiting = BackupInstall.firstRun(hasSettings: false, now: installedAt)
        let found = backup("Yesterday", savedDaysBeforeInstall: 1)
        #expect(SettingsBackups.decision(for: waiting, candidate: found, isUntouched: true) == .restore(found))
        // Something was set up before the backup arrived, so the family is asked.
        #expect(SettingsBackups.decision(for: waiting, candidate: found, isUntouched: false) == .offer(found))
        #expect(SettingsBackups.decision(for: waiting, candidate: nil, isUntouched: true) == .nothing)

        var decided = waiting
        decided.awaitsRestore = false
        #expect(SettingsBackups.decision(for: decided, candidate: found, isUntouched: true) == .nothing)
        #expect(SettingsBackups.decision(for: decided, candidate: found, isUntouched: false) == .nothing)
    }

    @Test func aCopyWhoseSettingsWereDamagedGetsItsOwnBackupBack() throws {
        var install = BackupInstall.firstRun(hasSettings: true, now: installedAt)
        let own = backup("Own", savedDaysBeforeInstall: -20, id: install.id)
        let older = backup("Older install", savedDaysBeforeInstall: 5)
        let backups = [own, older]
        // While all is well its own backup is only ever replaced.
        #expect(SettingsBackups.decision(for: install, candidate: SettingsBackups.candidate(in: backups, for: install, device: "iPad"), isUntouched: true) == .nothing)
        #expect(!SettingsBackups.holdsOwn(for: install, in: backups, device: "iPad"))

        let damagedAt = own.savedAt.addingTimeInterval(3600)
        install.lostSettings(at: damagedAt)
        let candidate = SettingsBackups.candidate(in: backups, for: install, device: "iPad")
        #expect(candidate == own)
        #expect(SettingsBackups.decision(for: install, candidate: candidate, isUntouched: true) == .restore(own))
        // Once something has been set up again the family is asked, and the backup is kept
        // until they have answered.
        #expect(SettingsBackups.decision(for: install, candidate: candidate, isUntouched: false) == .offer(own))
        #expect(SettingsBackups.holdsOwn(for: install, in: backups, device: "iPad"))

        // What it remembers outlasts a restart, and an install from before this still loads.
        let saved = try JSONEncoder().encode(install)
        #expect(try JSONDecoder().decode(BackupInstall.self, from: saved) == install)
        install.settled()
        #expect(!install.awaitsRestore)
        #expect(!SettingsBackups.holdsOwn(for: install, in: backups, device: "iPad"))
        let settled = try JSONEncoder().encode(install)
        #expect(!String(decoding: settled, as: UTF8.self).contains("lostSettingsAt"))
        #expect(try JSONDecoder().decode(BackupInstall.self, from: settled) == install)
    }

    @Test func aBackupSavedSinceTheDamageIsNoneToGoBackTo() {
        var install = BackupInstall.firstRun(hasSettings: true, now: installedAt)
        install.lostSettings(at: installedAt.addingTimeInterval(86_400))
        let since = backup("Since", savedDaysBeforeInstall: -2, id: install.id)
        let other = backup("Older install", savedDaysBeforeInstall: 5)
        #expect(SettingsBackups.candidate(in: [since, other], for: install, device: "iPad") == nil)
        #expect(!SettingsBackups.holdsOwn(for: install, in: [since, other], device: "iPad"))
    }

    @Test func settingsAreSavedOnlyWhenTheyChange() {
        let install = BackupInstall.firstRun(hasSettings: true, now: installedAt)
        var settings = HubSettings()
        #expect(SettingsBackups.needsSaving(settings, as: install, in: []))
        let saved = SettingsBackup(id: install.id, device: "iPad", savedAt: installedAt, settings: settings)
        let others = [backup("Other", savedDaysBeforeInstall: 1), saved]
        #expect(!SettingsBackups.needsSaving(settings, as: install, in: others))
        settings.units = .metric
        #expect(SettingsBackups.needsSaving(settings, as: install, in: others))
    }

    @Test func oldBackupsAreClearedOutButNeverThisCopysOwn() {
        let own = backup("Own", savedDaysBeforeInstall: 50)
        let backups = [
            own,
            backup("A", savedDaysBeforeInstall: 1),
            backup("B", savedDaysBeforeInstall: 2),
            backup("C", savedDaysBeforeInstall: 3),
            backup("D", savedDaysBeforeInstall: 4),
            backup("Phone", device: "iPhone", savedDaysBeforeInstall: 90),
        ]
        // Three stay for the iPads: this copy's own and the two newest others.
        #expect(names(SettingsBackups.stale(in: backups, installID: own.id)) == ["C", "D"])
        // From a copy with no backup of its own yet, the three newest stay.
        #expect(names(SettingsBackups.stale(in: backups, installID: UUID())) == ["D", "Own"])
        #expect(SettingsBackups.stale(in: Array(backups.prefix(3)), installID: own.id).isEmpty)
        #expect(names(SettingsBackups.stale(in: backups, keeping: 1, installID: own.id)) == ["A", "B", "C", "D"])
    }
}
