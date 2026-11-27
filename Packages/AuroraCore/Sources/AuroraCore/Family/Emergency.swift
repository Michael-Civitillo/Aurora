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

/// The page a babysitter opens in an emergency. Kept in the settings on this iPad only.
public struct EmergencyInfo: Hashable, Codable, Sendable {
    /// The number for police, fire and ambulance.
    public var emergencyNumber: String
    /// Home's address, which the emergency services will ask for first.
    public var address: String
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
        contacts: [EmergencyContact] = [],
        healthNotes: [HealthNote] = [],
        doctors: [EmergencyContact] = [.poisonControl],
        notes: String = ""
    ) {
        self.emergencyNumber = emergencyNumber
        self.address = address
        self.contacts = contacts
        self.healthNotes = healthNotes
        self.doctors = doctors
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case emergencyNumber, address, contacts, healthNotes, doctors, notes
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        emergencyNumber = container.value(.emergencyNumber, default: "911")
        address = container.value(.address, default: "")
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

    /// Whether the family has filled in anything beyond the built-in help line.
    public var isFilledIn: Bool {
        !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || contacts.contains { !$0.isBlank }
            || healthNotes.contains { !$0.isEmpty }
            || doctors.contains { $0.id != EmergencyContact.poisonControl.id && !$0.isBlank }
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum PhoneNumber {
    /// The number as it is dialed: "+1 (407) 555-0142" becomes "+14075550142". Nil when
    /// there are no digits at all.
    public static func dialable(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter(\.isASCII).filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return (trimmed.hasPrefix("+") ? "+" : "") + digits
    }

    /// A tel: link, for calling through a paired iPhone.
    public static func callURL(_ text: String) -> URL? {
        dialable(text).flatMap { URL(string: "tel:\($0)") }
    }
}
