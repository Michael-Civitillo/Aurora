import AuroraCore
import EventKit
import EventKitUI
import Observation
import SwiftUI
import UIKit

/// The family's events, read from the calendars already on this iPad.
///
/// Aurora never talks to Google or iCloud itself. iPadOS syncs those accounts, and
/// EventKit hands the events over, so any calendar the iPad can show works here.
@MainActor
final class CalendarModule: HubModule {
    let id = "calendar"
    let title = "Calendar"
    let symbol = "calendar"
    let tint = PaletteColor.coral

    private let store: CalendarStore

    init(hub: HubModel) {
        store = CalendarStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(CalendarTile(store: store)) }
    func detail() -> AnyView { AnyView(CalendarDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(CalendarSettingsView(store: store)) }
    func start() { store.start() }
    func stop() { store.stop() }
}

/// A calendar on this iPad, such as "Family" in a Google account.
struct CalendarInfo: Identifiable, Hashable {
    let id: String
    let title: String
    /// The account the calendar belongs to, such as "Gmail" or "iCloud".
    let account: String
    let color: RGBColor
}

extension CalendarInfo {
    init(_ calendar: EKCalendar) {
        self.init(
            id: calendar.calendarIdentifier,
            title: calendar.title,
            account: calendar.source?.title ?? "",
            color: RGBColor(cgColor: calendar.cgColor)
        )
    }
}

/// Lists the iPad's calendars for screens outside this module, such as the family editor.
@MainActor
enum CalendarDirectory {
    /// Every calendar on the iPad, or none until the family has granted access.
    static func calendars() -> [CalendarInfo] {
        if DemoMode.isOn { return DemoMode.calendars }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        return EKEventStore().calendars(for: .event)
            .map(CalendarInfo.init)
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }
}

/// Reads events through EventKit and keeps them current.
@MainActor
@Observable
final class CalendarStore {
    enum Access {
        /// The family has not been asked yet.
        case notAsked
        case granted
        /// Aurora may add events but not read them, so it has nothing to show.
        case writeOnly
        case denied
    }

    private(set) var access = Access.notAsked
    private(set) var calendars: [CalendarInfo] = []
    /// Events from a few months around the day in focus.
    private(set) var events: [AgendaEvent] = []

    let eventStore = EKEventStore()
    private unowned let hub: HubModel
    private let loop = RefreshLoop()
    @ObservationIgnored private var changeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var sourceEvents: [String: EKEvent] = [:]
    @ObservationIgnored private var focusDay = LocalDay.today

    init(hub: HubModel) {
        self.hub = hub
        refreshAccess()
    }

    // MARK: Access

    func refreshAccess() {
        guard !hub.isDemo else {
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
        guard !hub.isDemo else { return }
        _ = try? await eventStore.requestFullAccessToEvents()
        refreshAccess()
        reload()
    }

    // MARK: Loading

    func start() {
        guard !hub.isDemo else {
            reload()
            return
        }
        if changeObserver == nil {
            changeObserver = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged,
                object: eventStore,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.reload() }
            }
        }
        // Every five minutes, ask iPadOS to sync its calendar accounts and read the result.
        loop.start(every: 300) { [weak self] in
            guard let self else { return .failed }
            self.refreshAccess()
            if self.access == .granted {
                self.eventStore.refreshSourcesIfNecessary()
            }
            self.reload()
            return .ok
        }
    }

    func stop() {
        loop.stop()
    }

    /// Makes sure the months around `day` are loaded, as the family pages through the calendar.
    func focus(on day: LocalDay) {
        guard day.firstOfMonth != focusDay.firstOfMonth else { return }
        focusDay = day
        reload()
    }

    func reload() {
        if hub.isDemo {
            let hidden = hub.settings.calendar.hiddenCalendarIDs
            calendars = DemoMode.calendars
            events = DemoMode.events(around: .today, family: hub.settings.family).filter { !hidden.contains($0.calendarID) }
            return
        }
        guard access == .granted else {
            calendars = []
            events = []
            sourceEvents = [:]
            return
        }
        let all = eventStore.calendars(for: .event)
        calendars = all
            .map(CalendarInfo.init)
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }

        let hidden = hub.settings.calendar.hiddenCalendarIDs
        let shown = all.filter { !hidden.contains($0.calendarIdentifier) }
        guard !shown.isEmpty else {
            events = []
            sourceEvents = [:]
            return
        }

        // Cover the month in focus with a month either side, and always the weeks around today.
        let today = LocalDay.today
        let first = min(focusDay.firstOfMonth(adding: -1).adding(days: -7), today.adding(days: -7))
        let last = max(focusDay.firstOfMonth(adding: 2).adding(days: 7), today.adding(days: 60))
        let predicate = eventStore.predicateForEvents(
            withStart: first.start(in: .current),
            end: last.start(in: .current),
            calendars: shown
        )

        let family = hub.settings.family
        var lookup: [String: EKEvent] = [:]
        var loaded: [AgendaEvent] = []
        for event in eventStore.events(matching: predicate) {
            guard let start = event.startDate, let end = event.endDate else { continue }
            let id = "\(event.calendarItemIdentifier)|\(Int(start.timeIntervalSince1970))"
            let calendarID = event.calendar?.calendarIdentifier ?? ""
            lookup[id] = event
            loaded.append(AgendaEvent(
                id: id,
                title: event.title ?? "Untitled",
                start: start,
                end: end,
                isAllDay: event.isAllDay,
                calendarID: calendarID,
                calendarName: event.calendar?.title ?? "",
                color: family.owner(ofCalendar: calendarID)?.color.rgb ?? RGBColor(cgColor: event.calendar?.cgColor),
                location: event.location
            ))
        }
        sourceEvents = lookup
        events = loaded
    }

    // MARK: Reading

    func days(from first: LocalDay, count: Int) -> [AgendaDay] {
        Agenda.days(events: events, from: first, count: count, timeZone: .current)
    }

    func member(for event: AgendaEvent) -> FamilyMember? {
        hub.settings.family.owner(ofCalendar: event.calendarID)
    }

    /// The EventKit event behind an agenda entry, for editing.
    func sourceEvent(for event: AgendaEvent) -> EKEvent? {
        sourceEvents[event.id]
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

/// What the event editor should open with.
struct EditorRequest: Identifiable {
    let id = UUID()
    /// The event to change, or nil to create one.
    let event: EKEvent?
    /// When a new event should start.
    let start: Date

    /// A new event on `day`: at the next full hour if that is today, otherwise at 9 in the morning.
    static func new(on day: LocalDay, now: Date = Date()) -> EditorRequest {
        let dayStart = day.start(in: .current)
        if day == LocalDay(now, in: .current) {
            let hoursIntoDay = (now.timeIntervalSince(dayStart) / 3600).rounded(.up)
            return EditorRequest(event: nil, start: dayStart.addingTimeInterval(min(hoursIntoDay, 23) * 3600))
        }
        return EditorRequest(event: nil, start: dayStart.addingTimeInterval(9 * 3600))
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
            event.calendar = eventStore.defaultCalendarForNewEvents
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
