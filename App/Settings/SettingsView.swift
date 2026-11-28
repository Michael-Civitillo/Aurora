import AuroraCore
import SwiftUI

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
                            Text(member.emoji)
                                .font(.title2)
                                .frame(width: 44, height: 44)
                                .background(Color(member.color), in: Circle())
                            Text(member.name.isEmpty ? "New person" : member.name)
                                .foregroundStyle(Color.primary)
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
                Text("Each person gets a color and an emoji. Link their calendars and their events take on their color everywhere.")
            }
        }
        .navigationTitle("Family")
        .toolbar { EditButton() }
        .sheet(item: $editing) { member in
            FamilyMemberEditor(memberID: member.id)
                .environment(hub)
        }
    }
}

/// Edits one person. Changes save as they are made.
struct FamilyMemberEditor: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    let memberID: UUID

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

                Section("Emoji") {
                    // As many to a row as fit, so the grid works on a phone as well as an iPad.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 6)], spacing: 10) {
                        ForEach(Self.emojiChoices, id: \.self) { emoji in
                            Button {
                                binding(\.emoji).wrappedValue = emoji
                            } label: {
                                Text(emoji)
                                    .font(.title)
                                    .frame(width: 50, height: 50)
                                    .background(
                                        member?.emoji == emoji ? Color(member?.color ?? .sky).opacity(0.5) : Color.clear,
                                        in: Circle()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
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

                Section {
                    NavigationLink {
                        MemberCalendarsView(memberID: memberID)
                    } label: {
                        LabeledContent("Calendars", value: "\(member?.calendarIDs.count ?? 0) linked")
                    }
                } footer: {
                    Text("Events from linked calendars show in this person's color.")
                }
            }
            .navigationTitle(member?.name.isEmpty == false ? member?.name ?? "" : "New person")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var member: FamilyMember? {
        hub.settings.family.first { $0.id == memberID }
    }

    /// A binding to one field of this person, saved through the hub.
    private func binding<Value>(_ keyPath: WritableKeyPath<FamilyMember, Value>) -> Binding<Value> {
        let fallback = FamilyMember(name: "", emoji: "🙂", color: .sky)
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

/// Links calendars to a person. Uses the calendar tile's list of calendars.
struct MemberCalendarsView: View {
    @Environment(HubModel.self) private var hub
    let memberID: UUID
    @State private var calendars: [CalendarInfo] = []

    var body: some View {
        Form {
            if calendars.isEmpty {
                Text("No calendars to link yet. Connect the calendar from the Calendar tile first.")
                    .foregroundStyle(.subdued)
            }
            ForEach(calendars) { calendar in
                Toggle(isOn: isLinked(calendar)) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(Color(calendar.color))
                            .frame(width: 14, height: 14)
                        VStack(alignment: .leading) {
                            Text(calendar.title)
                            Text(calendar.account)
                                .font(.footnote)
                                .foregroundStyle(.subdued)
                        }
                    }
                }
            }
        }
        .navigationTitle("Calendars")
        .onAppear {
            calendars = hub.calendarService.calendars
        }
    }

    private func isLinked(_ calendar: CalendarInfo) -> Binding<Bool> {
        Binding(
            get: {
                hub.settings.family.first { $0.id == memberID }?.calendarIDs.contains(calendar.id) ?? false
            },
            set: { isLinked in
                hub.update { settings in
                    // A calendar belongs to one person, so linking it here unlinks it elsewhere.
                    for index in settings.family.indices {
                        if settings.family[index].id == memberID, isLinked {
                            settings.family[index].calendarIDs.insert(calendar.id)
                        } else {
                            settings.family[index].calendarIDs.remove(calendar.id)
                        }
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
                .onMove { source, destination in
                    hub.update { $0.modules.move(fromOffsets: source, toOffset: destination) }
                }
            } header: {
                Text("Tiles")
            } footer: {
                Text("Tap Edit and drag to reorder. Tiles fill the board from left to right, and the first one gets the most room.")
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
        .toolbar { EditButton() }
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
                Text("Aurora has no accounts and no analytics. Your settings stay on this \(ThisDevice.name).")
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
