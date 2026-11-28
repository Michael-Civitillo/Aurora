import AppIntents
import AuroraCore
import EventKit
import Observation
import SwiftUI

/// "12 sleeps until Epic Universe!" Every event in the chosen calendars becomes a
/// countdown, so anyone can add one from their phone.
@MainActor
final class CountdownsModule: HubModule {
    let id = "countdowns"
    let title = "Countdowns"
    let symbol = "party.popper.fill"
    let tint = PaletteColor.sunshine

    let store: CountdownStore

    init(hub: HubModel) {
        store = CountdownStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(CountdownsTile(store: store)) }
    func detail() -> AnyView { AnyView(CountdownsDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(CountdownsSettingsView(store: store)) }
    func start() { store.reload() }
    func refresh() async { await store.service.refreshNow() }

    func ambient() -> AnyView? {
        guard let next = store.countdowns.first else { return nil }
        return AnyView(CountdownAmbientLine(countdown: next, unit: store.unit))
    }
}

@MainActor
@Observable
final class CountdownStore {
    /// Countdowns that have not finished, soonest first, up to a year ahead.
    private(set) var countdowns: [Countdown] = []

    private unowned let hub: HubModel
    @ObservationIgnored private var sources: [String: EKEvent] = [:]

    init(hub: HubModel) {
        self.hub = hub
        hub.calendarService.onChange(module: "countdowns") { [weak self] in self?.reload() }
    }

    var service: CalendarService {
        hub.calendarService
    }

    var calendarIDs: Set<String> {
        hub.settings.countdowns.calendarIDs
    }

    var unit: CountdownUnit {
        hub.settings.countdowns.unit
    }

    /// The chosen calendars that are still on this device. One can go missing when its
    /// account is removed and added again. The choice is kept, as EventKit can list
    /// fewer calendars for a while during a sync.
    var liveCalendarIDs: Set<String> {
        guard service.access == .granted, !service.isDemo else { return calendarIDs }
        return calendarIDs.intersection(service.calendars.map(\.id))
    }

    /// Chosen calendars that are no longer on this device.
    var missingCalendarIDs: Set<String> {
        calendarIDs.subtracting(liveCalendarIDs)
    }

    /// The calendar a new countdown goes into: the first chosen one on this device, by name.
    var calendarForNewCountdowns: String? {
        service.calendars.filter { calendarIDs.contains($0.id) }.min { $0.title < $1.title }?.id
    }

    func reload() {
        let today = LocalDay.today
        let loaded = service.events(from: today, to: today.adding(days: 367), calendarIDs: calendarIDs, family: hub.settings.family)
        sources = loaded.sources
        let updated = Countdowns.upcoming(Countdowns.make(from: loaded.events, timeZone: .current), on: today)
        let isChanged = updated.map { [$0.id, $0.title] } != countdowns.map { [$0.id, $0.title] }
        countdowns = updated
        // Siri learns countdown names, so "How many sleeps until Christmas?" works.
        if isChanged, !hub.isDemo {
            AuroraShortcuts.updateAppShortcutParameters()
        }
    }

    func sourceEvent(for countdown: Countdown) -> EKEvent? {
        sources[countdown.id]
    }
}

// MARK: Tile

struct CountdownsTile: View {
    @Environment(HubModel.self) private var hub
    let store: CountdownStore

    var body: some View {
        Group {
            if store.service.access != .granted {
                CalendarAccessHint(service: store.service, purpose: "countdowns")
            } else if store.calendarIDs.isEmpty {
                TileHint(text: "Pick a calendar for countdowns in Settings. Every event in it becomes a countdown.")
            } else if store.liveCalendarIDs.isEmpty {
                TileHint(text: "Your countdowns calendar is no longer on this \(ThisDevice.name). Choose it again in Settings.")
            } else if store.countdowns.isEmpty {
                TileHint(text: "Nothing to count down to yet. Add an event to your countdowns calendar.")
            } else {
                TimelineView(.everyMinute) { timeline in
                    let today = LocalDay(timeline.date, in: .current)
                    ViewThatFits(in: .vertical) {
                        list(today: today, extra: 3)
                        list(today: today, extra: 2)
                        list(today: today, extra: 1)
                        list(today: today, extra: 0)
                    }
                }
            }
        }
    }

    private func list(today: LocalDay, extra: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let next = store.countdowns.first {
                CountdownHero(countdown: next, today: today, unit: store.unit)
            }
            ForEach(store.countdowns.dropFirst().prefix(extra)) { countdown in
                CountdownRow(countdown: countdown, today: today, unit: store.unit)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The next countdown, big.
private struct CountdownHero: View {
    let countdown: Countdown
    let today: LocalDay
    let unit: CountdownUnit

    var body: some View {
        let phrase = Countdowns.phrase(for: Countdowns.status(of: countdown, on: today), unit: unit)
        HStack(alignment: .center, spacing: 16) {
            Text(countdown.emoji ?? "🎉")
                .font(.system(size: 52))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(phrase.value)
                        .font(.system(size: 56, weight: .heavy))
                        .monospacedDigit()
                    if !phrase.label.isEmpty {
                        Text(phrase.label)
                            .font(.title2.weight(.bold))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Text(phrase.label.isEmpty || phrase.value.hasPrefix("Day") ? countdown.title : "until \(countdown.title)")
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
            }
        }
    }
}

/// A later countdown, on one line.
private struct CountdownRow: View {
    let countdown: Countdown
    let today: LocalDay
    let unit: CountdownUnit

    var body: some View {
        let phrase = Countdowns.phrase(for: Countdowns.status(of: countdown, on: today), unit: unit)
        HStack(spacing: 12) {
            Text(countdown.emoji ?? "🎉")
                .font(.title2)
                .frame(width: 36)
            Text(countdown.title)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(phrase.label.isEmpty ? phrase.value : "\(phrase.value) \(phrase.label)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(countdown.color).opacity(0.28), in: Capsule())
        }
    }
}

/// The next countdown, for the photo frame.
private struct CountdownAmbientLine: View {
    let countdown: Countdown
    let unit: CountdownUnit

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let today = LocalDay(timeline.date, in: .current)
            Text("\(countdown.emoji ?? "🎉")  \(Countdowns.sentence(for: countdown, on: today, unit: unit))")
                .font(.title3.weight(.semibold))
        }
    }
}

/// A gentle prompt shown on a tile that has nothing to show yet.
struct TileHint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.subdued)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Full screen

struct CountdownsDetailView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: CountdownStore
    @State private var editor: EditorRequest?

    var body: some View {
        Group {
            if store.service.access != .granted {
                CalendarAccessView(service: store.service)
                    .adaptivePadding(28)
                    .hubCard()
                    .adaptivePadding(24)
                    .frame(maxWidth: 640, maxHeight: .infinity)
            } else if store.calendarIDs.isEmpty {
                ContentUnavailableView {
                    Label("No countdown calendar yet", systemImage: "party.popper")
                } description: {
                    Text("Make a calendar called Countdowns in Google Calendar or iCloud, add it to this \(ThisDevice.name), then choose it in Settings. Start an event's name with an emoji to give it a picture.")
                } actions: {
                    Button("Open Settings") { hub.openSettings() }
                        .buttonStyle(.borderedProminent)
                }
                .hubCard()
                .adaptivePadding(24)
            } else if store.liveCalendarIDs.isEmpty {
                ContentUnavailableView {
                    Label("Countdown calendar not found", systemImage: "party.popper")
                } description: {
                    Text("Your countdowns calendar is no longer on this \(ThisDevice.name). Choose it again in Settings.")
                } actions: {
                    Button("Open Settings") { hub.openSettings() }
                        .buttonStyle(.borderedProminent)
                }
                .hubCard()
                .adaptivePadding(24)
            } else {
                TimelineView(.everyMinute) { timeline in
                    grid(today: LocalDay(timeline.date, in: .current))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editor = .allDay(on: LocalDay.today.adding(days: 7), calendarID: store.calendarForNewCountdowns)
                } label: {
                    Label("Add countdown", systemImage: "plus")
                }
                .disabled(store.calendarForNewCountdowns == nil || store.service.access != .granted || hub.isDemo)
            }
        }
        .eventEditor($editor, service: store.service)
        .onAppear { store.reload() }
    }

    private func grid(today: LocalDay) -> some View {
        ScrollView {
            if store.countdowns.isEmpty {
                ContentUnavailableView(
                    "Nothing to count down to",
                    systemImage: "calendar.badge.plus",
                    description: Text("Tap + to add one.")
                )
                .hubCard()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .compact ? 150 : 260), spacing: sizeClass == .compact ? 12 : 20)], spacing: sizeClass == .compact ? 12 : 20) {
                ForEach(store.countdowns) { countdown in
                    Button {
                        if let source = store.sourceEvent(for: countdown) {
                            editor = .edit(source)
                        }
                    } label: {
                        CountdownCard(countdown: countdown, today: today, unit: store.unit)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .adaptivePadding(24)
    }
}

private struct CountdownCard: View {
    let countdown: Countdown
    let today: LocalDay
    let unit: CountdownUnit

    var body: some View {
        let phrase = Countdowns.phrase(for: Countdowns.status(of: countdown, on: today), unit: unit)
        VStack(spacing: 8) {
            Text(countdown.emoji ?? "🎉")
                .font(.system(size: 64))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(phrase.value)
                    .font(.system(size: 54, weight: .heavy))
                    .monospacedDigit()
                if !phrase.label.isEmpty {
                    Text(phrase.label)
                        .font(.title2.weight(.bold))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(countdown.title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text(dateText)
                .font(.subheadline)
                .foregroundStyle(.subdued)
        }
        .adaptivePadding(24)
        .frame(maxWidth: .infinity, minHeight: 250)
        .background(Color(countdown.color).opacity(0.18), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .hubCard()
    }

    private var dateText: String {
        countdown.length > 1
            ? "\(DayText.long(countdown.firstDay)) to \(DayText.monthDay(countdown.lastDay))"
            : DayText.long(countdown.firstDay)
    }
}

// MARK: Settings

struct CountdownsSettingsView: View {
    @Environment(HubModel.self) private var hub
    let store: CountdownStore

    var body: some View {
        Form {
            if store.service.access == .granted {
                Section {
                    CalendarToggleList(calendars: store.service.calendars, isOn: isChosen)
                    // A chosen calendar that has gone can still be switched off.
                    ForEach(store.missingCalendarIDs.sorted(), id: \.self) { id in
                        Toggle(isOn: isMissingChosen(id)) {
                            VStack(alignment: .leading) {
                                Text("Missing calendar")
                                Text("No longer on this \(ThisDevice.name)")
                                    .font(.footnote)
                                    .foregroundStyle(.subdued)
                            }
                        }
                    }
                } header: {
                    Text("Countdown calendars")
                } footer: {
                    Text("Every event in these calendars becomes a countdown, and they stay off the Calendar tile. Start an event's name with an emoji, such as 🎢 Epic Universe, to give it a picture.")
                }
                Section {
                    Picker("Count in", selection: hub.binding(\.countdowns.unit)) {
                        Text("Sleeps").tag(CountdownUnit.sleeps)
                        Text("Days").tag(CountdownUnit.days)
                    }
                } footer: {
                    Text("Sleeps are easier for little ones: \"3 sleeps until Christmas.\"")
                }
            } else {
                Section {
                    CalendarAccessView(service: store.service, isCompact: true)
                        .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("Countdowns")
    }

    private func isChosen(_ calendar: CalendarInfo) -> Binding<Bool> {
        Binding(
            get: { hub.settings.countdowns.calendarIDs.contains(calendar.id) },
            set: { isChosen in
                hub.update { settings in
                    if isChosen {
                        settings.countdowns.calendarIDs.insert(calendar.id)
                        if settings.meals.calendarID == calendar.id {
                            settings.meals.calendarID = nil
                        }
                    } else {
                        settings.countdowns.calendarIDs.remove(calendar.id)
                    }
                }
                store.service.changed()
            }
        )
    }

    /// Switching a missing calendar off forgets it.
    private func isMissingChosen(_ id: String) -> Binding<Bool> {
        Binding(
            get: { hub.settings.countdowns.calendarIDs.contains(id) },
            set: { isChosen in
                guard !isChosen else { return }
                hub.update { settings in
                    settings.countdowns.calendarIDs.remove(id)
                }
                store.service.changed()
            }
        )
    }
}
