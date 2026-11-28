import Foundation

public enum MealKind: String, Codable, Sendable, CaseIterable {
    case breakfast
    case lunch
    case dinner

    public var label: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        }
    }
}

/// Reads a meal plan out of calendar events, one event per meal.
public enum MealPlan {
    /// The meal an event stands for, judged by its start time: breakfast before 11,
    /// lunch before 3 PM, dinner after. All-day events have no particular meal.
    public static func kind(of event: AgendaEvent, timeZone: TimeZone) -> MealKind? {
        guard !event.isAllDay else { return nil }
        return switch NightSchedule.minuteOfDay(for: event.start, in: timeZone) {
        case ..<(11 * 60): .breakfast
        case ..<(15 * 60): .lunch
        default: .dinner
        }
    }

    /// The meal to feature for a day: a timed dinner if there is one, otherwise an
    /// all-day meal, otherwise the last meal of the day.
    public static func headline(for day: AgendaDay, timeZone: TimeZone) -> AgendaEvent? {
        dinner(for: day, timeZone: timeZone) ?? day.events.last
    }

    /// A day's dinner: a timed dinner if there is one, otherwise an all-day meal. Nil when
    /// the day has only breakfast or lunch planned.
    public static func dinner(for day: AgendaDay, timeZone: TimeZone) -> AgendaEvent? {
        day.events.last(where: { kind(of: $0, timeZone: timeZone) == .dinner })
            ?? day.events.first(where: { $0.isAllDay })
    }
}
