import Foundation

/// A color as red, green and blue fractions from 0 to 1.
public struct RGBColor: Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    /// Parses `#RRGGBB` or `RRGGBB`.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.utf8.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// `#RRGGBB`
    public var hex: String {
        func pair(_ component: Double) -> String {
            let text = String(Int((component * 255).rounded()), radix: 16, uppercase: true)
            return text.count == 1 ? "0" + text : text
        }
        return "#" + pair(red) + pair(green) + pair(blue)
    }

    /// Perceived brightness from 0 (black) to 1 (white).
    public var luminance: Double {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    /// True when dark text reads better than white text on this color.
    public var prefersDarkText: Bool {
        luminance > 0.6
    }
}

/// The colors family members and tiles choose from.
public enum PaletteColor: String, Codable, Sendable, CaseIterable {
    case coral
    case tangerine
    case sunshine
    case lime
    case mint
    case sky
    case ocean
    case grape
    case orchid
    case bubblegum

    public var rgb: RGBColor {
        switch self {
        case .coral: RGBColor(hex: "#FF6B6B")!
        case .tangerine: RGBColor(hex: "#FF9F43")!
        case .sunshine: RGBColor(hex: "#FECA57")!
        case .lime: RGBColor(hex: "#9BDB4D")!
        case .mint: RGBColor(hex: "#1DD1A1")!
        case .sky: RGBColor(hex: "#48DBFB")!
        case .ocean: RGBColor(hex: "#2E86DE")!
        case .grape: RGBColor(hex: "#7D5FFF")!
        case .orchid: RGBColor(hex: "#C56CF0")!
        case .bubblegum: RGBColor(hex: "#FF7EB6")!
        }
    }

    public var displayName: String {
        rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }
}

/// Someone in the household. Their color and their emoji or photo mark their events
/// across the hub.
public struct FamilyMember: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var emoji: String
    /// A photo picked on this device, shown in place of the emoji. The photo itself is a
    /// file beside the settings (see `FamilyPhotoStore`), not part of them, so the settings
    /// and their iCloud backup stay small. Where the file is missing, such as on another
    /// device that took up the backup, the emoji shows instead.
    public var photoID: UUID?
    public var color: PaletteColor
    /// Calendars whose events belong to this person.
    public var calendarIDs: Set<String>

    public init(id: UUID = UUID(), name: String, emoji: String, photoID: UUID? = nil, color: PaletteColor, calendarIDs: Set<String> = []) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.photoID = photoID
        self.color = color
        self.calendarIDs = calendarIDs
    }

    enum CodingKeys: String, CodingKey {
        case id, name, emoji, photoID, color, calendarIDs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.value(.id, default: UUID())
        name = container.value(.name, default: "")
        emoji = container.value(.emoji, default: "🙂")
        photoID = container.value(.photoID, default: nil)
        color = container.value(.color, default: .sky)
        calendarIDs = container.value(.calendarIDs, default: [])
    }

    /// The palette color no current member uses, or the least used one.
    public static func nextColor(for members: [FamilyMember]) -> PaletteColor {
        let used = Dictionary(grouping: members, by: \.color).mapValues(\.count)
        return PaletteColor.allCases.min { (used[$0] ?? 0) < (used[$1] ?? 0) } ?? .sky
    }
}

extension Array where Element == FamilyMember {
    /// The member who owns `calendarID`, if anyone claimed it.
    public func owner(ofCalendar calendarID: String) -> FamilyMember? {
        first { $0.calendarIDs.contains(calendarID) }
    }

    /// Links calendars to one person. A calendar belongs to one person, so each is
    /// unlinked from anyone else who had it. Does nothing when nobody has that identifier.
    public mutating func link(calendars ids: Set<String>, to memberID: UUID) {
        guard contains(where: { $0.id == memberID }) else { return }
        for index in indices {
            if self[index].id == memberID {
                self[index].calendarIDs.formUnion(ids)
            } else {
                self[index].calendarIDs.subtract(ids)
            }
        }
    }

    /// Unlinks calendars from whoever has them.
    public mutating func unlink(calendars ids: Set<String>) {
        for index in indices {
            self[index].calendarIDs.subtract(ids)
        }
    }
}

extension KeyedDecodingContainer {
    /// Reads a value, falling back to `defaultValue` when the key is missing or holds
    /// something unexpected. Saved settings stay readable as the app's fields change.
    func value<Value: Decodable>(_ key: Key, default defaultValue: @autoclosure () -> Value) -> Value {
        (try? decodeIfPresent(Value.self, forKey: key)) ?? defaultValue()
    }
}
