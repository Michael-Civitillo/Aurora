import AuroraCore
import SwiftUI

/// Makes or changes a countdown kept on this device, with no calendar behind it. Nothing
/// is saved until Add or Done, so a half-typed countdown never shows on the board.
struct LocalCountdownEditor: View {
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    let onSave: (LocalCountdown) -> Void
    let onDelete: () -> Void

    @State private var draft: LocalCountdown
    @State private var lastsSeveralDays: Bool
    @State private var isConfirmingDelete = false

    /// The group of pictures on show, starting on the one that holds the chosen picture.
    @State private var pictureGroup: String

    init(countdown: LocalCountdown, isNew: Bool, onSave: @escaping (LocalCountdown) -> Void, onDelete: @escaping () -> Void) {
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
        _draft = State(initialValue: countdown)
        _lastsSeveralDays = State(initialValue: countdown.lastDay > countdown.firstDay)
        let group = CountdownPictures.group(containing: countdown.emoji) ?? CountdownPictures.groups[0]
        _pictureGroup = State(initialValue: group.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Such as Beach week or Mia's birthday", text: $draft.title)
                        .textInputAutocapitalization(.sentences)
                }

                Section {
                    DatePicker(lastsSeveralDays ? "Starts" : "Date", selection: firstDate, displayedComponents: .date)
                    Toggle("Lasts more than a day", isOn: $lastsSeveralDays)
                        .onChange(of: lastsSeveralDays) { _, isOn in
                            // A trip starts out two days long rather than ending as it starts.
                            if isOn, draft.lastDay <= draft.firstDay {
                                draft.lastDay = draft.firstDay.adding(days: 1)
                            }
                        }
                    if lastsSeveralDays {
                        DatePicker("Ends", selection: lastDate, in: draft.firstDay.start(in: .current)..., displayedComponents: .date)
                    }
                    Toggle("Every year", isOn: $draft.repeatsYearly)
                } header: {
                    Text("When")
                } footer: {
                    if hasPassed {
                        Text("That day has passed. Pick a later one, or switch on Every year.")
                            .foregroundStyle(PaletteColor.coral.ink)
                    } else {
                        Text("Every year suits birthdays and holidays: once the day has passed, it counts down to the next one.")
                    }
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CountdownPictures.groups) { group in
                                Button {
                                    pictureGroup = group.name
                                } label: {
                                    Text(group.name)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            pictureGroup == group.name ? Color(draft.color).opacity(0.5) : Color.secondary.opacity(0.15),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(pictureGroup == group.name ? .isSelected : [])
                            }
                        }
                    }
                    // As many to a row as fit, so the grid works on a phone as well as an iPad.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 6)], spacing: 10) {
                        ForEach(shownPictures, id: \.self) { emoji in
                            Button {
                                draft.emoji = emoji
                            } label: {
                                Text(emoji)
                                    .font(.title)
                                    .frame(width: 50, height: 50)
                                    .background(
                                        draft.emoji == emoji ? Color(draft.color).opacity(0.5) : Color.clear,
                                        in: Circle()
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(draft.emoji == emoji ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Picture")
                } footer: {
                    Text("For any other emoji, start the name with it, such as 🦩 Flamingo day.")
                }

                Section("Color") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 8)], spacing: 10) {
                        ForEach(PaletteColor.allCases, id: \.self) { color in
                            Button {
                                draft.color = color
                            } label: {
                                Circle()
                                    .fill(Color(color))
                                    .frame(width: 40, height: 40)
                                    .overlay {
                                        if draft.color == color {
                                            Image(systemName: "checkmark")
                                                .font(.headline.weight(.heavy))
                                                .foregroundStyle(.black.opacity(0.75))
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.displayName)
                            .accessibilityAddTraits(draft.color == color ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                if !isNew {
                    Section {
                        Button("Delete Countdown", role: .destructive) {
                            isConfirmingDelete = true
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "New Countdown" : "Edit Countdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Done") {
                        onSave(finished)
                        dismiss()
                    }
                    .disabled(finished.title.isEmpty || hasPassed)
                }
            }
            .confirmationDialog("Delete this countdown?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete Countdown", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            }
        }
    }

    /// The countdown as it will be saved. An emoji typed at the start of the name becomes
    /// the picture, and a single day ends on the day it starts.
    private var finished: LocalCountdown {
        var countdown = draft
        let parts = EmojiTitle.split(draft.title)
        countdown.title = parts.title
        if let emoji = parts.emoji {
            countdown.emoji = emoji
        }
        if !lastsSeveralDays {
            countdown.lastDay = countdown.firstDay
        }
        return countdown
    }

    /// The pictures in the group on show.
    private var shownPictures: [String] {
        CountdownPictures.groups.first { $0.name == pictureGroup }?.pictures ?? CountdownPictures.all
    }

    /// True when a one-off countdown would already be over, so there is nothing to count down to.
    private var hasPassed: Bool {
        finished.isFinished(on: LocalDay.today)
    }

    /// The first day. Moving it moves the last day too, so a trip keeps its length.
    private var firstDate: Binding<Date> {
        Binding(
            get: { draft.firstDay.start(in: .current) },
            set: { date in
                let day = LocalDay(date, in: .current)
                let extraDays = draft.firstDay.days(until: draft.lastDay)
                draft.firstDay = day
                draft.lastDay = day.adding(days: extraDays)
            }
        )
    }

    private var lastDate: Binding<Date> {
        Binding(
            get: { max(draft.firstDay, draft.lastDay).start(in: .current) },
            set: { date in
                draft.lastDay = max(draft.firstDay, LocalDay(date, in: .current))
            }
        )
    }
}
