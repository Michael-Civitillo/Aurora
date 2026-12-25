import AuroraCore
import SwiftUI

/// The two lists of people on the emergency page.
enum EmergencyList: Hashable {
    case family
    case doctors

    var keyPath: WritableKeyPath<HubSettings, [EmergencyContact]> {
        switch self {
        case .family: \.emergency.contacts
        case .doctors: \.emergency.doctors
        }
    }
}

/// A person on one of the emergency page's lists.
struct EmergencyContactReference: Identifiable, Hashable {
    let list: EmergencyList
    let id: UUID
}

/// Where a family fills in the emergency page. Everything stays on this device, and in the
/// family's own iCloud when they back their settings up there.
struct EmergencySettingsView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editingContact: EmergencyContactReference?
    @State private var editingHealth: FamilyMember?

    var body: some View {
        Form {
            if !hub.isShowingEmergency {
                Section {
                    Button {
                        hub.showEmergency()
                    } label: {
                        Label("Open the emergency page", systemImage: "staroflife.fill")
                    }
                } footer: {
                    Text("The red button beside Settings on the home board opens it too.")
                }
            }

            Section {
                TextField("911", text: hub.binding(\.emergency.emergencyNumber))
                    .keyboardType(.phonePad)
            } header: {
                Text("Number for police, fire and ambulance")
            } footer: {
                PhoneNumberCheck(text: hub.settings.emergency.emergencyNumber)
            }

            Section {
                TextField("Street, town, and the nearest cross street", text: hub.binding(\.emergency.address), axis: .vertical)
                    .lineLimit(2...4)
                    .textContentType(.fullStreetAddress)
            } header: {
                Text("Home address")
            } footer: {
                Text("The page leads with this in large type, because it's the first thing an emergency dispatcher asks for.")
            }

            emergencyContactSection
            contactSection(.family)
            contactSection(.doctors)

            Section {
                if hub.settings.family.isEmpty {
                    Text("Add your family under Family in Settings, then note each person's allergies and medicines here.")
                        .foregroundStyle(.subdued)
                }
                ForEach(hub.settings.family) { member in
                    Button {
                        editingHealth = member
                    } label: {
                        healthRow(member)
                    }
                }
            } header: {
                Text("Allergies and medicines")
            } footer: {
                Text("For each person: allergies, medicines and where they're kept, and anything else a sitter must know, such as asthma.")
            }

            Section {
                TextField("Bedtimes, where the first-aid kit is, house rules", text: hub.binding(\.emergency.notes), axis: .vertical)
                    .lineLimit(3...10)
            } header: {
                Text("Notes for the sitter")
            } footer: {
                Text(privacy)
            }
        }
        .navigationTitle("Emergency info")
        .toolbar { EditButton() }
        .sheet(item: $editingContact, onDismiss: removeBlankContacts) { reference in
            EmergencyContactEditor(reference: reference)
                .environment(hub)
        }
        .sheet(item: $editingHealth) { member in
            HealthNoteEditor(memberID: member.id)
                .environment(hub)
        }
    }

    private var privacy: String {
        let place = hub.cloudBackup.hasCopyInICloud
            ? "Emergency info is kept on this \(ThisDevice.name), with a copy in your own iCloud backup, and Aurora never sends it anywhere else."
            : "Emergency info is kept on this \(ThisDevice.name) only, and Aurora never sends it anywhere."
        return place + " Anyone using the \(ThisDevice.name) can see it."
    }

    /// Who to call if the sitter can't reach the parents. The page shows them at the top.
    private var emergencyContactSection: some View {
        let contact = hub.settings.emergency.emergencyContact
        return Section {
            TextField("Name, such as Aunt Jess", text: hub.binding(\.emergency.emergencyContact.name))
                .textInputAutocapitalization(.words)
                .textContentType(.name)
            TextField("Who they are, such as Neighbor", text: hub.binding(\.emergency.emergencyContact.role))
            TextField("Phone number", text: hub.binding(\.emergency.emergencyContact.phone))
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
            if !contact.isBlank {
                Button("Remove emergency contact", role: .destructive) {
                    hub.update { $0.emergency.emergencyContact = .noEmergencyContact }
                }
            }
        } header: {
            Text("Emergency contact")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                PhoneNumberCheck(text: contact.phone)
                Text("Someone close by to call if the sitter can't reach you, such as a grandparent or a neighbor. The page shows them at the top, with the address.")
            }
        }
    }

    @ViewBuilder
    private func contactSection(_ list: EmergencyList) -> some View {
        let contacts = hub.settings[keyPath: list.keyPath]
        Section {
            ForEach(contacts) { contact in
                Button {
                    editingContact = EmergencyContactReference(list: list, id: contact.id)
                } label: {
                    contactRow(contact)
                }
            }
            .onDelete { offsets in
                hub.update { $0[keyPath: list.keyPath].remove(atOffsets: offsets) }
            }
            .onMove { source, destination in
                hub.update { $0[keyPath: list.keyPath].move(fromOffsets: source, toOffset: destination) }
            }

            Button {
                let contact = EmergencyContact(name: "", phone: "")
                hub.update { $0[keyPath: list.keyPath].append(contact) }
                editingContact = EmergencyContactReference(list: list, id: contact.id)
            } label: {
                Label(list == .family ? "Add someone to call" : "Add a doctor or help line", systemImage: "plus.circle.fill")
            }
        } header: {
            Text(list == .family ? "Parents and family" : "Doctors and help lines")
        } footer: {
            switch list {
            case .family:
                if hub.isPhone {
                    Text("Parents first, then grandparents, neighbors and friends who can help. On the page, tapping a number shows it with a button to call it.")
                } else {
                    Text("Parents first, then grandparents, neighbors and friends who can help. On the page, tapping a number shows a code the sitter's phone can scan to call it.")
                }
            case .doctors:
                Text("Poison Control is the number for the US. Swipe it away if you live somewhere else.")
            }
        }
    }

    private func contactRow(_ contact: EmergencyContact) -> some View {
        let number = Text(contact.phone.isEmpty ? "No number" : contact.phone)
            .monospacedDigit()
            .foregroundStyle(.subdued)
        // Beside the name, or under it in the largest text, which would break it into pieces.
        let isStacked = typeSize.isAccessibilitySize
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name.isEmpty ? "New person" : contact.name)
                    .foregroundStyle(Color.primary)
                if !contact.role.isEmpty {
                    Text(contact.role)
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
                if isStacked {
                    number
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            Spacer()
            if !isStacked { number }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.tertiaryLabel))
        }
    }

    private func healthRow(_ member: FamilyMember) -> some View {
        let lines = hub.settings.emergency.healthNote(for: member.id)?.lines ?? []
        return HStack(spacing: 12) {
            MemberAvatar(member, size: 44, emojiFont: .title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.name.isEmpty ? "New person" : member.name)
                    .foregroundStyle(Color.primary)
                Text(lines.isEmpty ? "Nothing added" : lines.map(\.text).joined(separator: "  ·  "))
                    .font(.footnote)
                    .foregroundStyle(.subdued)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.tertiaryLabel))
        }
    }

    /// People added and then left empty are not kept.
    private func removeBlankContacts() {
        hub.update { settings in
            settings.emergency.contacts.removeAll(where: \.isBlank)
            settings.emergency.doctors.removeAll(where: \.isBlank)
        }
    }
}

/// A note under a phone number when the page can't call it, or would not dial every
/// digit typed, such as an extension.
private struct PhoneNumberCheck: View {
    let text: String

    var body: some View {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            EmptyView()
        } else if let number = PhoneNumber.dialable(text) {
            if !PhoneNumber.dialsEveryDigit(text) {
                Text("Calling from the page dials \(number).")
            }
        } else {
            Text("This doesn't look like one phone number, so the page can't call it. Type it in digits.")
        }
    }
}

/// Edits one person to call. Changes save as they are made.
struct EmergencyContactEditor: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    let reference: EmergencyContactReference

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField(isDoctor ? "Such as Dr. Rivera" : "Such as Alex", text: binding(\.name))
                        .textInputAutocapitalization(.words)
                        .textContentType(.name)
                }
                Section("Who they are") {
                    TextField(isDoctor ? "Such as Pediatrician or Dentist" : "Such as Mom, Grandma or Neighbor", text: binding(\.role))
                }
                Section {
                    TextField("Phone number", text: binding(\.phone))
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                } header: {
                    Text("Phone number")
                } footer: {
                    PhoneNumberCheck(text: contact?.phone ?? "")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var isDoctor: Bool {
        reference.list == .doctors
    }

    private var contact: EmergencyContact? {
        hub.settings[keyPath: reference.list.keyPath].first { $0.id == reference.id }
    }

    private var title: String {
        if let name = contact?.name, !name.isEmpty { return name }
        return isDoctor ? "New doctor or help line" : "New person to call"
    }

    /// A binding to one field of this person, saved through the hub.
    private func binding(_ keyPath: WritableKeyPath<EmergencyContact, String>) -> Binding<String> {
        let list = reference.list.keyPath
        let id = reference.id
        return Binding(
            get: { contact?[keyPath: keyPath] ?? "" },
            set: { newValue in
                hub.update { settings in
                    guard let index = settings[keyPath: list].firstIndex(where: { $0.id == id }) else { return }
                    settings[keyPath: list][index][keyPath: keyPath] = newValue
                }
            }
        )
    }
}

/// Edits one person's allergies, medicines and notes. Changes save as they are made.
struct HealthNoteEditor: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dismiss) private var dismiss
    let memberID: UUID

    var body: some View {
        NavigationStack {
            Form {
                Section("Allergies") {
                    TextField("Such as peanuts, bee stings or penicillin", text: binding(\.allergies), axis: .vertical)
                        .lineLimit(1...4)
                }
                Section("Medicines") {
                    TextField("What, how much, and where it's kept", text: binding(\.medications), axis: .vertical)
                        .lineLimit(1...4)
                }
                Section {
                    TextField("Conditions such as asthma, and what to do", text: binding(\.notes), axis: .vertical)
                        .lineLimit(2...6)
                } header: {
                    Text("Good to know")
                } footer: {
                    Text("Allergies show first, in red, on the emergency page.")
                }
            }
            .navigationTitle(name.isEmpty ? "Health" : name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var name: String {
        hub.settings.family.first { $0.id == memberID }?.name ?? ""
    }

    /// A binding to one part of this person's note, saved through the hub.
    private func binding(_ keyPath: WritableKeyPath<HealthNote, String>) -> Binding<String> {
        Binding(
            get: { hub.settings.emergency.healthNotes.first(where: { $0.memberID == memberID })?[keyPath: keyPath] ?? "" },
            set: { newValue in
                hub.update { settings in
                    var note = settings.emergency.healthNotes.first(where: { $0.memberID == memberID }) ?? HealthNote(memberID: memberID)
                    note[keyPath: keyPath] = newValue
                    settings.emergency.setHealthNote(note)
                }
            }
        )
    }
}
