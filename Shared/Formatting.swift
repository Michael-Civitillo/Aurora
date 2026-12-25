import UIKit
import AuroraCore
import Foundation

/// Clock times, formatted the way the family chose in Settings.
enum ClockText {
    /// "3:42 PM" or "15:42"
    static func time(_ date: Date, style: TimeStyle, in timeZone: TimeZone = .current) -> String {
        date.formatted(base(style: style, timeZone: timeZone).hour().minute())
    }

    /// "3 PM" or "15"
    static func hour(_ date: Date, style: TimeStyle, in timeZone: TimeZone = .current) -> String {
        date.formatted(base(style: style, timeZone: timeZone).hour())
    }

    /// A fixed locale pins the clock to 12 or 24 hours; otherwise the iPad's own setting applies.
    private static func base(style: TimeStyle, timeZone: TimeZone) -> Date.FormatStyle {
        switch style {
        case .system: Date.FormatStyle(timeZone: timeZone)
        case .twelveHour: Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: timeZone)
        case .twentyFourHour: Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: timeZone)
        }
    }
}

/// Names for calendar days.
enum DayText {
    /// "Today", "Tomorrow", or the weekday.
    static func title(for day: LocalDay, today: LocalDay) -> String {
        switch today.days(until: day) {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: weekday(day)
        }
    }

    /// "Thursday" or "Thu"
    static func weekday(_ day: LocalDay, abbreviated: Bool = false) -> String {
        format(day, style.weekday(abbreviated ? .abbreviated : .wide))
    }

    /// "Nov 26"
    static func monthDay(_ day: LocalDay) -> String {
        format(day, style.month(.abbreviated).day())
    }

    /// "Thursday, November 26"
    static func long(_ day: LocalDay) -> String {
        format(day, style.weekday(.wide).month(.wide).day())
    }

    /// "Thursday, November 26 to Nov 29", or the day by itself when it is only the one. Where
    /// it wraps, "November 26" and "to Nov 29" each stay together.
    static func span(from first: LocalDay, to last: LocalDay) -> String {
        var start = long(first)
        if let space = start.lastIndex(of: " ") {
            start.replaceSubrange(space...space, with: noBreak)
        }
        guard last > first else { return start }
        return "\(start) " + "to \(monthDay(last))".replacingOccurrences(of: " ", with: noBreak)
    }

    /// A space that lines don't break at.
    private static let noBreak = "\u{00A0}"

    /// "November 2026"
    static func monthYear(_ day: LocalDay) -> String {
        format(day, style.month(.wide).year())
    }

    // A LocalDay has no time zone, so it is formatted as midnight GMT, in GMT.
    private static var style: Date.FormatStyle {
        Date.FormatStyle(timeZone: .gmt)
    }

    private static func format(_ day: LocalDay, _ style: Date.FormatStyle) -> String {
        day.start(in: .gmt).formatted(style)
    }
}

extension LocalDay {
    /// Today on this iPad.
    static var today: LocalDay {
        LocalDay(Date(), in: .current)
    }
}

/// The kind of device Aurora is on, for text that names it: "this iPad", "this iPhone".
@MainActor
enum ThisDevice {
    static var name: String {
        UIDevice.current.userInterfaceIdiom == .phone ? "iPhone" : "iPad"
    }
}
