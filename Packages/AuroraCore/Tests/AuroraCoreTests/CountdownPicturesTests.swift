import Testing
@testable import AuroraCore

/// The pictures offered when making a countdown on the device.
@Suite struct CountdownPicturesTests {
    @Test func noPictureIsOfferedTwice() {
        let all = CountdownPictures.all
        #expect(Set(all).count == all.count)
        let names = CountdownPictures.groups.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(CountdownPictures.groups.allSatisfy { !$0.pictures.isEmpty })
    }

    /// Each one is a single emoji, read the same way as one typed at the start of a name.
    @Test func everyPictureIsOneEmoji() {
        for picture in CountdownPictures.all {
            #expect(picture.count == 1, "\(picture) is more than one character")
            let parts = EmojiTitle.split("\(picture) Beach week")
            #expect(parts.emoji == picture, "\(picture) is not read as an emoji")
            #expect(parts.title == "Beach week")
        }
    }

    /// A countdown saved with one of the first pictures still opens with it chosen.
    @Test func theFirstPicturesAreStillOffered() {
        let first = [
            "🎉", "🎂", "🎄", "🎃", "🐣", "🎆", "❤️", "🎁", "🎢", "🏰", "🏖️", "✈️", "🚗", "🏕️", "⛷️", "🎓", "🏫", "⚽️", "🎭", "🎶", "👶", "🐶", "🦖", "🌟",
        ]
        for picture in first {
            #expect(CountdownPictures.all.contains(picture), "\(picture) is no longer offered")
        }
    }

    @Test func theEditorOpensOnTheChosenPicturesGroup() {
        #expect(CountdownPictures.group(containing: "🎂")?.name == "Parties")
        #expect(CountdownPictures.group(containing: "🎢")?.name == "Days out")
        #expect(CountdownPictures.group(containing: "🦩") == nil)
        #expect(CountdownPictures.group(containing: nil) == nil)
    }
}
