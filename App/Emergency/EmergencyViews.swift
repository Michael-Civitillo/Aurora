import AuroraCore
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// The emergency page's colors: a strong red that reads on every theme.
enum EmergencyStyle {
    static let red = Color(red: 0.84, green: 0.12, blue: 0.17)
    static let brightRed = Color(red: 0.95, green: 0.3, blue: 0.32)
    static let deepRed = Color(red: 0.6, green: 0.05, blue: 0.12)
}

// MARK: Home board button

/// The red button beside Settings that opens the emergency page.
struct EmergencyButton: View {
    @Environment(HubModel.self) private var hub
    var size: CGFloat = 52

    var body: some View {
        Button {
            hub.showEmergency()
        } label: {
            Image(systemName: "staroflife.fill")
                .font((size < 52 ? Font.title3 : Font.title2).weight(.bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(
                    LinearGradient(colors: [EmergencyStyle.brightRed, EmergencyStyle.red], startPoint: .top, endPoint: .bottom),
                    in: Circle()
                )
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1)
                }
                .shadow(color: EmergencyStyle.red.opacity(0.45), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Emergency page")
        .accessibilityHint("Numbers to call, allergies and doctors, for a babysitter.")
    }
}

// MARK: The page

/// What a babysitter needs in an emergency: the number for help and the address to
/// give, the family's numbers, each person's allergies and medicines, and the doctors.
/// The page never dims and stays open until someone closes it.
struct EmergencyView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var calling: EmergencyContact?
    @State private var isEditing = false

    private var info: EmergencyInfo {
        hub.settings.emergency
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    EmergencyBanner(
                        number: info.numberToCall,
                        address: info.address,
                        contact: info.emergencyContact.isBlank ? nil : info.emergencyContact,
                        canCall: hub.isPhone,
                        onTapContact: { calling = $0 }
                    )
                    people
                    health
                    if !info.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        notesCard
                    }
                    footer
                }
                .adaptivePadding(24)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .background(AuroraBackground(theme: hub.theme))
            .navigationTitle("Emergency info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        hub.closeEmergency()
                    } label: {
                        Label("Home", systemImage: "house.fill")
                            .labelStyle(.titleAndIcon)
                    }
                    .skyBarButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { isEditing = true }
                        .skyBarButton()
                }
            }
            .sheet(item: $calling) { contact in
                CallCard(contact: contact, canCall: hub.isPhone)
                    .hubAppearance(hub.theme)
            }
            .sheet(isPresented: $isEditing) {
                NavigationStack {
                    EmergencySettingsView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { isEditing = false }
                            }
                        }
                }
                .environment(hub)
                .hubAppearance(hub.theme)
            }
        }
    }

    // MARK: People to call

    /// The family's numbers beside the doctors', or one above the other when narrow.
    private var people: some View {
        // Side by side only where each has room for a name with its number beside it, which at
        // the accessibility text sizes is nowhere.
        let narrowest: CGFloat = typeSize.isAccessibilitySize ? 800 : 400
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) {
                contactsCard
                    .frame(minWidth: narrowest, idealWidth: narrowest, maxWidth: .infinity, alignment: .top)
                doctorsCard
                    .frame(minWidth: narrowest, idealWidth: narrowest, maxWidth: .infinity, alignment: .top)
            }
            VStack(spacing: 20) {
                contactsCard
                doctorsCard
            }
        }
    }

    private var contactsCard: some View {
        ContactsCard(
            title: "Parents and family",
            symbol: "person.2.fill",
            tint: .coral,
            contacts: info.contacts.filter { !$0.isBlank },
            emptyText: "No numbers added yet.",
            onTap: { calling = $0 }
        )
    }

    private var doctorsCard: some View {
        ContactsCard(
            title: "Doctors and help lines",
            symbol: "stethoscope",
            tint: .ocean,
            contacts: info.doctors.filter { !$0.isBlank },
            emptyText: "No doctors added yet.",
            onTap: { calling = $0 }
        )
    }

    // MARK: Health

    private var health: some View {
        let family = hub.settings.family
        let summary = info.healthSummary(for: family)
        let unlisted = summary.unlisted.map(\.name).filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 14) {
            EmergencyCardTitle(title: "Allergies, medicines and health", symbol: "cross.case.fill", color: EmergencyStyle.red)
            if family.isEmpty {
                Text("Add the family in Settings to list each person's allergies and medicines.")
                    .foregroundStyle(.subdued)
            } else if summary.entries.isEmpty {
                Text("No allergies, medicines or health notes are listed.")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.subdued)
            }
            ForEach(summary.entries) { entry in
                HealthCard(member: entry.member, note: entry.note)
            }
            if !summary.entries.isEmpty, !unlisted.isEmpty {
                Text("Nothing listed for \(ListFormatter.localizedString(byJoining: unlisted)).")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.subdued)
            }
        }
        .adaptivePadding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard()
    }

    // MARK: Notes

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            EmergencyCardTitle(title: "Notes for the sitter", symbol: "note.text", color: PaletteColor.tangerine.ink)
            Text(info.notes.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.title3.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .adaptivePadding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard(tint: .tangerine, strength: 0.6)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if !info.isFilledIn(for: hub.settings.family) {
                Text("Parents: tap Edit to add your numbers, an emergency contact, each person's allergies and medicines, and your doctors.")
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
            Label(privacy, systemImage: "lock.fill")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.subdued)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private var privacy: String {
        hub.cloudBackup.hasCopyInICloud
            ? "Kept on this \(ThisDevice.name) and in your own iCloud backup. Aurora never sends it anywhere else."
            : "Kept on this \(ThisDevice.name) only. Aurora never sends it anywhere."
    }
}

// MARK: Pieces

/// The red banner at the top: the number to call, the address to give, and the
/// emergency contact, for when the sitter can't reach the parents.
private struct EmergencyBanner: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let number: String
    let address: String
    /// Nil until the family adds one.
    var contact: EmergencyContact?
    /// True on an iPhone, which can call the number itself.
    var canCall = false
    /// Shows the contact's number large, as tapping any number on the page does.
    var onTapContact: (EmergencyContact) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Image(systemName: "phone.fill")
                    .font(.system(size: 34, weight: .bold))
                Text("In an emergency, call \(number)")
                    .font(.system(size: 40, weight: .heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("emergency-banner")
            if sizeClass == .compact || canCall {
                addressText
                // A phone can make the call itself; iOS asks before it dials.
                if canCall, let url = PhoneNumber.callURL(number) {
                    Link(destination: url) {
                        Label("Call \(number)", systemImage: "phone.fill")
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(EmergencyStyle.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(.white, in: Capsule())
                    }
                    .accessibilityHint("Asks before calling.")
                }
                if let contact {
                    contactButton(contact)
                }
            } else if let contact {
                // The contact sits beside the address where there is room for both.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        addressText
                            .frame(maxWidth: .infinity, alignment: .leading)
                        contactButton(contact)
                            .frame(maxWidth: 440)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        addressText
                        contactButton(contact)
                    }
                }
            } else {
                addressText
            }
        }
        .foregroundStyle(.white)
        .adaptivePadding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [EmergencyStyle.red, EmergencyStyle.deepRed], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .shadow(color: EmergencyStyle.red.opacity(0.35), radius: 16, y: 8)
    }

    private var addressText: some View {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Our address")
                .font(.headline)
                .opacity(0.85)
            Text(trimmedAddress.isEmpty ? "Not added yet. Tap Edit to add it." : trimmedAddress)
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func contactButton(_ contact: EmergencyContact) -> some View {
        BannerContact(contact: contact, canCall: canCall) { onTapContact(contact) }
    }
}

/// The emergency contact in the banner: who they are and their number, large enough to
/// read across the room. Tapping shows the number as the other numbers on the page do.
private struct BannerContact: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let contact: EmergencyContact
    /// True on an iPhone, which calls the number; an iPad shows a code to scan instead.
    let canCall: Bool
    let onTap: () -> Void

    var body: some View {
        let phone = contact.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDialable = PhoneNumber.dialable(phone) != nil
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: onTap) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Group {
                        if typeSize.isAccessibilitySize {
                            // The words need the room that the symbol would take.
                            Text("Emergency contact")
                        } else {
                            Label("Emergency contact", systemImage: "person.fill")
                        }
                    }
                    .font(.headline)
                    .opacity(0.85)
                    Text(contact.displayName)
                        .font(.title3.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let role = contact.displayRole {
                        Text(role)
                            .font(.subheadline.weight(.medium))
                            .opacity(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // Text that can't be dialed, such as two numbers, is still shown for the sitter.
                    // It takes the lines it needs, as a number cut short is no use to anyone.
                    Text(phone.isEmpty ? "No number" : phone)
                        .font(.title2.weight(.heavy))
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                Spacer(minLength: 8)
                if isDialable {
                    Image(systemName: canCall ? "phone.fill" : "qrcode")
                        .font(.title2.weight(.semibold))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A darker well with a light rim reads as something to tap, and keeps the white
            // text clear of the red.
            .background(Color.black.opacity(0.16), in: shape)
            .overlay {
                shape.strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!isDialable)
        .accessibilityLabel(accessibilityText(phone: phone))
        .accessibilityHint(hint(isDialable: isDialable))
    }

    private func hint(isDialable: Bool) -> String {
        guard isDialable else { return "" }
        return canCall ? "Shows the number, with a button to call it." : "Shows the number large, with a code a phone can scan to call it."
    }

    private func accessibilityText(phone: String) -> String {
        let who = [contact.displayName, contact.displayRole].compactMap { $0 }.joined(separator: ", ")
        return "Emergency contact: \(who), \(phone.isEmpty ? "no number" : phone)"
    }
}

private struct EmergencyCardTitle: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
        .font(.title3.weight(.bold))
    }
}

/// A card of people to call. Tapping one shows their number large, with a code to scan.
private struct ContactsCard: View {
    let title: String
    let symbol: String
    let tint: PaletteColor
    let contacts: [EmergencyContact]
    let emptyText: String
    let onTap: (EmergencyContact) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EmergencyCardTitle(title: title, symbol: symbol, color: tint.ink)
            if contacts.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.subdued)
            }
            ForEach(Array(contacts.enumerated()), id: \.element.id) { index, contact in
                if index > 0 {
                    Divider()
                }
                ContactRow(contact: contact) { onTap(contact) }
            }
        }
        .adaptivePadding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hubCard(tint: tint, strength: 0.6)
    }
}

private struct ContactRow: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let contact: EmergencyContact
    let onTap: () -> Void

    var body: some View {
        let phone = contact.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        let canCall = PhoneNumber.dialable(phone) != nil
        // On a phone the number goes under the name, where it has room. So does text longer
        // than any one number.
        let isStacked = sizeClass == .compact || phone.count > 20
        // Text that can't be dialed, such as two numbers, is still shown for the sitter.
        let number = Text(phone.isEmpty ? "No number" : phone)
            .font(.title2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(canCall ? AnyShapeStyle(.primary) : AnyShapeStyle(.subdued))
        Button(action: onTap) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(contact.displayName)
                        .font(.title3.weight(.bold))
                    if let role = contact.displayRole {
                        Text(role)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.subdued)
                    }
                    if isStacked {
                        // As many lines as it needs: a number cut short is no use to anyone.
                        number
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }
                Spacer(minLength: 12)
                if !isStacked {
                    // The number has its room first, and the name wraps in what is left.
                    number
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .layoutPriority(1)
                }
                if canCall {
                    // A phone calls the number; an iPad shows a code for a phone to scan.
                    Image(systemName: hub.isPhone ? "phone.fill" : "qrcode")
                        .font(.title3)
                        .foregroundStyle(.subdued)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canCall)
        .accessibilityHint(hint(canCall: canCall))
    }

    private func hint(canCall: Bool) -> String {
        guard canCall else { return "" }
        return hub.isPhone ? "Shows the number, with a button to call it." : "Shows the number large, with a code a phone can scan to call it."
    }
}

/// One person's allergies, medicines and notes, on their color.
private struct HealthCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    let member: FamilyMember
    let note: HealthNote

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize, sizeClass == .compact {
                // The largest text needs all of a phone's width, so only the name goes beside
                // the picture.
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 16) {
                        picture
                        name
                    }
                    lines
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    picture
                    VStack(alignment: .leading, spacing: 10) {
                        name
                        lines
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(member.color).opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var picture: some View {
        MemberAvatar(member, size: 56, emojiFont: .system(size: 30))
            .accessibilityHidden(true)
    }

    private var name: some View {
        Text(member.name.isEmpty ? "Someone" : member.name)
            .font(.title3.weight(.bold))
    }

    private var lines: some View {
        ForEach(note.lines, id: \.topic) { line in
            HealthLineView(line: line)
        }
    }
}

private struct HealthLineView: View {
    /// As wide as the widest symbol, so the words line up under each other.
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 24
    let line: HealthLine

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.ink(color))
                .frame(width: symbolWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.ink(color))
                Text(line.text)
                    .font(line.topic == .allergies ? Font.title3.weight(.semibold) : Font.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch line.topic {
        case .allergies: "Allergies"
        case .medications: "Medicines"
        case .notes: "Good to know"
        }
    }

    private var symbol: String {
        switch line.topic {
        case .allergies: "exclamationmark.triangle.fill"
        case .medications: "pills.fill"
        case .notes: "heart.text.square.fill"
        }
    }

    private var color: Color {
        switch line.topic {
        case .allergies: EmergencyStyle.red
        case .medications: PaletteColor.ocean.ink
        case .notes: PaletteColor.grape.ink
        }
    }
}

// MARK: Calling

/// One number, large. On an iPhone, a button calls it. An iPad cannot make phone calls
/// itself, so there a code lets the sitter's phone camera call it instead.
private struct CallCard: View {
    @Environment(\.dismiss) private var dismiss
    let contact: EmergencyContact
    let canCall: Bool
    private let code: UIImage?

    init(contact: EmergencyContact, canCall: Bool) {
        self.contact = contact
        self.canCall = canCall
        code = canCall ? nil : PhoneNumber.callURL(contact.phone).flatMap { QRCode.image(for: $0.absoluteString) }
    }

    var body: some View {
        NavigationStack {
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var content: some View {
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text(contact.displayName)
                    .font(.largeTitle.weight(.heavy))
                    .multilineTextAlignment(.center)
                if let role = contact.displayRole {
                    Text(role)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.subdued)
                        .multilineTextAlignment(.center)
                }
            }
            Text(contact.phone)
                .font(.system(size: 48, weight: .heavy))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .textSelection(.enabled)
            if canCall, let url = PhoneNumber.callURL(contact.phone) {
                Link(destination: url) {
                    Label("Call", systemImage: "phone.fill")
                        .font(.title2.weight(.bold))
                        .frame(maxWidth: 320)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(PaletteColor.mint))
            }
            if let code {
                Image(uiImage: code)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 200, height: 200)
                    .padding(14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityLabel("A code to scan to call \(contact.displayName)")
                Label("Point your phone's camera at the code to call.", systemImage: "camera.fill")
                    .font(.headline)
                    .foregroundStyle(.subdued)
                    .multilineTextAlignment(.center)
            }
        }
        .adaptivePadding(32)
    }
}

private extension EmergencyContact {
    /// Their name, or who they are when no name was typed, such as "Nurse line".
    var displayName: String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { return trimmedName }
        let trimmedRole = role.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedRole.isEmpty ? "No name" : trimmedRole
    }

    /// Who they are, shown under their name. Nil when there is no role, or it stands in
    /// for a missing name.
    var displayRole: String? {
        let trimmedRole = role.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasName = !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasName && !trimmedRole.isEmpty ? trimmedRole : nil
    }
}

/// Draws QR codes, such as one a phone camera can scan to dial a number.
enum QRCode {
    static func image(for text: String, scale: CGFloat = 10) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let image = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
