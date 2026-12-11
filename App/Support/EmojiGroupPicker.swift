import AuroraCore
import SwiftUI

/// Emoji in named groups, as one row of a form: a row of group buttons above a grid of the
/// group on show. It opens on the group holding the chosen emoji.
struct EmojiGroupPicker: View {
    let groups: [EmojiGroup]
    /// The emoji shown as chosen, if any.
    let chosen: String?
    /// The color behind the chosen emoji and the group on show.
    let tint: Color
    let pick: (String) -> Void

    @State private var shownGroup: String

    /// `opensOn` picks the group to start on when it differs from the chosen emoji's, as for
    /// someone whose photo shows in place of their emoji.
    init(groups: [EmojiGroup], chosen: String?, opensOn start: String? = nil, tint: Color, pick: @escaping (String) -> Void) {
        self.groups = groups
        self.chosen = chosen
        self.tint = tint
        self.pick = pick
        let group = groups.group(containing: start ?? chosen) ?? groups.first
        _shownGroup = State(initialValue: group?.name ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(groups) { group in
                        let isShown = group.name == shownGroup
                        Button {
                            shownGroup = group.name
                        } label: {
                            Text(group.name)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(isShown ? tint.opacity(0.5) : Color.secondary.opacity(0.15), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isShown ? .isSelected : [])
                    }
                }
            }
            // As many to a row as fit, so the grid works on a phone as well as an iPad.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 6)], spacing: 10) {
                ForEach(shownEmoji, id: \.self) { emoji in
                    Button {
                        pick(emoji)
                    } label: {
                        Text(emoji)
                            .font(.title)
                            .frame(width: 50, height: 50)
                            .background(emoji == chosen ? tint.opacity(0.5) : Color.clear, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(emoji == chosen ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var shownEmoji: [String] {
        groups.first { $0.name == shownGroup }?.emoji ?? groups.allEmoji
    }
}
