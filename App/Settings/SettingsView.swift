import AuroraCore
import PhotosUI
import SwiftUI
import UIKit

/// Everything a family can change, grouped by what it affects.
struct SettingsView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        FamilySettingsView()
                    } label: {
                        SettingsLabel("Family", symbol: "person.2.fill", tint: .mint)
                    }
                    NavigationLink {
                        EmergencySettingsView()
                    } label: {
                        SettingsLabel("Emergency info", symbol: "staroflife.fill", color: EmergencyStyle.red)
                    }
                    NavigationLink {
                        BoardSettingsView()
                    } label: {
                        SettingsLabel("Home board and look", symbol: "square.grid.2x2.fill", tint: .ocean)
                    }
                    // Hub mode and the photo frame are for an iPad on the wall, not a phone.
                    if !hub.isPhone {
                        NavigationLink {
                            HubModeSettingsView()
                        } label: {
                            SettingsLabel("Hub mode", symbol: "moon.zzz.fill", tint: .grape)
                        }
                        NavigationLink {
                            PhotoFrameSettingsView()
                        } label: {
                            SettingsLabel("Photo frame", symbol: "photo.on.rectangle.angled", tint: .bubblegum)
                        }
                    }
                    NavigationLink {
                        BriefingSettingsView()
                    } label: {
                        SettingsLabel("Morning briefing", symbol: "sunrise.fill", tint: .tangerine)
                    }
                    NavigationLink {
                        SiriHelpView()
                    } label: {
                        SettingsLabel("Ask Siri", symbol: "waveform", tint: .orchid)
                    }
                }

                Section("Tiles") {
                    ForEach(hub.modules.indices, id: \.self) { index in
                        moduleLink(hub.modules[index])
                    }
                }

                Section {
                    NavigationLink {
                        BackupSettingsView()
                    } label: {
                        SettingsLabel("iCloud backup", symbol: "icloud.fill", tint: .sky)
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        SettingsLabel("About and credits", symbol: "info", color: .gray)
                    }
                }

                if let problem = hub.saveProblem {
                    Section {
                        Label("Settings could not be saved: \(problem)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { hub.isShowingSettings = false }
                }
            }
        }
    }

    @ViewBuilder
    private func moduleLink(_ module: any HubModule) -> some View {
        if let pane = module.settingsPane() {
            NavigationLink {
                pane
                    .environment(\.hubTint, module.tint)
            } label: {
                SettingsLabel(module.title, symbol: module.symbol, tint: module.tint)
            }
        }
    }
}

// MARK: Family

struct FamilySettingsView: View {
    @Environment(HubModel.self) private var hub
    @State private var editing: FamilyMember?

    var body: some View {
        Form {
            Section {
                ForEach(hub.settings.family) { member in
                    Button {
                        editing = member
                    } label: {
                        HStack(spacing: 12) {
                            MemberAvatar(member, size: 44, emojiFont: .title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.name.isEmpty ? "New person" : member.name)
                                    .foregroundStyle(Color.primary)
                                Text(linkedCalendars(member))
                                    .font(.footnote)
                                    .foregroundStyle(.subdued)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .onDelete { offsets in
                    hub.update { settings in
                        settings.family.remove(atOffsets: offsets)
                        // Their allergies and medicines go with them.
                        settings.emergency.removeHealthNotes(notIn: settings.family)
                    }
                }
                .onMove { source, destination in
                    hub.update { $0.family.move(fromOffsets: source, toOffset: destination) }
                }

                Button {
                    let member = FamilyMember(name: "", emoji: "🙂", color: FamilyMember.nextColor(for: hub.settings.family))
                    hub.update { $0.family.append(member) }
                    editing = member
                } label: {
                    Label("Add someone", systemImage: "plus.circle.fill")
                }
            } footer: {
                Text("Each person gets a color and an emoji or a photo. Tap someone to link their calendars: their events take on their color everywhere, and tapping them on the home board shows only their events.")
            }
        }
        .navigationTitle("Family")
        .toolbar { EditButton() }
        .sheet(item: $editing) { member in
            FamilyMemberEditor(memberID: member.id)
                .environment(hub)
        }
    }

    /// "2 calendars linked", counting only calendars still on this device.
    private func linkedCalendars(_ member: FamilyMember) -> String {
        let service = hub.calendarService
        let count = service.access == .granted
            ? member.calendarIDs.intersection(service.calendars.map(\.id)).count
            : member.calendarIDs.count
        switch count {
        case 0: return "No calendars linked"
        case 1: return "1 calendar linked"
        default: return "\(count) calendars linked"
        }
    }
}

/// Edits one person. Changes save as they are made.
struct FamilyMemberEditor: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    let memberID: UUID
    /// A photo picked from the library, until it has been made into their picture.
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var isPreparingPhoto = false
    @State private var photoProblem: String?

    private static let emojiChoices = [
        "🙂", "😎", "🦄", "🚀", "🐶", "🐱", "🦊", "🐼", "🦁", "🐸", "🦖", "🐙",
        "🌟", "🌈", "⚽️", "🏀", "🎨", "🎮", "🎧", "📚", "🍕", "🧁", "🎢", "🏰",
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: binding(\.name))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                }

                // Their calendars come straight after the name, in view as the page
                // opens: below the picture and colors they were easy to miss.
                MemberCalendarLinks(memberID: memberID)

                Section {
                    PhotosPicker(selection: $pickedPhoto, matching: .images) {
                        HStack(spacing: 14) {
                            MemberAvatar(member ?? Self.fallback, size: 56, emojiFont: .system(size: 30))
                            Text(hasPhoto ? "Choose Another Photo" : "Choose a Photo")
                            Spacer(minLength: 0)
                            if isPreparingPhoto {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isPreparingPhoto)
                    if hasPhoto {
                        Button("Remove Photo", role: .destructive) {
                            binding(\.photoID).wrappedValue = nil
                        }
                    }
                    // As many to a row as fit, so the grid works on a phone as well as an iPad.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 6)], spacing: 10) {
                        ForEach(Self.emojiChoices, id: \.self) { emoji in
                            let isChosen = !hasPhoto && member?.emoji == emoji
                            Button {
                                useEmoji(emoji)
                            } label: {
                                Text(emoji)
                                    .font(.title)
                                    .frame(width: 50, height: 50)
                                    .background(
                                        isChosen ? Color(member?.color ?? .sky).opacity(0.5) : Color.clear,
                                        in: Circle()
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isChosen ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Picture")
                } footer: {
                    if let photoProblem {
                        Text(photoProblem)
                            .foregroundStyle(PaletteColor.coral.ink)
                    } else {
                        Text(photoFooter)
                    }
                }
                .onChange(of: pickedPhoto) { _, item in
                    guard let item else { return }
                    Task { await usePhoto(item) }
                }

                Section("Color") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 8)], spacing: 10) {
                        ForEach(PaletteColor.allCases, id: \.self) { color in
                            Button {
                                binding(\.color).wrappedValue = color
                            } label: {
                                Circle()
                                    .fill(Color(color))
                                    .frame(width: 40, height: 40)
                                    .overlay {
                                        if member?.color == color {
                                            Image(systemName: "checkmark")
                                                .font(.headline.weight(.heavy))
                                                .foregroundStyle(.black.opacity(0.75))
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.displayName)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle(member?.name.isEmpty == false ? member?.name ?? "" : "New person")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                // An account added in the iPad's Settings a moment ago shows up here.
                hub.calendarService.refreshAccess()
                hub.calendarService.changed()
            }
        }
    }

    private var member: FamilyMember? {
        hub.settings.family.first { $0.id == memberID }
    }

    private static let fallback = FamilyMember(name: "", emoji: "🙂", color: .sky)

    /// True when their photo is on this device, so it shows in place of the emoji.
    private var hasPhoto: Bool {
        member.map { hub.familyPhotos.hasPhoto($0) } ?? false
    }

    private var photoFooter: String {
        let device = ThisDevice.name
        let kept = CloudBackup.isBuiltIn
            ? "A photo stays on this \(device): the iCloud backup keeps the emoji instead."
            : "A photo stays on this \(device)."
        return "Choose a photo from the \(device)'s library, or an emoji. \(kept)"
    }

    /// Makes the picked photo into their picture.
    @MainActor
    private func usePhoto(_ item: PhotosPickerItem) async {
        isPreparingPhoto = true
        photoProblem = nil
        defer {
            isPreparingPhoto = false
            pickedPhoto = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw FamilyPhotoError.unreadable }
            let id = try await hub.familyPhotos.add(data)
            binding(\.photoID).wrappedValue = id
        } catch {
            photoProblem = FamilyPhotoError.unreadable.localizedDescription
        }
    }

    /// Shows an emoji in place of their photo, if they had one.
    private func useEmoji(_ emoji: String) {
        photoProblem = nil
        hub.update { settings in
            guard let index = settings.family.firstIndex(where: { $0.id == memberID }) else { return }
            settings.family[index].emoji = emoji
            settings.family[index].photoID = nil
        }
    }

    /// A binding to one field of this person, saved through the hub.
    private func binding<Value>(_ keyPath: WritableKeyPath<FamilyMember, Value>) -> Binding<Value> {
        let fallback = Self.fallback
        return Binding(
            get: { (member ?? fallback)[keyPath: keyPath] },
            set: { newValue in
                hub.update { settings in
                    guard let index = settings.family.firstIndex(where: { $0.id == memberID }) else { return }
                    settings.family[index][keyPath: keyPath] = newValue
                }
            }
        )
    }
}

/// The calendars on this device, gathered by account, each with a switch that links it
/// to one person. A whole account links with one switch. A person's events show in
/// their color, and the calendar can show only theirs. These are sections for a form.
struct MemberCalendarLinks: View {
    @Environment(HubModel.self) private var hub
    let memberID: UUID

    var body: some View {
        let service = hub.calendarService
        switch service.access {
        case .granted:
            if service.calendars.isEmpty {
                Section {
                    noCalendars
                } header: {
                    Text("Calendars")
                }
            } else {
                let accounts = service.calendars.byAccount
                ForEach(accounts) { account in
                    Section {
                        rows(for: account)
                    } header: {
                        Text(account.title.isEmpty ? "Calendars" : "Calendars in \(account.title)")
                    } footer: {
                        if account.id == accounts.last?.id {
                            Text("Link the calendars that hold \(possessive) events. They show in \(possessive) color, and tapping \(name) on the home board or in the calendar shows only those. A calendar belongs to one person, so linking it here takes it from anyone else.")
                        }
                    }
                }
            }
        case .notAsked:
            Section {
                Text("Aurora shows the calendars already on this \(ThisDevice.name). Connect them, then link the ones that hold \(possessive) events.")
                    .foregroundStyle(.subdued)
                Button("Connect Calendar") {
                    Task { await service.requestAccess() }
                }
            } header: {
                Text("Calendars")
            }
        case .writeOnly, .denied:
            Section {
                Text("Calendar access is off. Allow full access for Aurora in the \(ThisDevice.name)'s Settings, then link the calendars that hold \(possessive) events.")
                    .foregroundStyle(.subdued)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            } header: {
                Text("Calendars")
            }
        }
    }

    private var member: FamilyMember? {
        hub.settings.family.first { $0.id == memberID }
    }

    /// "Mia", or "this person" before they have a name.
    private var name: String {
        let name = member?.name ?? ""
        return name.isEmpty ? "this person" : name
    }

    /// "Mia's"
    private var possessive: String {
        "\(name)'s"
    }

    /// Calendars that feed the meals and countdown tiles. Their events stay off the
    /// calendar, so there is nothing to link.
    private var dedicated: [String: String] {
        hub.module(of: CalendarModule.self)?.store.dedicatedCalendarIDs ?? [:]
    }

    /// Shown when the device has no calendar account at all, as a new or shared iPad may not.
    private var noCalendars: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No calendars on this \(ThisDevice.name) yet")
                .font(.headline)
            Text("Aurora shows the calendars of the accounts on this \(ThisDevice.name). To add the iCloud, Google or other account that holds your family's calendars, open the \(ThisDevice.name)'s Settings app, go to \(Self.accountsPath), and choose Add Account. Its calendars then appear here, ready to link.")
                .font(.subheadline)
                .foregroundStyle(.subdued)
        }
        .padding(.vertical, 4)
    }

    /// Where the Settings app keeps calendar accounts, which moved in iOS 18.
    private static var accountsPath: String {
        if #available(iOS 18, *) {
            return "Apps, then Calendar, then Calendar Accounts"
        }
        return "Calendar, then Accounts"
    }

    @ViewBuilder
    private func rows(for account: CalendarAccount) -> some View {
        let claimed = dedicated
        let linkable = account.calendars.filter { claimed[$0.id] == nil }
        if linkable.count > 1 {
            Toggle(isOn: areLinked(linkable)) {
                Text(account.title.isEmpty ? "All of these" : "All of \(account.title)")
                    .fontWeight(.semibold)
            }
        }
        ForEach(account.calendars) { calendar in
            if let use = claimed[calendar.id] {
                HStack {
                    label(calendar, note: nil)
                    Spacer()
                    Text(use)
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
            } else {
                Toggle(isOn: areLinked([calendar])) {
                    label(calendar, note: note(for: calendar))
                }
            }
        }
    }

    private func label(_ calendar: CalendarInfo, note: String?) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(calendar.color))
                .frame(width: 14, height: 14)
            VStack(alignment: .leading) {
                Text(calendar.title)
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
            }
        }
    }

    /// Who has the calendar now, when it is someone else, or that the calendar is hidden.
    private func note(for calendar: CalendarInfo) -> String? {
        if let owner = hub.settings.family.owner(ofCalendar: calendar.id), owner.id != memberID {
            return "Linked to \(owner.name.isEmpty ? "someone else" : owner.name)"
        }
        if hub.settings.calendar.hiddenCalendarIDs.contains(calendar.id) {
            return "Hidden on the calendar"
        }
        return nil
    }

    /// One switch for a calendar, or for a whole account's calendars at once.
    private func areLinked(_ calendars: [CalendarInfo]) -> Binding<Bool> {
        let ids = Set(calendars.map(\.id))
        return Binding(
            get: { ids.isSubset(of: member?.calendarIDs ?? []) },
            set: { isLinked in
                hub.update { settings in
                    if isLinked {
                        settings.family.link(calendars: ids, to: memberID)
                    } else {
                        settings.family.unlink(calendars: ids)
                    }
                }
            }
        )
    }
}

// MARK: Home board and look

struct BoardSettingsView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        Form {
            Section {
                ForEach(hub.settings.modules) { slot in
                    if let module = hub.module(slot.id) {
                        Toggle(isOn: isEnabled(slot.id)) {
                            SettingsLabel(module.title, symbol: module.symbol, tint: module.tint)
                        }
                    }
                }
            } header: {
                Text("Tiles")
            } footer: {
                Text("Switch off the tiles you don't use. The others share the room.")
            }

            Section {
                Button {
                    hub.startArranging()
                } label: {
                    Label("Arrange the board", systemImage: "rectangle.3.group")
                }
                .disabled(hub.settings.enabledModuleIDs.isEmpty)
                Toggle("Lock the layout", isOn: hub.binding(\.board.isLocked))
            } header: {
                Text("Layout")
            } footer: {
                if hub.isPhone {
                    Text("Put the tiles in the order you like and choose how tall each one is. Touching and holding a tile on the home board starts arranging too, unless the layout is locked.")
                } else {
                    Text("Drag tiles to move them, and drag the bars between them to resize. Landscape and portrait each keep their own layout. Touching and holding a tile on the home board starts arranging too. Lock the layout so little hands can't; this button still works.")
                }
            }

            Section("Theme") {
                ForEach(AuroraTheme.all) { theme in
                    Button {
                        hub.update { $0.themeID = theme.id }
                    } label: {
                        HStack(spacing: 14) {
                            LinearGradient(colors: theme.sky + theme.lights.prefix(2), startPoint: .topLeading, endPoint: .bottomTrailing)
                                .frame(width: 72, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(theme.name)
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if hub.settings.themeID == theme.id {
                                Image(systemName: "checkmark")
                                    .font(.headline)
                            }
                        }
                    }
                }
            }

            Section("Clock and units") {
                Picker("Clock", selection: hub.binding(\.timeStyle)) {
                    Text("Match this \(ThisDevice.name)").tag(TimeStyle.system)
                    Text("12-hour").tag(TimeStyle.twelveHour)
                    Text("24-hour").tag(TimeStyle.twentyFourHour)
                }
                Picker("Units", selection: hub.binding(\.units)) {
                    Text("Fahrenheit, mph").tag(UnitSystem.us)
                    Text("Celsius, km/h").tag(UnitSystem.metric)
                }
            }
        }
        .navigationTitle("Home board and look")
    }

    private func isEnabled(_ id: String) -> Binding<Bool> {
        Binding(
            get: { hub.settings.modules.first { $0.id == id }?.isEnabled ?? false },
            set: { isEnabled in
                hub.update { settings in
                    guard let index = settings.modules.firstIndex(where: { $0.id == id }) else { return }
                    settings.modules[index].isEnabled = isEnabled
                }
            }
        )
    }
}

// MARK: Hub mode

struct HubModeSettingsView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        Form {
            Section {
                Toggle("Keep the screen awake", isOn: hub.binding(\.hubMode.keepAwake))
            } footer: {
                Text("While Aurora is on screen, the iPad will not lock itself. Keep it plugged in.")
            }

            Section {
                Toggle("Dim at night", isOn: hub.binding(\.hubMode.dimAtNight))
                if hub.settings.hubMode.dimAtNight {
                    DatePicker("From", selection: hub.timeOfDay(\.hubMode.nightStartMinute), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: hub.timeOfDay(\.hubMode.nightEndMinute), displayedComponents: .hourAndMinute)
                    VStack(alignment: .leading) {
                        Text("How dark")
                        Slider(value: hub.binding(\.hubMode.nightDimming), in: 0.2...0.9)
                    }
                }
            } footer: {
                Text("A touch brightens the screen again for a little while.")
            }

            Section {
                Picker("Return to the home board", selection: hub.binding(\.hubMode.returnHomeAfterSeconds)) {
                    Text("Never").tag(0)
                    Text("After 2 minutes").tag(120)
                    Text("After 5 minutes").tag(300)
                    Text("After 15 minutes").tag(900)
                }
            } footer: {
                Text("If a screen is left open and nobody touches the iPad, Aurora goes back to the home board.")
            }

            Section("Locking the iPad to Aurora") {
                Text("To stop little hands from leaving the app, turn on Guided Access in the iPad's Settings under Accessibility, then triple-click the top button while Aurora is open.")
                    .font(.callout)
                    .foregroundStyle(.subdued)
            }
        }
        .navigationTitle("Hub mode")
    }
}

// MARK: About

struct AboutView: View {
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Aurora")
                        .font(.title.weight(.heavy))
                    Text("A family hub for the iPad and iPhone. Open source under the MIT license.")
                        .foregroundStyle(.subdued)
                    Text("Version \(Self.version)")
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
                .padding(.vertical, 4)
            }

            Section("Where the data comes from") {
                credit(
                    "Ride waits and park hours",
                    detail: "ThemeParks.wiki, a community project. The numbers are unofficial and can lag or be wrong.",
                    link: "https://themeparks.wiki"
                )
                credit(
                    "Weather",
                    detail: "Weather data by Open-Meteo.com, licensed CC BY 4.0.",
                    link: "https://open-meteo.com"
                )
                credit(
                    "Weather warnings",
                    detail: "The US National Weather Service. Free and public, for the United States and its territories.",
                    link: "https://www.weather.gov"
                )
                credit(
                    "Drive times",
                    detail: "Apple Maps, with live traffic. Where each drive starts goes only to Apple Maps.",
                    link: nil
                )
                credit(
                    "Crowd levels",
                    detail: "Queue-Times.com's crowd calendar, read from its pages twice a day. The levels are its predictions, not the parks' own.",
                    link: "https://queue-times.com"
                )
                credit(
                    "Rain radar",
                    detail: "RainViewer. Free for personal use.",
                    link: "https://www.rainviewer.com"
                )
                credit(
                    "Calendar",
                    detail: "Read from the calendars on this \(ThisDevice.name). Events never leave the device.",
                    link: nil
                )
            }

            Section("Good to know") {
                Text("Aurora is not affiliated with, endorsed by, or sponsored by The Walt Disney Company, Universal Destinations & Experiences, or any park operator. Park and attraction names belong to their owners and are shown only to identify them.")
                    .font(.callout)
                    .foregroundStyle(.subdued)
                Text(CloudBackup.isBuiltIn
                    ? "Aurora has no accounts of its own and no analytics. Your settings stay on this \(ThisDevice.name), with a copy in your own iCloud unless you switch that off under iCloud backup."
                    : "Aurora has no accounts and no analytics. Your settings stay on this \(ThisDevice.name).")
                    .font(.callout)
                    .foregroundStyle(.subdued)
            }
        }
        .navigationTitle("About")
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    }

    @ViewBuilder
    private func credit(_ title: String, detail: String, link: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.subdued)
            if let link, let url = URL(string: link) {
                Link(link, destination: url)
                    .font(.callout)
            }
        }
        .padding(.vertical, 2)
    }
}
