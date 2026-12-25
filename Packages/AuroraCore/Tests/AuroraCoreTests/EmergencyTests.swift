import Foundation
import Testing
@testable import AuroraCore

private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(T.self, from: Data(json.utf8))
}

@Suite struct EmergencyTests {
    @Test func phoneNumbersAreDialedAsDigits() {
        #expect(PhoneNumber.dialable("+1 (407) 555-0142") == "+14075550142")
        #expect(PhoneNumber.dialable("(407) 555-0142") == "4075550142")
        #expect(PhoneNumber.dialable("1-800-222-1222") == "18002221222")
        #expect(PhoneNumber.dialable(" 911 ") == "911")
        #expect(PhoneNumber.dialable("407.555.0142") == "4075550142")
        #expect(PhoneNumber.dialable("") == nil)
        #expect(PhoneNumber.dialable("Ask next door") == nil)
        #expect(PhoneNumber.callURL("1-800-222-1222")?.absoluteString == "tel:18002221222")
        #expect(PhoneNumber.callURL("+44 20 7946 0958")?.absoluteString == "tel:+442079460958")
        #expect(PhoneNumber.callURL("none") == nil)
    }

    @Test func extensionsAndPausesAreLeftForTheSitter() {
        #expect(PhoneNumber.dialable("(407) 555-0142 ext. 12") == "4075550142")
        #expect(PhoneNumber.dialable("407-555-0142 x12") == "4075550142")
        #expect(PhoneNumber.dialable("407-555-0142X12") == "4075550142")
        #expect(PhoneNumber.dialable("+1 407 555 0142 extension 12") == "+14075550142")
        #expect(PhoneNumber.dialable("4075550142;12") == "4075550142")
        #expect(PhoneNumber.dialable("407-555-0142, 3") == "4075550142")
        #expect(PhoneNumber.callURL("(407) 555-0142 ext. 12")?.absoluteString == "tel:4075550142")
        #expect(!PhoneNumber.dialsEveryDigit("(407) 555-0142 ext. 12"))
        #expect(PhoneNumber.dialsEveryDigit("+1 (407) 555-0142"))
        #expect(!PhoneNumber.dialsEveryDigit("Ask next door"))
    }

    @Test func textThatIsNotOneNumberIsNotDialed() {
        #expect(PhoneNumber.dialable("1-800-FLOWERS") == nil)
        #expect(PhoneNumber.dialable("*67 407 555 0142") == nil)
        #expect(PhoneNumber.dialable("#31#") == nil)
        #expect(PhoneNumber.dialable("911 or 112") == nil)
        #expect(PhoneNumber.dialable("407-555-0142 / 407-555-0199") == nil)
        #expect(PhoneNumber.dialable("407 555+0142") == nil)
        // With only a space or a new line between them, two numbers would run together.
        #expect(PhoneNumber.dialable("(407) 555-0142 (407) 555-0177") == nil)
        #expect(PhoneNumber.dialable("+1 407 555 0142 +1 407 555 0177") == nil)
        #expect(PhoneNumber.dialable("+1 407 555 0142 407 555 0177") == nil)
        #expect(PhoneNumber.dialable("555-0142 555-0177") == nil)
        #expect(PhoneNumber.dialable("911\n112") == nil)
        #expect(!PhoneNumber.dialsEveryDigit("(407) 555-0142 (407) 555-0177"))
        // One number with everything dialed first is long, but still one.
        #expect(PhoneNumber.dialable("011 44 20 7946 0958") == "011442079460958")
        #expect(PhoneNumber.dialable("1 (407) 555-0142\n") == "14075550142")
        #expect(PhoneNumber.dialable("help") == nil)
        #expect(PhoneNumber.callURL("911 or 112") == nil)
    }

    @Test func aCountryCodeDropsTheTrunkZero() {
        #expect(PhoneNumber.dialable("+44 (0)20 7946 0958") == "+442079460958")
        #expect(!PhoneNumber.dialsEveryDigit("+44 (0)20 7946 0958"))
        // The country code can follow an international prefix typed as digits.
        #expect(PhoneNumber.dialable("0044 (0)20 7946 0958") == "00442079460958")
        #expect(PhoneNumber.dialable("011 44 (0)20 7946 0958") == "011442079460958")
        #expect(!PhoneNumber.dialsEveryDigit("0044 (0)20 7946 0958"))
        // Without a country code the 0 is part of the number.
        #expect(PhoneNumber.dialable("(0)20 7946 0958") == "02079460958")
    }

    @Test func aNumberCopiedFromContactsStillDials() {
        #expect(PhoneNumber.dialable("\u{202A}+1 (407) 555\u{2011}0142\u{202C}") == "+14075550142")
        #expect(PhoneNumber.dialable("407\u{00A0}555\u{2013}0142") == "4075550142")
    }

    @Test func aNewPageHasTheHelpLinesAndNothingElse() {
        let info = EmergencyInfo()
        #expect(info.emergencyNumber == "911")
        #expect(info.doctors == [.poisonControl])
        #expect(info.contacts.isEmpty)
        #expect(info.emergencyContact.isBlank)
        #expect(!info.isFilledIn(for: []))
        #expect(EmergencyContact.poisonControl.phone == "1-800-222-1222")
        #expect(HubSettings().emergency == EmergencyInfo())
    }

    @Test func olderSettingsFilesGetTheDefaults() throws {
        let settings = try decode(HubSettings.self, #"{"themeID": "sunset"}"#)
        #expect(settings.themeID == "sunset")
        #expect(settings.emergency == EmergencyInfo())
        let empty = try decode(EmergencyInfo.self, "{}")
        #expect(empty == EmergencyInfo())
    }

    @Test func anOlderPageHasNoEmergencyContact() throws {
        let older = try decode(EmergencyInfo.self, #"{"address": "12 Lake Rd", "contacts": [{"name": "Alex", "phone": "407-555-0142"}]}"#)
        #expect(older.emergencyContact == .noEmergencyContact)
        #expect(older.contacts.map(\.name) == ["Alex"])
        // A damaged emergency contact is left blank, and the rest of the page is kept.
        let damaged = try decode(EmergencyInfo.self, #"{"address": "12 Lake Rd", "emergencyContact": "Aunt Jess"}"#)
        #expect(damaged.emergencyContact.isBlank)
        #expect(damaged.address == "12 Lake Rd")
        let saved = try decode(EmergencyInfo.self, #"{"emergencyContact": {"name": "Jess", "role": "Aunt", "phone": "407-555-0166"}}"#)
        #expect(saved.emergencyContact.name == "Jess")
        #expect(saved.emergencyContact.role == "Aunt")
        #expect(saved.emergencyContact.phone == "407-555-0166")
        #expect(saved.doctors == [.poisonControl])
    }

    @Test func aFamilyCanRemovePoisonControl() throws {
        let info = try decode(EmergencyInfo.self, #"{"doctors": []}"#)
        #expect(info.doctors.isEmpty)
        #expect(info.emergencyNumber == "911")
    }

    @Test func oneDamagedEntryDoesNotLoseTheRest() throws {
        let sam = UUID()
        let json = """
        {
          "emergencyNumber": "112",
          "address": "12 Lake Rd",
          "contacts": [
            {"name": "Alex", "role": "Mom", "phone": "407-555-0142"},
            "not a contact",
            {"name": "Jordan", "phone": 4075550199}
          ],
          "healthNotes": [
            {"allergies": "No member"},
            {"memberID": "\(sam.uuidString)", "allergies": "Peanuts", "medications": 5}
          ],
          "doctors": [{"name": "Dr. Lee", "role": "Pediatrician", "phone": "407-555-0110"}, 7]
        }
        """
        let info = try decode(EmergencyInfo.self, json)
        #expect(info.emergencyNumber == "112")
        #expect(info.contacts.map(\.name) == ["Alex", "Jordan"])
        #expect(info.contacts.first?.role == "Mom")
        // A number saved as a number rather than text is dropped, but the person stays.
        #expect(info.contacts.last?.phone == "")
        #expect(info.healthNotes.count == 1)
        #expect(info.healthNote(for: sam)?.allergies == "Peanuts")
        #expect(info.healthNote(for: sam)?.medications == "")
        #expect(info.doctors.map(\.name) == ["Dr. Lee"])
    }

    @Test func theWholePageSurvivesASave() throws {
        let sam = UUID()
        let info = EmergencyInfo(
            address: "12 Lake Rd, Winter Park",
            emergencyContact: EmergencyContact(name: "Jess", role: "Aunt, lives nearby", phone: "407-555-0166"),
            contacts: [EmergencyContact(name: "Alex", role: "Mom", phone: "407-555-0142")],
            healthNotes: [HealthNote(memberID: sam, allergies: "Peanuts", medications: "EpiPen", notes: "In the kitchen drawer")],
            doctors: [.poisonControl, EmergencyContact(name: "Dr. Lee", role: "Pediatrician", phone: "407-555-0110")],
            notes: "Bedtime is 8."
        )
        let data = try JSONEncoder().encode(HubSettings(emergency: info))
        #expect(try JSONDecoder().decode(HubSettings.self, from: data).emergency == info)
    }

    @Test func healthNotesBelongToOnePerson() {
        let sam = UUID()
        let riley = UUID()
        var info = EmergencyInfo()
        #expect(info.healthNote(for: sam) == nil)

        info.setHealthNote(HealthNote(memberID: sam, allergies: "Peanuts"))
        info.setHealthNote(HealthNote(memberID: riley, notes: "  "))
        #expect(info.healthNotes.count == 2)
        #expect(info.healthNote(for: sam)?.allergies == "Peanuts")
        // A note with nothing in it is not shown.
        #expect(info.healthNote(for: riley) == nil)

        info.setHealthNote(HealthNote(memberID: sam, allergies: "Peanuts, bees", medications: "EpiPen"))
        #expect(info.healthNotes.count == 2)
        #expect(info.healthNote(for: sam)?.allergies == "Peanuts, bees")
        #expect(info.healthNote(for: sam)?.medications == "EpiPen")
    }

    @Test func thePageCountsAsFilledInOnceTheFamilyAddsSomething() {
        let sam = FamilyMember(name: "Sam", emoji: "🚀", color: .ocean)
        let family = [sam]
        var info = EmergencyInfo()
        info.notes = "   \n"
        info.address = " "
        info.setHealthNote(HealthNote(memberID: sam.id))
        #expect(!info.isFilledIn(for: family))

        var withAddress = info
        withAddress.address = "12 Lake Rd"
        #expect(withAddress.isFilledIn(for: family))

        var withContact = info
        withContact.contacts = [EmergencyContact(name: "Alex", phone: "407-555-0142")]
        #expect(withContact.isFilledIn(for: family))

        var withEmergencyContact = info
        withEmergencyContact.emergencyContact.phone = "407-555-0166"
        #expect(withEmergencyContact.isFilledIn(for: family))

        var withDoctor = info
        withDoctor.doctors.append(EmergencyContact(name: "Dr. Lee", phone: "407-555-0110"))
        #expect(withDoctor.isFilledIn(for: family))

        var withAllergy = info
        withAllergy.setHealthNote(HealthNote(memberID: sam.id, allergies: "Peanuts"))
        #expect(withAllergy.isFilledIn(for: family))
        // A note about someone no longer in the family does not count.
        #expect(!withAllergy.isFilledIn(for: []))

        var withoutHelpLine = info
        withoutHelpLine.doctors = []
        #expect(!withoutHelpLine.isFilledIn(for: family))

        // Someone added and left empty does not count.
        var withBlanks = info
        withBlanks.contacts = [EmergencyContact(name: " ", phone: "")]
        withBlanks.doctors.append(EmergencyContact(name: "", role: "\n", phone: " "))
        withBlanks.emergencyContact.name = "  "
        let allBlank = withBlanks.contacts.allSatisfy(\.isBlank)
        #expect(allBlank)
        #expect(!withBlanks.isFilledIn(for: family))
        #expect(!EmergencyContact(name: "", phone: "911").isBlank)
    }

    @Test func aDeletedPersonsHealthNoteGoesWithThem() {
        let mia = FamilyMember(name: "Mia", emoji: "🦄", color: .orchid)
        let sam = FamilyMember(name: "Sam", emoji: "🚀", color: .ocean)
        var info = EmergencyInfo()
        info.setHealthNote(HealthNote(memberID: mia.id, medications: "Inhaler"))
        info.setHealthNote(HealthNote(memberID: sam.id, allergies: "Peanuts"))
        // Left behind by someone deleted earlier.
        info.setHealthNote(HealthNote(memberID: UUID(), allergies: "Cats"))

        info.removeHealthNotes(notIn: [mia])
        #expect(info.healthNotes.map(\.memberID) == [mia.id])
        #expect(info.healthNote(for: mia.id)?.medications == "Inhaler")
        #expect(info.isFilledIn(for: [mia]))

        info.removeHealthNotes(notIn: [])
        #expect(info.healthNotes.isEmpty)
    }

    @Test func clearingTheEmergencyNumberBringsBack911() {
        var info = EmergencyInfo(emergencyNumber: " 112 ")
        #expect(info.numberToCall == "112")
        info.emergencyNumber = "  "
        #expect(info.numberToCall == "911")
    }

    @Test func aNoteReadsAllergiesFirst() {
        let note = HealthNote(memberID: UUID(), allergies: " Peanuts ", medications: "", notes: "Inhaler in her backpack\n")
        #expect(note.lines == [
            HealthLine(topic: .allergies, text: "Peanuts"),
            HealthLine(topic: .notes, text: "Inhaler in her backpack"),
        ])
        #expect(HealthNote(memberID: UUID(), medications: "EpiPen").lines.map(\.topic) == [.medications])
    }

    @Test func twoNotesAboutOnePersonLoseNothing() {
        let first = HealthNote(memberID: UUID(), allergies: "Peanuts", medications: " EpiPen\n", notes: "Asthma")
        let second = HealthNote(memberID: UUID(), medications: "Inhaler, in his backpack", notes: "asthma ")
        let joined = first.joined(with: second)
        #expect(joined.memberID == first.memberID)
        #expect(joined.allergies == "Peanuts")
        #expect(joined.medications == "EpiPen\nInhaler, in his backpack")
        // What both say is said once.
        #expect(joined.notes == "Asthma")
        #expect(second.joined(with: first).lines.map(\.topic) == [.allergies, .medications, .notes])
        #expect(HealthNote(memberID: UUID()).joined(with: HealthNote(memberID: UUID())).isEmpty)
    }

    @Test func theHealthSectionFollowsTheFamilyOrder() {
        let mia = FamilyMember(name: "Mia", emoji: "🦄", color: .orchid)
        let sam = FamilyMember(name: "Sam", emoji: "🚀", color: .ocean)
        let mom = FamilyMember(name: "Mom", emoji: "🌟", color: .coral)
        var info = EmergencyInfo()
        info.setHealthNote(HealthNote(memberID: sam.id, allergies: "Peanuts"))
        info.setHealthNote(HealthNote(memberID: mia.id, medications: "Inhaler"))
        info.setHealthNote(HealthNote(memberID: mom.id, notes: " "))
        // A note for someone no longer in the family is not shown.
        info.setHealthNote(HealthNote(memberID: UUID(), allergies: "Cats"))

        let summary = info.healthSummary(for: [mia, sam, mom])
        #expect(summary.entries.map(\.member.name) == ["Mia", "Sam"])
        #expect(summary.entries.last?.note.allergies == "Peanuts")
        #expect(summary.unlisted.map(\.name) == ["Mom"])
        #expect(info.healthSummary(for: []).entries.isEmpty)
    }
}
