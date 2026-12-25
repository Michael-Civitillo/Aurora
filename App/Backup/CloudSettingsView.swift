import AuroraCore
import SwiftUI

/// Settings, iCloud: whether the settings are backed up, whether the family's setup is
/// shared with their other devices, and what iCloud holds.
struct CloudSettingsView: View {
    @Environment(HubModel.self) private var hub
    @State private var restoring: SettingsBackup?
    @State private var isConfirmingDelete = false

    private var backup: CloudBackup { hub.cloudBackup }
    private var sync: DeviceSync { hub.deviceSync }

    var body: some View {
        Form {
            if backup.isOn {
                sharingSection
                savingSection
                otherBackupsSection
                deleteSection
            } else {
                unavailableSection
            }
        }
        .navigationTitle("iCloud")
        .confirmationDialog(
            "Replace this \(ThisDevice.name)'s settings with the backup?",
            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
            titleVisibility: .visible,
            presenting: restoring
        ) { chosen in
            Button("Restore", role: .destructive) { backup.restore(chosen, isChosen: true) }
        } message: { chosen in
            Text("Everything in Settings changes to the backup saved \(BackupText.when(chosen.savedAt, style: hub.settings.timeStyle)).\(sync.isOn ? " The family, parks and starred rides change on your other devices too." : "")")
        }
    }

    private var sharingSection: some View {
        Section {
            Toggle("Share with your other devices", isOn: hub.binding(\.backup.sharesWithDevices))
            if sync.isOn, sync.problem == nil, let looked = sync.lastLookedAt {
                LabeledContent("Last checked", value: BackupText.when(looked, style: hub.settings.timeStyle))
            }
            if let problem = sync.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Set up once")
        } footer: {
            Text("Your family, the parks you follow, the ones left out of tonight's pick, your starred rides and your ride alerts stay the same on every iPad and iPhone signed in to the same iCloud account, so someone you remove here is removed there too. The board's layout, photos, linked calendars, the emergency page and everything else stay with each device.")
        }
    }

    private var savingSection: some View {
        Section {
            Toggle("Save settings to iCloud", isOn: hub.binding(\.backup.savesToICloud))
            if hub.settings.backup.savesToICloud {
                LabeledContent("This \(ThisDevice.name)", value: savedText)
            }
            if let problem = backup.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Aurora keeps a copy of everything in Settings, the emergency page included, in your own iCloud and updates it whenever something changes. A new install of Aurora on an \(ThisDevice.name) signed in to the same iCloud account picks it up by itself. Calendar events and photos are not copied, and Aurora asks for access to them again.")
        }
    }

    @ViewBuilder
    private var otherBackupsSection: some View {
        let others = backup.otherBackups
        if !others.isEmpty {
            Section {
                ForEach(others) { other in
                    Button {
                        restoring = other
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(other.device), \(BackupText.when(other.savedAt, style: hub.settings.timeStyle))")
                                    .foregroundStyle(Color.primary)
                                Text(summary(of: other))
                                    .font(.footnote)
                                    .foregroundStyle(.subdued)
                            }
                            Spacer(minLength: 8)
                            Text("Restore")
                        }
                    }
                }
            } header: {
                Text("Other backups")
            } footer: {
                Text("These come from other copies of Aurora, such as one installed before this one. Restoring a backup replaces everything in Settings on this \(ThisDevice.name).")
            }
        }
    }

    @ViewBuilder
    private var deleteSection: some View {
        if !hub.settings.backup.savesToICloud, !backup.backups.isEmpty {
            Section {
                Button("Delete All Backups", role: .destructive) { isConfirmingDelete = true }
                    .confirmationDialog("Delete Aurora's backups from iCloud?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                        Button("Delete All Backups", role: .destructive) { backup.deleteAllBackups() }
                    } message: {
                        Text("The settings on this \(ThisDevice.name) stay as they are.")
                    }
            } footer: {
                Text("Removes every backup Aurora keeps in iCloud, those from other devices included.")
            }
        }
        if !hub.settings.backup.sharesWithDevices, sync.isInICloud {
            Section {
                Button("Remove the Shared Setup", role: .destructive) { sync.removeFromICloud() }
            } footer: {
                Text("Takes the family, parks, starred rides and ride alerts your devices share out of iCloud. They stay on each device. A device that still shares puts them back.")
            }
        }
    }

    private var unavailableSection: some View {
        Section {
            if hub.isDemo {
                Text("The demo family is not backed up or shared.")
                    .foregroundStyle(.subdued)
            } else {
                Text("This copy of Aurora was built without iCloud, so its settings stay on this \(ThisDevice.name). They can't be backed up, or shared with your other devices.")
                Text("iCloud needs a paid Apple Developer membership. With one, add AURORA_ICLOUD = YES to Config/Local.xcconfig and build Aurora again. The README has the steps.")
                    .font(.callout)
                    .foregroundStyle(.subdued)
            }
        }
    }

    private var savedText: String {
        guard let savedAt = backup.lastSavedAt else { return "Not saved yet" }
        return "Saved \(BackupText.when(savedAt, style: hub.settings.timeStyle))"
    }

    private func summary(of other: SettingsBackup) -> String {
        let people = other.settings.family.count
        let tiles = other.settings.enabledModuleIDs.count
        var parts = [
            people == 1 ? "1 person" : "\(people) people",
            tiles == 1 ? "1 tile" : "\(tiles) tiles"
        ]
        if backup.isRestored(other) {
            parts.append("restored to this \(ThisDevice.name)")
        }
        return parts.joined(separator: ", ")
    }
}

/// On the home board: a backup found after this copy was set up, word that one went in by
/// itself, or that damaged settings were lost with none to replace them. A banner, so it
/// never covers the emergency page.
struct BackupBanner: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var backup: CloudBackup { hub.cloudBackup }

    var body: some View {
        if let offer = backup.offer {
            let reason = backup.isOwn(offer) ? "The settings on this \(ThisDevice.name) were damaged. " : ""
            let when = BackupText.when(offer.savedAt, style: hub.settings.timeStyle)
            card(
                title: "Bring back your setup?",
                detail: "\(reason)iCloud has Aurora's settings from \(when). Restoring them replaces what is set up here."
            ) {
                Button("Not Now") {
                    backup.declineOffer()
                    // The offer has said why.
                    hub.dismissStartedOver()
                }
                .buttonStyle(.bordered)
                Button("Restore") { backup.acceptOffer() }
                    .prominentButtonStyle()
            }
        } else if let restored = backup.restoredNotice {
            let when = BackupText.when(restored.savedAt, style: hub.settings.timeStyle)
            card(
                title: "Your setup is back",
                detail: backup.isOwn(restored)
                    ? "The settings on this \(ThisDevice.name) were damaged, so Aurora restored the iCloud backup saved \(when)."
                    : "Restored from the iCloud backup saved \(when). Aurora will ask for calendar and photo access again."
            ) {
                Button("OK") { backup.dismissRestoredNotice() }
                    .prominentButtonStyle()
            }
        } else if hub.hasStartedOver {
            card(
                title: "Aurora had to start over",
                detail: "The settings on this \(ThisDevice.name) were damaged and can't be read. The damaged file is kept, but Aurora has to be set up again.",
                symbol: "exclamationmark.triangle.fill",
                tint: .tangerine
            ) {
                Button("OK") { hub.dismissStartedOver() }
                    .prominentButtonStyle()
            }
        }
    }

    private func card(
        title: String,
        detail: String,
        symbol: String = "icloud.fill",
        tint: PaletteColor = .sky,
        @ViewBuilder buttons: () -> some View
    ) -> some View {
        let isCompact = sizeClass == .compact
        let layout = isCompact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            HStack(spacing: 14) {
                IconChip(symbol: symbol, tint: tint, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title3.weight(.bold))
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                buttons()
            }
        }
        .padding(isCompact ? 16 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard(tint: tint)
    }
}

/// When a backup was saved, in the family's clock style: "today at 3:42 PM", "Dec 9 at 3:42 PM".
enum BackupText {
    static func when(_ date: Date, style: TimeStyle) -> String {
        let today = LocalDay.today
        let day = LocalDay(date, in: .current)
        let dayText: String
        switch today.days(until: day) {
        case 0: dayText = "today"
        case -1: dayText = "yesterday"
        default: dayText = DayText.monthDay(day)
        }
        return "\(dayText) at \(ClockText.time(date, style: style))"
    }
}
