/// A named group of emoji to choose from, such as Holidays or Animals. Pickers show one
/// group at a time, so a long list stays quick to look through.
public struct EmojiGroup: Identifiable, Hashable, Sendable {
    public let name: String
    public let emoji: [String]

    public var id: String { name }

    public init(_ name: String, _ emoji: [String]) {
        self.name = name
        self.emoji = emoji
    }
}

extension Array where Element == EmojiGroup {
    /// Every emoji once, in the order the groups show them.
    public var allEmoji: [String] {
        flatMap(\.emoji)
    }

    /// The group holding an emoji, so a picker opens on the one already chosen. Nil for
    /// one no group offers, such as an emoji typed at the start of a name.
    public func group(containing emoji: String?) -> EmojiGroup? {
        guard let emoji else { return nil }
        return first { $0.emoji.contains(emoji) }
    }
}
