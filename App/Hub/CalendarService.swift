import AuroraCore
import EventKit
import EventKitUI
import Observation
import SwiftUI
import UIKit

/// The iPad's calendars, shared by every tile that shows events: the calendar,
/// countdowns and meals.
///
/// Aurora never talks to Google or iCloud itself. iPadOS syncs those accounts, and
/// EventKit hands the events over, so any calendar the iPad can show works here.
@MainActor
@Observable
final class CalendarService {
    enum Access {
        /// The family has not been asked yet.
        case notAsked
        case granted
        /// Aurora may add events but not read them, so it has nothing to show.
        case writeOnly
        case denied
    }

    private(set) var access = Access.notAsked
    /// Every calendar on the iPad, grouped by account.
    private(set) var calendars: [CalendarInfo] = []

    let eventStore = EKEventStore()
    let isDemo: Bool
    /// The tiles that are refreshing now. Only their stores reload when events change; a
    /// tile switched on later loads as it starts.
    @ObservationIgnored var runningModuleIDs: Set<String> = []
    @ObservationIgnored private var listeners: [(moduleID: String, reload: @MainActor () -> Void)] = []
    @ObservationIgnored private var changeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var pendingChange: Task<Void, Never>?
    @ObservationIgnored private let loop = RefreshLoop()
    /// When the board was last pulled down. Each calendar tile asks for a sync then, and
    /// one is enough.
    @ObservationIgnored private var refreshedNowAt: Date?

    init(isDemo: Bool) {
        self.isDemo = isDemo
        refreshAccess()
        loadCalendars()
    }

    // MARK: Access

    func refreshAccess() {
        guard !isDemo else {
            access = .granted
            return
        }
        access = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .writeOnly: .writeOnly
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() async {
        guard !isDemo else { return }
        _ = try? await eventStore.requestFullAccessToEvents()
        refreshAccess()
        changed()
    }

    // MARK: Keeping current

    /// Calls `listener` whenever events may have changed, while the tile `moduleID` is refreshing.
    func onChange(module moduleID: String, _ listener: @escaping @MainActor () -> Void) {
        listeners.append((moduleID: moduleID, reload: listener))
    }

    /// Call before the tiles start, as the app comes to the front.
    func start() {
        guard !isDemo else {
            changed()
            return
        }
        if changeObserver == nil {
            changeObserver = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged,
                object: eventStore,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.scheduleChange() }
            }
        }
        // The tiles load as they start, right after this, so they need access and the
        // calendar list as they are now.
        refreshAccess()
        loadCalendars()
        var isFirstRun = true
        // Every five minutes, ask iPadOS to sync its calendar accounts and read the result.
        // This also moves countdowns and meals on to the next day after midnight.
        loop.start(every: 300) { [weak self] in
            guard let self else { return .failed }
            self.refreshAccess()
            if self.access == .granted {
                self.eventStore.refreshSourcesIfNecessary()
            }
            // The first run only asks for a sync: the tiles have just loaded as they started.
            if isFirstRun {
                isFirstRun = false
            } else {
                self.changed()
            }
            return .ok
        }
    }

    func stop() {
        loop.stop()
    }

    /// Asks iPadOS to sync the calendar accounts and reloads the tiles now, as when the
    /// board is pulled down, then carries on the five-minute rhythm.
    func refreshNow() async {
        if let refreshedNowAt, Date().timeIntervalSince(refreshedNowAt) < 5 { return }
        refreshedNowAt = Date()
        guard !isDemo else {
            changed()
            return
        }
        await loop.refreshNow()
    }

    /// Tells every refreshing tile to reload, for instance after the family edits an event.
    func changed() {
        pendingChange?.cancel()
        pendingChange = nil
        loadCalendars()
        for listener in listeners where runningModuleIDs.contains(listener.moduleID) {
            listener.reload()
        }
    }

    /// Reloads shortly after EventKit reports a change, so a burst of reports while an
    /// account syncs reloads the tiles once.
    private func scheduleChange() {
        pendingChange?.cancel()
        pendingChange = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.changed()
        }
    }

    private func loadCalendars() {
        if isDemo {
            calendars = DemoMode.calendars
            return
        }
        guard access == .granted else {
            calendars = []
            return
        }
        calendars = eventStore.calendars(for: .event)
            .map(CalendarInfo.init)
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    // MARK: Reading

    func calendarName(for id: String) -> String? {
        calendars.first { $0.id == id }?.title
    }

    /// Events from the start of `first` to the start of `last` in the given calendars.
    /// Each event takes the color of the family member who owns its calendar.
    func events(from first: LocalDay, to last: LocalDay, calendarIDs: Set<String>, family: [FamilyMember]) -> LoadedEvents {
        guard access == .granted, !calendarIDs.isEmpty else { return LoadedEvents() }
        if isDemo {
            let start = first.start(in: .current), end = last.start(in: .current)
            let events = DemoMode.events(around: .today, family: family)
                .filter { calendarIDs.contains($0.calendarID) && $0.end > start && $0.start < end }
            return LoadedEvents(events: events)
        }
        let calendars = eventStore.calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return LoadedEvents() }
        let predicate = eventStore.predicateForEvents(
            withStart: first.start(in: .current),
            end: last.start(in: .current),
            calendars: calendars
        )
        var loaded = LoadedEvents()
        for event in eventStore.events(matching: predicate) {
            guard let agendaEvent = AgendaEvent(event, family: family) else { continue }
            loaded.sources[agendaEvent.id] = event
            loaded.events.append(agendaEvent)
        }
        return loaded
    }

    /// The times events picked for countdowns come round, from the start of `first` to the
    /// start of `last`, from whichever calendar each event is in now. `pickIDs` gives the
    /// identifier each was picked by.
    func pickedEvents(_ ids: Set<String>, from first: LocalDay, to last: LocalDay, family: [FamilyMember]) -> LoadedEvents {
        guard access == .granted, !ids.isEmpty else { return LoadedEvents() }
        if isDemo {
            // A demo event is picked by its own id.
            let start = first.start(in: .current), end = last.start(in: .current)
            let events = DemoMode.events(around: .today, family: family)
                .filter { ids.contains($0.id) && $0.end > start && $0.start < end }
            return LoadedEvents(events: events, pickIDs: Dictionary(uniqueKeysWithValues: events.map { ($0.id, $0.id) }))
        }
        var loaded = LoadedEvents()
        for event in eventStore.occurrences(ofEvents: ids, from: first.start(in: .current), to: last.start(in: .current)) {
            guard let agendaEvent = AgendaEvent(event, family: family), let pickID = event.eventIdentifier else { continue }
            loaded.sources[agendaEvent.id] = event
            loaded.pickIDs[agendaEvent.id] = pickID
            loaded.events.append(agendaEvent)
        }
        return loaded
    }

    /// Events from the start of `first` to the start of `last` that could be picked for a
    /// countdown, soonest first, from every calendar but `excluded`. Hidden calendars are
    /// included, as a holidays calendar kept off the Calendar tile is a good place to find
    /// one. Each event is listed once, so a repeating event shows only its next time.
    func eventsToPick(from first: LocalDay, to last: LocalDay, excluding excluded: Set<String>, family: [FamilyMember]) -> [PickableEvent] {
        let calendarIDs = Set(calendars.map(\.id)).subtracting(excluded)
        let loaded = events(from: first, to: last, calendarIDs: calendarIDs, family: family)
        var seen = Set<String>()
        return loaded.events
            .sorted { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
            .compactMap { event in
                let pickID = isDemo ? event.id : loaded.sources[event.id]?.eventIdentifier
                guard let pickID, seen.insert(pickID).inserted else { return nil }
                return PickableEvent(event: event, pickID: pickID)
            }
    }
}

/// Events read from EventKit, with the EventKit objects kept for editing.
struct LoadedEvents {
    var events: [AgendaEvent] = []
    var sources: [String: EKEvent] = [:]
    /// For events picked for countdowns, the identifier each was picked by, by event id.
    var pickIDs: [String: String] = [:]
}

/// An event that could become a countdown, with the identifier to keep when it is picked.
struct PickableEvent: Identifiable {
    let event: AgendaEvent
    /// EventKit's identifier for the event, shared by every time a repeating event comes round.
    let pickID: String

    var id: String { pickID }
}

extension AgendaEvent {
    /// An EventKit event as the tiles show it, in the color of the family member who owns
    /// its calendar. Each time a repeating event comes round has an id of its own, which
    /// starts with the part every time shares.
    init?(_ event: EKEvent, family: [FamilyMember]) {
        guard let start = event.startDate, let end = event.endDate else { return nil }
        let calendarID = event.calendar?.calendarIdentifier ?? ""
        self.init(
            id: "\(event.calendarItemIdentifier)|\(Int(start.timeIntervalSince1970))",
            title: event.title ?? "Untitled",
            start: start,
            end: end,
            isAllDay: event.isAllDay,
            calendarID: calendarID,
            calendarName: event.calendar?.title ?? "",
            color: family.owner(ofCalendar: calendarID)?.color.rgb ?? RGBColor(cgColor: event.calendar?.cgColor),
            location: event.location
        )
    }
}

extension EKEventStore {
    /// The times the events with these identifiers come round from `start` to `end`.
    /// Each event is looked up first to find the calendar it is in now, so only those
    /// calendars are searched. An event that was deleted is left out.
    func occurrences(ofEvents ids: Set<String>, from start: Date, to end: Date) -> [EKEvent] {
        guard !ids.isEmpty else { return [] }
        let calendarIDs = Set(ids.compactMap { event(withIdentifier: $0)?.calendar?.calendarIdentifier })
        let searched = calendars(for: .event).filter { calendarIDs.contains($0.calendarIdentifier) }
        guard !searched.isEmpty else { return [] }
        let predicate = predicateForEvents(withStart: start, end: end, calendars: searched)
        return events(matching: predicate).filter { event in
            event.eventIdentifier.map { ids.contains($0) } ?? false
        }
    }
}

/// A calendar on this iPad, such as "Family" in a Google account.
struct CalendarInfo: Identifiable, Hashable {
    let id: String
    let title: String
    /// The account the calendar belongs to, such as "Gmail" or "iCloud".
    let account: String
    /// Tells apart two accounts with the same name, such as two Gmail accounts.
    var accountID = ""
    let color: RGBColor
}

extension CalendarInfo {
    init(_ calendar: EKCalendar) {
        self.init(
            id: calendar.calendarIdentifier,
            title: calendar.title,
            account: calendar.source?.title ?? "",
            accountID: calendar.source?.sourceIdentifier ?? "",
            color: RGBColor(cgColor: calendar.cgColor)
        )
    }
}

/// An account on this iPad, such as iCloud or Gmail, with its calendars.
struct CalendarAccount: Identifiable {
    let id: String
    let title: String
    var calendars: [CalendarInfo]
}

extension Array where Element == CalendarInfo {
    /// The calendars gathered by account, each account where its first calendar comes.
    var byAccount: [CalendarAccount] {
        var accounts: [CalendarAccount] = []
        for calendar in self {
            let id = calendar.accountID.isEmpty ? calendar.account : calendar.accountID
            if let index = accounts.firstIndex(where: { $0.id == id }) {
                accounts[index].calendars.append(calendar)
            } else {
                accounts.append(CalendarAccount(id: id, title: calendar.account, calendars: [calendar]))
            }
        }
        return accounts
    }
}

extension RGBColor {
    /// Converts a calendar's color, falling back to sky blue when it has none.
    init(cgColor: CGColor?) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        if let cgColor, UIColor(cgColor: cgColor).getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            self = RGBColor(red: Double(red), green: Double(green), blue: Double(blue))
        } else {
            self = PaletteColor.sky.rgb
        }
    }
}

// MARK: - Adding and editing events

/// What the event editor should open with.
struct EditorRequest: Identifiable {
    let id = UUID()
    /// The event to change, or nil to create one.
    var event: EKEvent?
    /// When a new event should start.
    var start: Date
    var isAllDay = false
    /// The calendar for a new event. Nil uses the iPad's default calendar.
    var calendarID: String?

    /// A new event on `day`: at the next full hour if that is today, otherwise at 9 in the morning.
    static func new(on day: LocalDay, now: Date = Date()) -> EditorRequest {
        let calendar = Calendar.current
        let dayStart = day.start(in: .current)
        // Times of day come from the calendar, so a day when the clocks change still gets them right.
        func at(hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: dayStart) ?? dayStart.addingTimeInterval(TimeInterval(hour) * 3600)
        }
        if day == LocalDay(now, in: .current) {
            let hoursIntoDay = (now.timeIntervalSince(dayStart) / 3600).rounded(.up)
            return EditorRequest(event: nil, start: min(dayStart.addingTimeInterval(hoursIntoDay * 3600), at(hour: 23)))
        }
        return EditorRequest(event: nil, start: at(hour: 9))
    }

    /// A new all-day event on `day`, in the given calendar.
    static func allDay(on day: LocalDay, calendarID: String?) -> EditorRequest {
        EditorRequest(event: nil, start: day.start(in: .current), isAllDay: true, calendarID: calendarID)
    }

    static func edit(_ event: EKEvent) -> EditorRequest {
        EditorRequest(event: event, start: event.startDate ?? Date())
    }
}

/// The system's own event editor, so adding an event works exactly as it does in Calendar.
struct EventEditor: UIViewControllerRepresentable {
    let eventStore: EKEventStore
    let request: EditorRequest
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let controller = EKEventEditViewController()
        controller.eventStore = eventStore
        if let event = request.event {
            controller.event = event
        } else {
            let event = EKEvent(eventStore: eventStore)
            event.startDate = request.start
            event.endDate = request.start.addingTimeInterval(3600)
            event.isAllDay = request.isAllDay
            event.calendar = request.calendarID.flatMap { eventStore.calendar(withIdentifier: $0) }
                ?? eventStore.defaultCalendarForNewEvents
            controller.event = event
        }
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            onFinish()
        }
    }
}

extension View {
    /// Presents the system event editor for `request` and reloads every tile afterwards.
    func eventEditor(_ request: Binding<EditorRequest?>, service: CalendarService) -> some View {
        sheet(item: request) { current in
            EventEditor(eventStore: service.eventStore, request: current) {
                request.wrappedValue = nil
                service.changed()
            }
            .ignoresSafeArea()
        }
    }
}

/// Shown in place of events until Aurora may read the iPad's calendars.
struct CalendarAccessView: View {
    let service: CalendarService
    var isCompact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch service.access {
            case .notAsked:
                Text("See everyone's plans here.")
                    .font(isCompact ? .headline : .title2.weight(.bold))
                Text("Aurora shows the calendars already on this \(ThisDevice.name). Add your Google or iCloud account in the \(ThisDevice.name)'s Settings, then connect.")
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
                Button("Connect Calendar") {
                    Task { await service.requestAccess() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            case .writeOnly, .denied:
                Text("Calendar access is off.")
                    .font(isCompact ? .headline : .title2.weight(.bold))
                Text("Allow full access for Aurora in the \(ThisDevice.name)'s Settings to show events here.")
                    .font(.subheadline)
                    .foregroundStyle(.subdued)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            case .granted:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shown on the countdown and meal tiles until the calendar is connected. The calendar
/// tile carries the connect button, so these only point to it while it is on the board.
struct CalendarAccessHint: View {
    @Environment(HubModel.self) private var hub
    let service: CalendarService
    let purpose: String

    var body: some View {
        if hub.settings.enabledModuleIDs.contains("calendar") {
            TileHint(text: "Connect the calendar on the Calendar tile to see \(purpose).")
        } else {
            CalendarAccessView(service: service, isCompact: true)
        }
    }
}

/// A list of the iPad's calendars with a switch beside each.
struct CalendarToggleList: View {
    let calendars: [CalendarInfo]
    let isOn: (CalendarInfo) -> Binding<Bool>
    /// A note shown instead of a switch, for calendars another tile has claimed.
    var note: (CalendarInfo) -> String? = { _ in nil }

    var body: some View {
        ForEach(calendars) { calendar in
            if let note = note(calendar) {
                HStack {
                    label(calendar)
                    Spacer()
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.subdued)
                }
            } else {
                Toggle(isOn: isOn(calendar)) {
                    label(calendar)
                }
            }
        }
    }

    private func label(_ calendar: CalendarInfo) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(calendar.color))
                .frame(width: 14, height: 14)
            VStack(alignment: .leading) {
                Text(calendar.title)
                Text(calendar.account)
                    .font(.footnote)
                    .foregroundStyle(.subdued)
            }
        }
    }
}
