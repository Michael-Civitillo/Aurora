import Testing
@testable import AuroraCore

/// The emoji offered for countdowns and family members, in named groups.
@Suite struct EmojiChoicesTests {
    static let choices = [CountdownPictures.groups, MemberEmoji.groups]

    @Test(arguments: choices)
    func noEmojiIsOfferedTwice(_ groups: [EmojiGroup]) {
        let all = groups.allEmoji
        #expect(Set(all).count == all.count)
        let names = groups.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(groups.allSatisfy { !$0.emoji.isEmpty })
    }

    /// Each one is a single emoji, read the same way as one typed at the start of a name.
    @Test(arguments: choices)
    func everyChoiceIsOneEmoji(_ groups: [EmojiGroup]) {
        for emoji in groups.allEmoji {
            #expect(emoji.count == 1, "\(emoji) is more than one character")
            let parts = EmojiTitle.split("\(emoji) Beach week")
            #expect(parts.emoji == emoji, "\(emoji) is not read as an emoji")
            #expect(parts.title == "Beach week")
        }
    }

    /// A countdown or person saved with one of the first emoji still opens with it chosen.
    @Test func theFirstChoicesAreStillOffered() {
        let countdowns = [
            "🎉", "🎂", "🎄", "🎃", "🐣", "🎆", "❤️", "🎁", "🎢", "🏰", "🏖️", "✈️", "🚗", "🏕️", "⛷️", "🎓", "🏫", "⚽️", "🎭", "🎶", "👶", "🐶", "🦖", "🌟",
        ]
        for emoji in countdowns {
            #expect(CountdownPictures.groups.allEmoji.contains(emoji), "\(emoji) is no longer offered for countdowns")
        }
        let family = [
            "🙂", "😎", "🦄", "🚀", "🐶", "🐱", "🦊", "🐼", "🦁", "🐸", "🦖", "🐙", "🌟", "🌈", "⚽️", "🏀", "🎨", "🎮", "🎧", "📚", "🍕", "🧁", "🎢", "🏰",
        ]
        for emoji in family {
            #expect(MemberEmoji.groups.allEmoji.contains(emoji), "\(emoji) is no longer offered for family members")
        }
        // The emoji a new person starts with, and the demo family's.
        for emoji in ["🙂", "🦄", "🚀", "🌟", "🎧"] {
            #expect(MemberEmoji.groups.allEmoji.contains(emoji))
        }
    }

    @Test func aPickerOpensOnTheChosenEmojisGroup() {
        #expect(CountdownPictures.groups.group(containing: "🎂")?.name == "Parties")
        #expect(CountdownPictures.groups.group(containing: "🎢")?.name == "Days out")
        #expect(MemberEmoji.groups.group(containing: "🦄")?.name == "Animals")
        #expect(MemberEmoji.groups.group(containing: "🙂")?.name == "Faces")
        #expect(MemberEmoji.groups.group(containing: "🦩") == nil)
        #expect(MemberEmoji.groups.group(containing: nil) == nil)
    }
}
