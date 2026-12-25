import AppIntents
import AuroraCore
import EventKit
import Observation
import SwiftUI

/// "12 sleeps until Epic Universe!" Countdowns come from three places, in any mix: every
/// event in the chosen calendars, so anyone can add one from their phone; single events
/// picked from any calendar; and countdowns made in Aurora, which stay on this device.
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

    var settings: CountdownSettings {
        hub.settings.countdowns
    }

    var calendarIDs: Set<String> {
        settings.calendarIDs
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
        let end = today.adding(days: 367)
        let family = hub.settings.family
        let fromCalendars = service.events(from: today, to: end, calendarIDs: calendarIDs, family: family)
        let picked = service.pickedEvents(settings.pickedEventIDs, from: today, to: end, family: family)
        sources = fromCalendars.sources.merging(picked.sources) { fromCalendar, _ in fromCalendar }
        let fromCalendarCountdowns = Countdowns.make(from: fromCalendars.events, timeZone: .current)
        let pickedCountdowns = Countdowns.make(from: picked.events, timeZone: .current) { event in
            CountdownOrigin.pickedEvent(picked.pickIDs[event.id] ?? event.id)
        }
        let localCountdowns = Countdowns.make(from: settings.localCountdowns, on: today)
        let updated = Countdowns.upcoming(fromCalendarCountdowns + pickedCountdowns + localCountdowns, on: today)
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

    // MARK: Countdowns made in Aurora

    /// A countdown to start from, a week ahead, in a color the others use least.
    func newLocalCountdown() -> LocalCountdown {
        let used = Dictionary(grouping: settings.localCountdowns, by: \.color).mapValues(\.count)
        let color = PaletteColor.allCases.min { (used[$0] ?? 0) < (used[$1] ?? 0) } ?? .sunshine
        return LocalCountdown(title: "", emoji: "🎉", firstDay: LocalDay.today.adding(days: 7), color: color)
    }

    func localCountdown(id: UUID) -> LocalCountdown? {
        settings.localCountdowns.first { $0.id == id }
    }

    func save(_ countdown: LocalCountdown) {
        hub.update { $0.countdowns.save(countdown, today: LocalDay.today) }
        reload()
    }

    func deleteLocalCountdown(id: UUID) {
        hub.update { $0.countdowns.deleteLocalCountdown(id: id, today: LocalDay.today) }
        reload()
    }

    // MARK: Events picked from the calendar

    func isPicked(_ pickID: String) -> Bool {
        settings.pickedEventIDs.contains(pickID)
    }

    func setPicked(_ pickID: String, _ isPicked: Bool) {
        hub.update { settings in
            if isPicked {
                settings.countdowns.pickedEventIDs.insert(pickID)
            } else {
                settings.countdowns.pickedEventIDs.remove(pickID)
            }
        }
        reload()
    }

    /// Events in the coming year that could be picked. The countdown calendars are left
    /// out, as their events all count already, and so is the meals calendar.
    func eventsToPick() -> [PickableEvent] {
        let today = LocalDay.today
        let leftOut = calendarIDs.union(hub.settings.meals.calendarID.map { [$0] } ?? [])
        return service.eventsToPick(from: today, to: today.adding(days: 367), excluding: leftOut, family: hub.settings.family)
    }
}

// MARK: Tile

struct CountdownsTile: View {
    @Environment(HubModel.self) private var hub
    let store: CountdownStore

    var body: some View {
        Group {
            if store.countdowns.isEmpty {
                if !store.settings.hasSources {
                    TileHint(text: "Tap to add a countdown: make one on this \(ThisDevice.name), or pick an event from the calendar.")
                } else if store.settings.usesCalendar, store.service.access != .granted {
                    CalendarAccessHint(service: store.service, purpose: "countdowns")
                } else if !store.calendarIDs.isEmpty, store.liveCalendarIDs.isEmpty {
                    TileHint(text: "Your countdowns calendar is no longer on this \(ThisDevice.name). Choose it again in Settings.")
                } else {
                    TileHint(text: "Nothing to count down to yet. Tap to add one.")
                }
            } else {
                TimelineView(.everyMinute) { timeline in
                    let today = LocalDay(timeline.date, in: .current)
                    ViewThatFits(in: .vertical) {
                        list(today: today, extra: 3)
                        list(today: today, extra: 2)
                        list(today: today, extra: 1)
                        list(today: today, extra: 0)
                        // The next one alone, smaller, when notices take the tile's room.
                        list(today: today, extra: 0, size: .medium)
                        list(today: today, extra: 0, size: .oneLine)
                    }
                }
            }
        }
    }

    private func list(today: LocalDay, extra: Int, size: CountdownHero.Size = .large) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let next = store.countdowns.first {
                CountdownHero(countdown: next, today: today, unit: store.unit, size: size)
            }
            ForEach(store.countdowns.dropFirst().prefix(extra)) { countdown in
                CountdownRow(countdown: countdown, today: today, unit: store.unit)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The next countdown, as big as the tile has room for.
private struct CountdownHero: View {
    enum Size {
        case large, medium
        /// The number and what it counts down to side by side.
        case oneLine
    }

    let countdown: Countdown
    let today: LocalDay
    let unit: CountdownUnit
    var size = Size.large

    var body: some View {
        let phrase = Countdowns.phrase(for: Countdowns.status(of: countdown, on: today), unit: unit)
        let title = phrase.label.isEmpty || phrase.value.hasPrefix("Day") ? countdown.title : "until \(countdown.title)"
        switch size {
        case .large:
            HStack(alignment: .center, spacing: 16) {
                emoji(52)
                VStack(alignment: .leading, spacing: 0) {
                    number(phrase, size: 56, label: .title2)
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                }
            }
        case .medium:
            HStack(alignment: .center, spacing: 14) {
                emoji(40)
                VStack(alignment: .leading, spacing: 0) {
                    number(phrase, size: 36, label: .headline)
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                }
            }
        case .oneLine:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                emoji(26)
                number(phrase, size: 28, label: .headline)
                    .layoutPriority(1)
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private func emoji(_ size: CGFloat) -> some View {
        Text(countdown.emoji ?? "🎉")
            .font(.system(size: size))
    }

    private func number(_ phrase: CountdownPhrase, size: CGFloat, label: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(phrase.value)
                .font(.system(size: size, weight: .heavy))
                .monospacedDigit()
            if !phrase.label.isEmpty {
                Text(phrase.label)
                    .font(label.weight(.bold))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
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
    @Environment(\.dynamicTypeSize) private var typeSize
    let store: CountdownStore
    /// An event in a calendar being added or changed in the system's editor.
    @State private var editor: EditorRequest?
    /// A countdown made in Aurora being added or changed.
    @State private var localEditor: LocalCountdownRequest?
    @State private var isPicking = false
    /// A picked event that was tapped, to change or stop counting down to.
    @State private var pickedChoice: Countdown?

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            content(today: LocalDay(timeline.date, in: .current))
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        localEditor = LocalCountdownRequest(countdown: store.newLocalCountdown(), isNew: true)
                    } label: {
                        Label("New Countdown", systemImage: "square.and.pencil")
                    }
                    Button {
                        isPicking = true
                    } label: {
                        Label("Pick from Calendar", systemImage: "calendar")
                    }
                    if let calendarID = store.calendarForNewCountdowns, store.service.access == .granted, !hub.isDemo {
                        Button {
                            editor = .allDay(on: LocalDay.today.adding(days: 7), calendarID: calendarID)
                        } label: {
                            Label("New Event in Countdowns Calendar", systemImage: "calendar.badge.plus")
                        }
                    }
                } label: {
                    Label("Add countdown", systemImage: "plus")
                }
                .skyBarButton()
            }
        }
        .eventEditor($editor, service: store.service)
        .sheet(item: $localEditor) { request in
            LocalCountdownEditor(
                countdown: request.countdown,
                isNew: request.isNew,
                onSave: { store.save($0) },
                onDelete: { store.deleteLocalCountdown(id: request.countdown.id) }
            )
        }
        .sheet(isPresented: $isPicking) {
            CountdownEventPicker(store: store)
        }
        .confirmationDialog(
            pickedChoice?.title ?? "",
            isPresented: Binding(get: { pickedChoice != nil }, set: { if !$0 { pickedChoice = nil } }),
            titleVisibility: .visible,
            presenting: pickedChoice
        ) { countdown in
            if let source = store.sourceEvent(for: countdown), !hub.isDemo {
                Button("Edit Event") { editor = .edit(source) }
            }
            if let pickID = countdown.origin.pickedEventID {
                Button("Stop Counting Down", role: .destructive) { store.setPicked(pickID, false) }
            }
        } message: { _ in
            Text("The event stays in the calendar.")
        }
        .onAppear { store.reload() }
    }

    private func content(today: LocalDay) -> some View {
        ScrollView {
            VStack(spacing: sizeClass == .compact ? 12 : 20) {
                notice
                if store.countdowns.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing to count down to", systemImage: "party.popper")
                    } description: {
                        Text("Make a countdown on this \(ThisDevice.name), or pick an event from any calendar. To count down to every event in a calendar, such as a shared Countdowns calendar, choose it in Settings.")
                    } actions: {
                        Button("New Countdown") {
                            localEditor = LocalCountdownRequest(countdown: store.newLocalCountdown(), isNew: true)
                        }
                        .prominentButtonStyle()
                        Button("Pick from Calendar") { isPicking = true }
                            .buttonStyle(.bordered)
                    }
                    .hubCard()
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: narrowestCard), spacing: sizeClass == .compact ? 12 : 20)], spacing: sizeClass == .compact ? 12 : 20) {
                        ForEach(store.countdowns) { countdown in
                            Button {
                                open(countdown)
                            } label: {
                                CountdownCard(countdown: countdown, today: today, unit: store.unit)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            // Inside the scroll view, so the cards scroll on to the edges of the screen.
            .adaptivePadding(24)
        }
    }

    /// At the accessibility text sizes the cards are wider, which is one to a row on a phone.
    private var narrowestCard: CGFloat {
        if sizeClass == .compact { return typeSize.isAccessibilitySize ? 280 : 150 }
        return typeSize.isAccessibilitySize ? 340 : 260
    }

    /// Why countdowns from the calendar are missing, when they are.
    @ViewBuilder
    private var notice: some View {
        if store.settings.usesCalendar, store.service.access != .granted {
            CalendarAccessView(service: store.service)
                .adaptivePadding(28)
                .hubCard()
                .frame(maxWidth: 640)
        } else if !store.calendarIDs.isEmpty, store.liveCalendarIDs.isEmpty {
            ContentUnavailableView {
                Label("Countdown calendar not found", systemImage: "calendar.badge.exclamationmark")
            } description: {
                Text("Your countdowns calendar is no longer on this \(ThisDevice.name). Choose it again in Settings.")
            } actions: {
                Button("Open Settings") { hub.openSettings() }
                    .prominentButtonStyle()
            }
            .hubCard()
        }
    }

    /// Opens a countdown where it can be changed: the calendar's editor for an event in a
    /// countdown calendar, a choice for a picked event, and Aurora's editor for its own.
    private func open(_ countdown: Countdown) {
        switch countdown.origin {
        case .countdownCalendar:
            if let source = store.sourceEvent(for: countdown), !hub.isDemo {
                editor = .edit(source)
            }
        case .pickedEvent:
            pickedChoice = countdown
        case .local(let id):
            if let saved = store.localCountdown(id: id) {
                localEditor = LocalCountdownRequest(countdown: saved, isNew: false)
            }
        }
    }
}

/// What Aurora's countdown editor opens with.
struct LocalCountdownRequest: Identifiable {
    let countdown: LocalCountdown
    let isNew: Bool

    var id: UUID { countdown.id }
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
                .lineLimit(3)
            Text(dateText)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.subdued)
        }
        .adaptivePadding(24)
        // As tall as the tallest card beside it.
        .frame(maxWidth: .infinity, minHeight: 250, maxHeight: .infinity)
        .background(Color(countdown.color).opacity(0.18), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .hubCard()
    }

    private var dateText: String {
        DayText.span(from: countdown.firstDay, to: countdown.lastDay)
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
                    Text("Every event in these calendars becomes a countdown, so anyone can add one from their phone, and they stay off the Calendar tile. Start an event's name with an emoji, such as 🎢 Epic Universe, to give it a picture.\n\nTo count down to one event from any calendar, or to make a countdown that stays on this \(ThisDevice.name), tap + on the Countdowns screen.")
                }
            } else {
                Section {
                    CalendarAccessView(service: store.service, isCompact: true)
                        .padding(.vertical, 6)
                } header: {
                    Text("Countdown calendars")
                } footer: {
                    Text("Countdowns from the calendar need calendar access. To make a countdown that stays on this \(ThisDevice.name), which needs none, tap + on the Countdowns screen.")
                }
            }
            Section {
                Picker("Count in", selection: hub.binding(\.countdowns.unit)) {
                    Text("Sleeps").tag(CountdownUnit.sleeps)
                    Text("Days").tag(CountdownUnit.days)
                }
            } footer: {
                Text("Sleeps are easier for little ones: \"3 sleeps until Christmas.\"")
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
