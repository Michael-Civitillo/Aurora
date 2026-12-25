import Foundation

/// Someone a babysitter might need to call: a parent, a grandparent, a neighbor, a doctor.
public struct EmergencyContact: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    /// Who they are to the family, such as "Mom", "Neighbor" or "Pediatrician".
    public var role: String
    public var phone: String

    public init(id: UUID = UUID(), name: String, role: String = "", phone: String) {
        self.id = id
        self.name = name
        self.role = role
        self.phone = phone
    }

    enum CodingKeys: String, CodingKey {
        case id, name, role, phone
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.value(.id, default: UUID())
        name = container.value(.name, default: "")
        role = container.value(.role, default: "")
        phone = container.value(.phone, default: "")
    }

    /// True for someone added and then left empty.
    public var isBlank: Bool {
        [name, role, phone].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The emergency contact before the family adds one. Its identifier never changes,
    /// so a page read from an older settings file equals a new page.
    public static let noEmergencyContact = EmergencyContact(
        id: UUID(uuidString: "00000000-0000-4000-8000-0000000000EC")!,
        name: "",
        phone: ""
    )

    /// The US Poison Help line, answered day and night.
    public static let poisonControl = EmergencyContact(
        id: UUID(uuidString: "00000000-0000-4000-8000-00000000911C")!,
        name: "Poison Control",
        role: "Poison help, any time",
        phone: "1-800-222-1222"
    )
}

/// What a sitter must know about one person's health.
public struct HealthNote: Identifiable, Hashable, Codable, Sendable {
    /// The family member this is about.
    public var memberID: UUID
    public var allergies: String
    public var medications: String
    /// Conditions and anything else, such as "EpiPen in the kitchen drawer".
    public var notes: String

    public init(memberID: UUID, allergies: String = "", medications: String = "", notes: String = "") {
        self.memberID = memberID
        self.allergies = allergies
        self.medications = medications
        self.notes = notes
    }

    public var id: UUID {
        memberID
    }

    public var isEmpty: Bool {
        lines.isEmpty
    }

    /// The parts of the note that say something, in the order a sitter should read them.
    public var lines: [HealthLine] {
        [(HealthTopic.allergies, allergies), (.medications, medications), (.notes, notes)].compactMap { topic, text in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : HealthLine(topic: topic, text: trimmed)
        }
    }

    /// This note along with another about the same person, as when two entries for someone
    /// turn out to be one. Nothing that either says is left out.
    public func joined(with other: HealthNote) -> HealthNote {
        func both(_ first: String, _ second: String) -> String {
            let parts = [first, second]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard parts.count == 2 else { return parts.first ?? "" }
            // The same thing noted twice is said once.
            return parts[0].lowercased() == parts[1].lowercased() ? parts[0] : parts.joined(separator: "\n")
        }
        return HealthNote(
            memberID: memberID,
            allergies: both(allergies, other.allergies),
            medications: both(medications, other.medications),
            notes: both(notes, other.notes)
        )
    }

    enum CodingKeys: String, CodingKey {
        case memberID, allergies, medications, notes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        memberID = try container.decode(UUID.self, forKey: .memberID)
        allergies = container.value(.allergies, default: "")
        medications = container.value(.medications, default: "")
        notes = container.value(.notes, default: "")
    }
}

public enum HealthTopic: String, Hashable, Sendable {
    case allergies, medications, notes
}

/// One part of a health note, such as someone's allergies.
public struct HealthLine: Hashable, Sendable {
    public let topic: HealthTopic
    public let text: String

    public init(topic: HealthTopic, text: String) {
        self.topic = topic
        self.text = text
    }
}

/// The health part of the page: the people with something to know, in family order,
/// and the people with nothing listed.
public struct HealthSummary: Sendable {
    public struct Entry: Identifiable, Sendable {
        public let member: FamilyMember
        public let note: HealthNote

        public var id: UUID {
            member.id
        }
    }

    public let entries: [Entry]
    public let unlisted: [FamilyMember]
}

/// The page a babysitter opens in an emergency. Kept in the settings on this device, and in
/// the family's own iCloud when they back their settings up there.
public struct EmergencyInfo: Hashable, Codable, Sendable {
    /// The number for police, fire and ambulance.
    public var emergencyNumber: String
    /// Home's address, which the emergency services will ask for first.
    public var address: String
    /// Who to call if the sitter can't reach the parents, such as a grandparent or a
    /// neighbor. The page shows them at the top, with the address. Blank until added.
    public var emergencyContact: EmergencyContact
    /// Parents and other family to call, in order.
    public var contacts: [EmergencyContact]
    public var healthNotes: [HealthNote]
    /// Doctors and help lines.
    public var doctors: [EmergencyContact]
    /// Anything else for the sitter: bedtimes, where the first-aid kit is.
    public var notes: String

    public init(
        emergencyNumber: String = "911",
        address: String = "",
        emergencyContact: EmergencyContact = .noEmergencyContact,
        contacts: [EmergencyContact] = [],
        healthNotes: [HealthNote] = [],
        doctors: [EmergencyContact] = [.poisonControl],
        notes: String = ""
    ) {
        self.emergencyNumber = emergencyNumber
        self.address = address
        self.emergencyContact = emergencyContact
        self.contacts = contacts
        self.healthNotes = healthNotes
        self.doctors = doctors
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case emergencyNumber, address, emergencyContact, contacts, healthNotes, doctors, notes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        emergencyNumber = container.value(.emergencyNumber, default: "911")
        address = container.value(.address, default: "")
        emergencyContact = container.value(.emergencyContact, default: .noEmergencyContact)
        // One damaged entry is skipped rather than losing everyone's numbers or allergies.
        let contacts: [Lossy<EmergencyContact>] = container.value(.contacts, default: [])
        self.contacts = contacts.compactMap(\.value)
        let healthNotes: [Lossy<HealthNote>] = container.value(.healthNotes, default: [])
        self.healthNotes = healthNotes.compactMap(\.value)
        let doctors: [Lossy<EmergencyContact>]? = container.value(.doctors, default: nil)
        self.doctors = doctors.map { $0.compactMap(\.value) } ?? [.poisonControl]
        notes = container.value(.notes, default: "")
    }

    /// The number to call, as shown on the page. Clearing it brings back 911.
    public var numberToCall: String {
        let trimmed = emergencyNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "911" : trimmed
    }

    /// Who has allergies, medicines or notes, and who has nothing listed.
    public func healthSummary(for family: [FamilyMember]) -> HealthSummary {
        var entries: [HealthSummary.Entry] = []
        var unlisted: [FamilyMember] = []
        for member in family {
            if let note = healthNote(for: member.id) {
                entries.append(HealthSummary.Entry(member: member, note: note))
            } else {
                unlisted.append(member)
            }
        }
        return HealthSummary(entries: entries, unlisted: unlisted)
    }

    /// The health note for a family member, if it says anything.
    public func healthNote(for memberID: UUID) -> HealthNote? {
        healthNotes.first { $0.memberID == memberID && !$0.isEmpty }
    }

    /// Changes a member's health note, adding it if there was none.
    public mutating func setHealthNote(_ note: HealthNote) {
        if let index = healthNotes.firstIndex(where: { $0.memberID == note.memberID }) {
            healthNotes[index] = note
        } else {
            healthNotes.append(note)
        }
    }

    /// Removes the notes of people no longer in the family, such as someone just deleted.
    public mutating func removeHealthNotes(notIn family: [FamilyMember]) {
        let memberIDs = Set(family.map(\.id))
        healthNotes.removeAll { !memberIDs.contains($0.memberID) }
    }

    /// Whether the family has filled in anything beyond the built-in help line. Notes
    /// about people no longer in the family do not count.
    public func isFilledIn(for family: [FamilyMember]) -> Bool {
        !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !emergencyContact.isBlank
            || contacts.contains { !$0.isBlank }
            || !healthSummary(for: family).entries.isEmpty
            || doctors.contains { $0.id != EmergencyContact.poisonControl.id && !$0.isBlank }
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum PhoneNumber {
    /// The number as it is dialed: "+1 (407) 555-0142" becomes "+14075550142". An
    /// extension or pause, such as "ext. 12", "x12" or ",12", is left for the sitter to
    /// dial. Nil unless the text is one number in digits: letters, a star code or two
    /// numbers are not guessed at.
    public static func dialable(_ text: String) -> String? {
        // Numbers copied from Contacts can carry invisible direction marks.
        let visible = String(text.unicodeScalars.filter { $0.properties.generalCategory != .format })
        let trimmed = visible.trimmingCharacters(in: .whitespacesAndNewlines)
        // A line each is how two numbers are written, not one.
        guard !trimmed.contains(where: \.isNewline) else { return nil }
        let international = trimmed.hasPrefix("+")
        var number = String(beforeExtension(international ? trimmed.dropFirst() : Substring(trimmed)))
        // The 0 in "+44 (0)20" or "0044 (0)20" is only dialed from inside the country,
        // so it is left out after a country code. A number that starts "(0)20" keeps it.
        if let trunk = number.range(of: "(0)"),
           number[..<trunk.lowerBound].contains(where: { $0.isASCII && $0.isNumber }) {
            number.removeSubrange(trunk)
        }
        var digits = ""
        for character in number {
            if character.isASCII, character.isNumber {
                digits.append(character)
            } else if !isSeparator(character) {
                return nil
            }
        }
        guard !digits.isEmpty, digits.count <= mostDigits(in: digits, international: international) else { return nil }
        return (international ? "+" : "") + digits
    }

    /// The most digits one number can have. More are two numbers with only a space between
    /// them. With its country code no number is longer than 15, after the 00 or 011 that
    /// some countries dial first. Without one, none comes near 14, which is two short US ones.
    private static func mostDigits(in digits: String, international: Bool) -> Int {
        if international { return 15 }
        guard let prefix = ["011", "00"].first(where: { digits.hasPrefix($0) }) else { return 13 }
        return prefix.count + 15
    }

    /// Whether calling dials every digit typed, with nothing such as an extension left out.
    public static func dialsEveryDigit(_ text: String) -> Bool {
        guard let number = dialable(text) else { return false }
        return number.filter(\.isNumber) == text.filter { $0.isASCII && $0.isNumber }
    }

    /// The text before an extension or pause: a comma, a semicolon, "#", "x" or "ext".
    private static func beforeExtension(_ text: Substring) -> Substring {
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if ",;#".contains(character) { return text[..<index] }
            if character.isLetter {
                let word = text[index...].prefix(while: \.isLetter)
                if ["x", "ext", "extn", "extension"].contains(word.lowercased()) { return text[..<index] }
                index = word.endIndex
            } else {
                index = text.index(after: index)
            }
        }
        return text
    }

    /// Spaces, dashes, dots and brackets, which only make a number easier to read.
    private static func isSeparator(_ character: Character) -> Bool {
        character.isWhitespace || ".()".contains(character)
            || character.unicodeScalars.allSatisfy { $0.properties.generalCategory == .dashPunctuation }
    }

    /// A tel: link, for calling through a paired iPhone.
    public static func callURL(_ text: String) -> URL? {
        dialable(text).flatMap { URL(string: "tel:\($0)") }
    }
}
