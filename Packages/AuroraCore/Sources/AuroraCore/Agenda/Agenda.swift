import Foundation

/// A calendar event, independent of where it came from.
///
/// The app fills these from EventKit; tests and previews build them by hand.
public struct AgendaEvent: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarID: String
    public var calendarName: String
    public var color: RGBColor
    public var location: String?

    public init(
        id: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        calendarID: String,
        calendarName: String = "",
        color: RGBColor = PaletteColor.sky.rgb,
        location: String? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = max(start, end)
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.calendarName = calendarName
        self.color = color
        self.location = location
    }
}

/// How an event falls on one of the days it touches.
public enum EventDayPart: Hashable, Sendable {
    /// The event starts and ends on this day.
    case whole
    /// The event starts on this day and ends on a later one.
    case starts
    /// The event started on an earlier day and ends on this one.
    case ends
    /// The event runs through the whole of this day.
    case continues
}

/// One day and the events that touch it.
public struct AgendaDay: Identifiable, Hashable, Sendable {
    public var day: LocalDay
    public var events: [AgendaEvent]

    public var id: LocalDay { day }

    public init(day: LocalDay, events: [AgendaEvent]) {
        self.day = day
        self.events = events
    }
}

/// Pure functions that arrange events for the calendar tile and screens.
public enum Agenda {
    /// `count` consecutive days starting at `firstDay`, each with its events.
    ///
    /// An event that spans several days appears on every one of them. Within a day,
    /// all-day events come first, then timed events in start order.
    public static func days(
        events: [AgendaEvent],
        from firstDay: LocalDay,
        count: Int,
        timeZone: TimeZone
    ) -> [AgendaDay] {
        guard count > 0 else { return [] }
        let lastDay = firstDay.adding(days: count - 1)
        var buckets: [LocalDay: [AgendaEvent]] = [:]
        for event in events {
            let span = daySpan(of: event, timeZone: timeZone)
            guard span.last >= firstDay, span.first <= lastDay else { continue }
            var day = max(span.first, firstDay)
            let stop = min(span.last, lastDay)
            while day <= stop {
                buckets[day, default: []].append(event)
                day = day.adding(days: 1)
            }
        }
        return (0..<count).map { offset in
            let day = firstDay.adding(days: offset)
            return AgendaDay(day: day, events: (buckets[day] ?? []).sorted(by: precedes))
        }
    }

    /// The first and last day an event touches.
    ///
    /// An event that ends exactly at midnight does not count toward the following day.
    public static func daySpan(of event: AgendaEvent, timeZone: TimeZone) -> (first: LocalDay, last: LocalDay) {
        let first = LocalDay(event.start, in: timeZone)
        let lastInstant = max(event.start, event.end.addingTimeInterval(-1))
        return (first, max(first, LocalDay(lastInstant, in: timeZone)))
    }

    /// How an event falls on `day`, one of the days it touches, for the time shown beside it.
    public static func part(of event: AgendaEvent, on day: LocalDay, timeZone: TimeZone) -> EventDayPart {
        let span = daySpan(of: event, timeZone: timeZone)
        if span.first == span.last { return .whole }
        if day <= span.first { return .starts }
        // An event that ends at midnight fills its last day.
        if day >= span.last, event.end < day.adding(days: 1).start(in: timeZone) { return .ends }
        return .continues
    }

    /// The timed event in progress at `now`, or else the next one to start.
    public static func nextUp(in events: [AgendaEvent], after now: Date) -> AgendaEvent? {
        events
            .filter { !$0.isAllDay && $0.end > now }
            .min { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    private static func precedes(_ lhs: AgendaEvent, _ rhs: AgendaEvent) -> Bool {
        if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        if lhs.title != rhs.title { return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending }
        return lhs.id < rhs.id
    }
}

/// The weeks shown on a month page, padded with days from the neighbouring months.
public struct MonthGrid: Hashable, Sendable {
    /// The first day of the month on display.
    public let month: LocalDay
    /// Rows of seven days.
    public let weeks: [[LocalDay]]

    /// - Parameters:
    ///   - day: Any day in the month to show.
    ///   - firstWeekday: 1 for weeks starting Sunday, 2 for Monday, as `Calendar.firstWeekday` reports.
    public init(containing day: LocalDay, firstWeekday: Int = 1) {
        let first = day.firstOfMonth
        let leading = (first.weekday - firstWeekday + 7) % 7
        let cellCount = Int((Double(leading + first.daysInMonth) / 7).rounded(.up)) * 7
        let start = first.adding(days: -leading)
        self.month = first
        self.weeks = stride(from: 0, to: cellCount, by: 7).map { weekStart in
            (0..<7).map { start.adding(days: weekStart + $0) }
        }
    }

    public func isInMonth(_ day: LocalDay) -> Bool {
        day.year == month.year && day.month == month.month
    }

    public var firstDay: LocalDay { weeks.first?.first ?? month }

    public var dayCount: Int { weeks.count * 7 }

    /// The first day of the week that contains `day`.
    public static func startOfWeek(containing day: LocalDay, firstWeekday: Int = 1) -> LocalDay {
        day.adding(days: -((day.weekday - firstWeekday + 7) % 7))
    }

    /// Weekday numbers in display order, starting from `firstWeekday`.
    public static func weekdayOrder(firstWeekday: Int = 1) -> [Int] {
        (0..<7).map { (firstWeekday - 1 + $0) % 7 + 1 }
    }
}
