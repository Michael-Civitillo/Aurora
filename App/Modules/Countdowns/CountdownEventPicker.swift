import AuroraCore
import SwiftUI

/// The coming year's events from this device's calendars, so single events can be picked
/// to count down to. A tap picks an event, and another tap lets it go. The event itself
/// stays as it is in its calendar.
struct CountdownEventPicker: View {
    @Environment(\.dismiss) private var dismiss
    let store: CountdownStore
    @State private var events: [PickableEvent] = []
    @State private var search = ""

    var body: some View {
        NavigationStack {
            Group {
                if store.service.access != .granted {
                    ScrollView {
                        CalendarAccessView(service: store.service)
                            .padding(24)
                    }
                } else if events.isEmpty {
                    ContentUnavailableView(
                        "No events in the coming year",
                        systemImage: "calendar",
                        description: Text("Events in this \(ThisDevice.name)'s calendars show here, apart from the countdown and meals calendars.")
                    )
                } else {
                    List {
                        ForEach(months) { month in
                            Section(DayText.monthYear(month.first)) {
                                ForEach(month.events) { row($0) }
                            }
                        }
                    }
                    .searchable(text: $search, prompt: "Search events")
                    .overlay {
                        if months.isEmpty {
                            ContentUnavailableView.search(text: search)
                        }
                    }
                }
            }
            .navigationTitle("Pick from Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear { events = store.eventsToPick() }
        // Connecting the calendar from here lists the events straight away.
        .onChange(of: store.service.access) { _, _ in events = store.eventsToPick() }
    }

    private func row(_ item: PickableEvent) -> some View {
        let isPicked = store.isPicked(item.pickID)
        let parts = EmojiTitle.split(item.event.title)
        return Button {
            store.setPicked(item.pickID, !isPicked)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let emoji = parts.emoji {
                        Text(emoji)
                            .font(.title2)
                    } else {
                        Circle()
                            .fill(Color(item.event.color))
                            .frame(width: 14, height: 14)
                    }
                }
                .frame(width: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(parts.title)
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    Text(detail(for: item.event))
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                }
                Spacer(minLength: 8)
                Image(systemName: isPicked ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title2)
                    .foregroundStyle(isPicked ? AnyShapeStyle(PaletteColor.mint.ink) : AnyShapeStyle(.subdued))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityHint(isPicked ? "Stops counting down to it" : "Counts down to it")
    }

    /// "Saturday, December 19 · Family", with the last day for an event that lasts several.
    private func detail(for event: AgendaEvent) -> String {
        let span = Agenda.daySpan(of: event, timeZone: .current)
        let days = span.last > span.first
            ? "\(DayText.long(span.first)) to \(DayText.monthDay(span.last))"
            : DayText.long(span.first)
        // The dot keeps to the date, so a line never starts with it.
        return event.calendarName.isEmpty ? days : "\(days)\u{00A0}· \(event.calendarName)"
    }

    /// The events that match the search, by the month they start in.
    private var months: [PickerMonth] {
        let matching = search.isEmpty ? events : events.filter { $0.event.title.localizedStandardContains(search) }
        var months: [PickerMonth] = []
        for item in matching {
            let month = LocalDay(item.event.start, in: .current).firstOfMonth
            if months.last?.first == month {
                months[months.count - 1].events.append(item)
            } else {
                months.append(PickerMonth(first: month, events: [item]))
            }
        }
        return months
    }
}

/// One month of events in the picker.
private struct PickerMonth: Identifiable {
    let first: LocalDay
    var events: [PickableEvent]

    var id: LocalDay { first }
}
