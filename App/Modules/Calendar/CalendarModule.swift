import AuroraCore
import EventKit
import Observation
import SwiftUI

/// The family's events, read from the calendars already on this iPad.
@MainActor
final class CalendarModule: HubModule {
    let id = "calendar"
    let title = "Calendar"
    let symbol = "calendar"
    let tint = PaletteColor.coral
    let boardWeight = 2.0
    /// The screen's title bar holds the choice of family, week, month or agenda.
    let hasTitleBarControls = true

    let store: CalendarStore

    init(hub: HubModel) {
        store = CalendarStore(hub: hub)
    }

    func tile() -> AnyView { AnyView(CalendarTile(store: store)) }
    func detail() -> AnyView { AnyView(CalendarDetailView(store: store)) }
    func settingsPane() -> AnyView? { AnyView(CalendarSettingsView(store: store)) }
    func start() { store.reload() }
    /// Asks for a sync of the calendar accounts too, which reloads every tile that shows events.
    func refresh() async { await store.service.refreshNow() }
}

/// The events the calendar tile and screen show.
@MainActor
@Observable
final class CalendarStore {
    /// Events from a few months around the day in focus.
    private(set) var events: [AgendaEvent] = []

    private unowned let hub: HubModel
    @ObservationIgnored private var sources: [String: EKEvent] = [:]
    /// A day in the month the calendar screen shows, while it is open. Nil follows today.
    @ObservationIgnored private var focusDay: LocalDay?

    init(hub: HubModel) {
        self.hub = hub
        hub.calendarService.onChange(module: "calendar") { [weak self] in self?.reload() }
    }

    var service: CalendarService {
        hub.calendarService
    }

    /// Calendars that feed the meals and countdown tiles. Their events stay off the
    /// calendar, so a dinner plan does not show up twice.
    var dedicatedCalendarIDs: [String: String] {
        var claimed: [String: String] = [:]
        for id in hub.settings.countdowns.calendarIDs {
            claimed[id] = "Used for Countdowns"
        }
        if let meals = hub.settings.meals.calendarID {
            claimed[meals] = "Used for Meals"
        }
        return claimed
    }

    /// Makes sure the months around `day` are loaded, as the family pages through the calendar.
    func focus(on day: LocalDay) {
        guard day.firstOfMonth != focusDay?.firstOfMonth else { return }
        focusDay = day
        reload()
    }

    /// Lets the loaded months follow today again, once the calendar screen closes. The next
    /// reload drops the months that were paged to.
    func clearFocus() {
        focusDay = nil
    }

    func reload() {
        let hidden = hub.settings.calendar.hiddenCalendarIDs.union(dedicatedCalendarIDs.keys)
        let shown = Set(service.calendars.map(\.id)).subtracting(hidden)

        // Cover the month in focus with a month either side, and always the weeks around today.
        let today = LocalDay.today
        let focused = focusDay ?? today
        let first = min(focused.firstOfMonth(adding: -1).adding(days: -7), today.adding(days: -7))
        let last = max(focused.firstOfMonth(adding: 2).adding(days: 7), today.adding(days: 60))
        let loaded = service.events(from: first, to: last, calendarIDs: shown, family: hub.settings.family)
        sources = loaded.sources
        events = loaded.events
    }

    /// `count` days from `first` with their events: everyone's, or only one person's.
    func days(from first: LocalDay, count: Int, showing who: CalendarFilter = .all) -> [AgendaDay] {
        Agenda.days(events: events.showing(who, family: hub.settings.family), from: first, count: count, timeZone: .current)
    }

    func member(for event: AgendaEvent) -> FamilyMember? {
        hub.settings.family.owner(ofCalendar: event.calendarID)
    }

    /// The EventKit event behind an agenda entry, for editing.
    func sourceEvent(for event: AgendaEvent) -> EKEvent? {
        sources[event.id]
    }
}
