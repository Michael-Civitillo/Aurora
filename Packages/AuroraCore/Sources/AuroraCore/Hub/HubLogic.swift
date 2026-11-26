import Foundation

/// Decides when the hub should dim for the night.
public enum NightSchedule {
    /// Whether `minuteOfDay` falls in the window that runs from `start` to `end`.
    /// The window may wrap past midnight (21:00 to 06:30). Equal bounds mean no window.
    public static func contains(minuteOfDay: Int, start: Int, end: Int) -> Bool {
        if start == end { return false }
        if start < end { return minuteOfDay >= start && minuteOfDay < end }
        return minuteOfDay >= start || minuteOfDay < end
    }

    /// Minutes since midnight at `date` for someone in `timeZone`.
    public static func minuteOfDay(for date: Date, in timeZone: TimeZone) -> Int {
        let localSeconds = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        let secondsIntoDay = localSeconds - (localSeconds / 86_400).rounded(.down) * 86_400
        return Int(secondsIntoDay / 60)
    }

    public static func isNight(at date: Date, in timeZone: TimeZone, settings: HubModeSettings) -> Bool {
        guard settings.dimAtNight else { return false }
        return contains(
            minuteOfDay: minuteOfDay(for: date, in: timeZone),
            start: settings.nightStartMinute,
            end: settings.nightEndMinute
        )
    }
}

/// How much to trust data of a given age.
public enum Freshness: Sendable {
    case fresh
    /// Older than expected. Still shown, with its age.
    case aging
    /// Old enough that it may be wrong.
    case stale

    /// - Parameters:
    ///   - age: Seconds since the data was received.
    ///   - refreshInterval: How often the data is normally refreshed.
    public init(age: TimeInterval, refreshInterval: TimeInterval) {
        if age <= refreshInterval * 2 {
            self = .fresh
        } else if age <= refreshInterval * 6 {
            self = .aging
        } else {
            self = .stale
        }
    }
}

public enum RelativeAge {
    /// "just now", "4 min ago", "2 hr ago", "3 days ago"
    public static func text(from date: Date, to now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<90:
            return "just now"
        case ..<3600:
            return "\(Int(seconds / 60)) min ago"
        case ..<86_400:
            return "\(Int(seconds / 3600)) hr ago"
        default:
            let days = Int(seconds / 86_400)
            return days == 1 ? "1 day ago" : "\(days) days ago"
        }
    }
}

public enum Greeting {
    /// A greeting for the hour of the day, 0 to 23.
    public static func text(hour: Int) -> String {
        switch hour {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        case 17..<22: "Good evening"
        default: "Good night"
        }
    }
}

/// Arranges home-board tiles into columns.
public enum BoardLayout {
    /// Splits `items` into at most `columnCount` columns, in order, left to right.
    ///
    /// When the tiles do not divide evenly, the later columns take the extra ones, so
    /// the first tile (usually the calendar) gets the most height. Three tiles in two
    /// columns become one tile on the left and two stacked on the right.
    public static func columns<Item>(for items: [Item], columnCount: Int) -> [[Item]] {
        guard !items.isEmpty else { return [] }
        let count = min(max(columnCount, 1), items.count)
        let base = items.count / count
        let extra = items.count % count
        var columns: [[Item]] = []
        var start = 0
        for index in 0..<count {
            let size = base + (index >= count - extra ? 1 : 0)
            columns.append(Array(items[start..<start + size]))
            start += size
        }
        return columns
    }
}

/// Paces repeated attempts after failures: 15 seconds, then doubling, capped at ten minutes.
public enum RetryDelay {
    public static func seconds(afterFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return min(15 * pow(2, Double(min(failures, 10) - 1)), 600)
    }
}
