/// The pictures offered when making a countdown on the device. They come in groups, so a
/// long list stays quick to look through: the editor shows one group at a time.
public enum CountdownPictures {
    public struct Group: Identifiable, Hashable, Sendable {
        public let name: String
        public let pictures: [String]

        public var id: String { name }
    }

    public static let groups: [Group] = [
        Group(name: "Parties", pictures: [
            "🎉", "🎂", "🎁", "🎈", "🎊", "🥳", "🍰", "🧁", "🍕", "🪅", "🎀", "🕯️",
            "💍", "💒", "🍾", "🥂",
        ]),
        Group(name: "Holidays", pictures: [
            "🎄", "🎅", "⛄️", "🎃", "👻", "🦃", "🐣", "❤️", "💝", "🍀", "🎆", "🎇",
            "🇺🇸", "🕎", "🪔", "🧧", "🌙",
        ]),
        Group(name: "Trips", pictures: [
            "✈️", "🚗", "🚙", "🛳️", "🚆", "🧳", "🗺️", "🏖️", "🏝️", "🌴", "🏕️", "⛺️",
            "🏔️", "⛷️", "🏂", "🗽", "🏨",
        ]),
        Group(name: "Days out", pictures: [
            "🎢", "🎡", "🎠", "🏰", "🎪", "🎟️", "🍿", "🦄", "🧙", "🐉", "🦖", "🚀",
            "🌊", "🐬", "🦈", "🦁", "🐘", "🦒", "🐧",
        ]),
        Group(name: "School", pictures: [
            "🎓", "🏫", "🎒", "🚌", "✏️", "🖍️", "📚", "🍎", "🔬", "🧪", "🏆", "🥇",
            "🎖️", "📝",
        ]),
        Group(name: "Sports", pictures: [
            "⚽️", "🏀", "⚾️", "🥎", "🏈", "🎾", "🏐", "🏒", "⛳️", "🏊", "🤸", "🥋",
            "🛹", "🚴", "⛸️", "🎳", "🏓",
        ]),
        Group(name: "Hobbies", pictures: [
            "🎭", "🎶", "🎤", "🎸", "🎹", "🥁", "🎻", "🩰", "🎨", "🎬", "🎮", "🧩",
            "📸", "📖", "🧶",
        ]),
        Group(name: "Family", pictures: [
            "👶", "🍼", "🤰", "👪", "👵", "👴", "💕", "🏠", "🏡", "📦", "🦷", "🩺",
        ]),
        Group(name: "Pets", pictures: [
            "🐶", "🐱", "🐰", "🐹", "🐴", "🐠", "🐢", "🦜", "🐾",
        ]),
        Group(name: "Seasons", pictures: [
            "☀️", "🌸", "🌷", "🌻", "🍂", "🍁", "❄️", "🌈", "⛈️", "🌟", "⭐️", "🌕",
        ]),
    ]

    /// Every picture once, in the order the groups show them.
    public static var all: [String] {
        groups.flatMap(\.pictures)
    }

    /// The group holding a picture, so the editor opens on the one already chosen. Nil
    /// for a picture typed at the start of the name that no group offers.
    public static func group(containing picture: String?) -> Group? {
        guard let picture else { return nil }
        return groups.first { $0.pictures.contains(picture) }
    }
}
