import Foundation

/// One person's events for a day, for the calendar's family view.
public struct FamilyColumn: Identifiable, Hashable, Sendable {
    /// Nil for the column of events from calendars nobody in the family owns, such as a
    /// shared family calendar.
    public var member: FamilyMember?
    public var allDay: [AgendaEvent]
    public var timed: [AgendaEvent]

    public init(member: FamilyMember?, allDay: [AgendaEvent] = [], timed: [AgendaEvent] = []) {
        self.member = member
        self.allDay = allDay
        self.timed = timed
    }

    public var id: String {
        member.map { $0.id.uuidString } ?? "everyone"
    }

    public var isEmpty: Bool {
        allDay.isEmpty && timed.isEmpty
    }
}

/// Whose events the calendar screen shows.
public enum CalendarFilter: Hashable, Sendable {
    /// Everyone's.
    case all
    /// Only events from the calendars linked to one person.
    case member(UUID)
    /// Only events from calendars nobody owns, such as a shared family calendar.
    case shared
}

extension Array where Element == AgendaEvent {
    /// The events a filter lets through. An event belongs to the first person in the
    /// family who has its calendar, as it does everywhere else.
    public func showing(_ who: CalendarFilter, family: [FamilyMember]) -> [AgendaEvent] {
        if who == .all { return self }
        var owners: [String: UUID] = [:]
        for member in family {
            for id in member.calendarIDs where owners[id] == nil {
                owners[id] = member.id
            }
        }
        switch who {
        case .all:
            return self
        case .member(let id):
            return filter { owners[$0.calendarID] == id }
        case .shared:
            return filter { owners[$0.calendarID] == nil }
        }
    }
}

/// A timed event placed on the day grid: where it starts and ends, and its lane when it
/// overlaps others in the same column.
public struct PlacedEvent: Identifiable, Hashable, Sendable {
    public var event: AgendaEvent
    /// Hours after midnight, clipped to the day: 9.5 is 9:30 AM.
    public var startHour: Double
    public var endHour: Double
    /// Overlapping events share the column's width: this one is lane `lane` of `laneCount`.
    public var lane: Int
    public var laneCount: Int

    public init(event: AgendaEvent, startHour: Double, endHour: Double, lane: Int = 0, laneCount: Int = 1) {
        self.event = event
        self.startHour = startHour
        self.endHour = endHour
        self.lane = lane
        self.laneCount = laneCount
    }

    public var id: String {
        event.id
    }
}

/// Arranges a day for the family view: a column per person, so it is clear from across
/// the room who is where.
public enum FamilyDay {
    /// The hours the grid shows when the day's events fit inside them.
    public static let usualHours = 7..<21

    /// One column per family member, in the family's order. Events from calendars nobody
    /// owns get a column of their own, first, on days they have any.
    public static func columns(for day: AgendaDay, family: [FamilyMember]) -> [FamilyColumn] {
        var everyone = FamilyColumn(member: nil)
        var columns = family.map { FamilyColumn(member: $0) }
        for event in day.events {
            if let index = family.firstIndex(where: { $0.calendarIDs.contains(event.calendarID) }) {
                if event.isAllDay {
                    columns[index].allDay.append(event)
                } else {
                    columns[index].timed.append(event)
                }
            } else if event.isAllDay {
                everyone.allDay.append(event)
            } else {
                everyone.timed.append(event)
            }
        }
        return (everyone.isEmpty ? [] : [everyone]) + columns
    }

    /// The columns for a day when the calendar shows one person, or only the calendars
    /// nobody owns. That column is there even on a day with nothing in it, so the day
    /// reads as free rather than as missing. A person no longer in the family has no column.
    public static func columns(for day: AgendaDay, family: [FamilyMember], showing who: CalendarFilter) -> [FamilyColumn] {
        let all = columns(for: day, family: family)
        switch who {
        case .all:
            return all
        case .member(let id):
            return all.filter { $0.member?.id == id }
        case .shared:
            return [all.first { $0.member == nil } ?? FamilyColumn(member: nil)]
        }
    }

    /// Places a column's timed events on `day`'s grid. Events that overlap sit side by
    /// side, each in the first lane that is free when it starts.
    public static func place(_ events: [AgendaEvent], on day: LocalDay, timeZone: TimeZone) -> [PlacedEvent] {
        let dayStart = day.start(in: timeZone)
        let nextDay = day.adding(days: 1).start(in: timeZone)
        // Wall-clock hours, so a 3 PM event sits at 3 PM even on the day the clocks change.
        func hour(_ date: Date) -> Double {
            Double(NightSchedule.minuteOfDay(for: date, in: timeZone)) / 60
        }
        var placed = events
            // An event with no length at midnight belongs to this day, as Agenda.daySpan says.
            .filter { !$0.isAllDay && $0.start < nextDay && ($0.end > dayStart || $0.start >= dayStart) }
            .sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
            .map { event in
                let start = event.start <= dayStart ? 0 : hour(event.start)
                let end = event.end >= nextDay ? 24 : hour(event.end)
                // An event with no length still gets a quarter of an hour, so it can be seen.
                return PlacedEvent(event: event, startHour: start, endHour: min(24, max(end, start + 0.25)))
            }

        var groupStart = 0
        var groupEnd = -Double.infinity
        var laneEnds: [Double] = []
        for index in placed.indices {
            if placed[index].startHour >= groupEnd {
                // Nothing still running overlaps this event, so the group before it is complete.
                for finished in groupStart..<index {
                    placed[finished].laneCount = laneEnds.count
                }
                groupStart = index
                laneEnds = []
            }
            if let free = laneEnds.firstIndex(where: { $0 <= placed[index].startHour }) {
                placed[index].lane = free
                laneEnds[free] = placed[index].endHour
            } else {
                placed[index].lane = laneEnds.count
                laneEnds.append(placed[index].endHour)
            }
            groupEnd = max(groupEnd, placed[index].endHour)
        }
        for finished in groupStart..<placed.count {
            placed[finished].laneCount = max(laneEnds.count, 1)
        }
        return placed
    }

    /// The hours the grid covers: `usualHours`, stretched to fit any earlier or later event.
    public static func hourRange(for placed: [PlacedEvent]) -> Range<Int> {
        let first = placed.map { Int($0.startHour.rounded(.down)) }.min() ?? usualHours.lowerBound
        let last = placed.map { Int($0.endHour.rounded(.up)) }.max() ?? usualHours.upperBound
        return min(first, usualHours.lowerBound)..<max(last, usualHours.upperBound)
    }
}
