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
        columns(for: items, weights: Array(repeating: 1, count: items.count), columnCount: columnCount)
    }

    /// Splits `items` into columns, in order, keeping the heaviest column as light as
    /// possible. A tile's weight is how much height it wants: a calendar wants more than
    /// a countdown. Between equally good splits, the one with lighter columns on the
    /// left wins, so the first tile gets the most room.
    public static func columns<Item>(for items: [Item], weights: [Double], columnCount: Int) -> [[Item]] {
        guard !items.isEmpty else { return [] }
        let weights = items.indices.map { $0 < weights.count ? max(weights[$0], 0.01) : 1 }
        let count = min(max(columnCount, 1), items.count)

        var best: (sizes: [Int], totals: [Double])?
        func consider(_ sizes: [Int]) {
            var totals: [Double] = []
            var start = 0
            for size in sizes {
                totals.append(weights[start..<start + size].reduce(0, +))
                start += size
            }
            guard let current = best else {
                best = (sizes, totals)
                return
            }
            if isBetter(totals, than: current.totals) {
                best = (sizes, totals)
            }
        }
        // Every way to cut the items into `count` non-empty runs.
        func split(remaining: Int, columns: Int, sizes: [Int]) {
            if columns == 1 {
                consider(sizes + [remaining])
                return
            }
            for size in 1...(remaining - columns + 1) {
                split(remaining: remaining - size, columns: columns - 1, sizes: sizes + [size])
            }
        }
        split(remaining: items.count, columns: count, sizes: [])

        var result: [[Item]] = []
        var start = 0
        for size in best?.sizes ?? [items.count] {
            result.append(Array(items[start..<start + size]))
            start += size
        }
        return result
    }

    private static func isBetter(_ candidate: [Double], than current: [Double]) -> Bool {
        let tolerance = 1e-9
        let candidateMax = candidate.max() ?? 0, currentMax = current.max() ?? 0
        if abs(candidateMax - currentMax) > tolerance {
            return candidateMax < currentMax
        }
        for (lhs, rhs) in zip(candidate, current) where abs(lhs - rhs) > tolerance {
            return lhs < rhs
        }
        return false
    }
}

/// What the hub shows once nobody has touched it for a while.
public enum IdleScreen: String, Sendable {
    /// The board itself.
    case none
    /// The photo frame, with the clock and weather on top.
    case photos
    /// A dim clock that drifts around the screen at night.
    case nightClock
}

public enum IdleSchedule {
    /// How long a keyboard on screen holds off the idle countdown after the last touch or key:
    /// five minutes, for someone who stops to think. After that, nobody is typing.
    public static let typingPause: TimeInterval = 300

    /// How long nobody has been at the screen.
    public static func idleSeconds(since lastTouch: Date, isKeyboardVisible: Bool, now: Date) -> TimeInterval {
        let quiet = now.timeIntervalSince(lastTouch)
        return isKeyboardVisible ? max(0, quiet - typingPause) : quiet
    }

    public static func screen(idleSeconds: TimeInterval, isNight: Bool, settings: PhotoFrameSettings) -> IdleScreen {
        guard settings.isEnabled, idleSeconds >= TimeInterval(settings.startAfterMinutes * 60) else { return .none }
        return isNight ? .nightClock : .photos
    }
}

/// Moves things that stay on screen for hours, so no part of the display shows the
/// same image all night. That matters most on OLED iPads, which can burn in.
public enum Drift {
    /// A position from 0 to 1 on each axis that holds steady for `seconds`, then jumps
    /// somewhere else. The same moment always gives the same position.
    public static func position(at date: Date, every seconds: TimeInterval) -> (x: Double, y: Double) {
        let step = max(seconds, 1)
        let bucket = UInt64(max(0, (date.timeIntervalSince1970 / step).rounded(.down)))
        func scramble(_ value: UInt64) -> Double {
            var z = value &+ 0x9E37_79B9_7F4A_7C15
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z % 10_000) / 9_999
        }
        return (scramble(bucket &* 2), scramble(bucket &* 2 &+ 1))
    }
}

/// Paces repeated attempts after failures: 15 seconds, then doubling, capped at ten minutes.
public enum RetryDelay {
    public static func seconds(afterFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return 0 }
        return min(15 * pow(2, Double(min(failures, 10) - 1)), 600)
    }
}

/// When something that rarely changes, such as a resort's hours, was last asked for, and
/// whether it came, which says when to ask again. A failure is tried again after a pause that
/// grows each time, rather than whenever the board refreshes.
public struct RefreshPace: Hashable, Sendable {
    private var askedAt: Date?
    private var failures = 0

    /// Never asked for.
    public init() {}

    public mutating func answered(at now: Date) {
        askedAt = now
        failures = 0
    }

    public mutating func failed(at now: Date) {
        askedAt = now
        failures += 1
    }

    /// - Parameter interval: How long an answer is good for.
    public func isDue(at now: Date, every interval: TimeInterval) -> Bool {
        guard let askedAt else { return true }
        let wait = failures == 0 ? interval : min(RetryDelay.seconds(afterFailures: failures), interval)
        // A time still to come, as when the clock was moved back, puts nothing off for good.
        return !(0..<wait).contains(now.timeIntervalSince(askedAt))
    }
}

// MARK: Notices

/// How the notices across the top of the home board, such as a storm warning and tonight's
/// pick, share their rows.
public enum NoticeRows {
    /// The notices in each row, by their place in the list, most urgent first.
    ///
    /// On an iPad on its side every row of notices is height the tiles do without, so two
    /// share a row there. When they don't divide evenly the first row holds the odd ones,
    /// which gives the most urgent notice the most room.
    public static func rows(count: Int, perRow: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let perRow = max(perRow, 1)
        let odd = count % perRow
        var rows: [Range<Int>] = odd == 0 ? [] : [0..<odd]
        for start in stride(from: odd, to: count, by: perRow) {
            rows.append(start..<(start + perRow))
        }
        return rows
    }
}
