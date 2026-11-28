import Foundation

/// Something the family is looking forward to, taken from an event in a countdown calendar.
public struct Countdown: Identifiable, Hashable, Sendable {
    public let id: String
    /// The event title without its leading emoji.
    public var title: String
    /// The emoji the event title started with, if any.
    public var emoji: String?
    public var firstDay: LocalDay
    public var lastDay: LocalDay
    public var color: RGBColor

    public init(
        id: String,
        title: String,
        emoji: String? = nil,
        firstDay: LocalDay,
        lastDay: LocalDay? = nil,
        color: RGBColor = PaletteColor.sunshine.rgb
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.firstDay = firstDay
        self.lastDay = max(firstDay, lastDay ?? firstDay)
        self.color = color
    }

    /// How many days it lasts, at least one.
    public var length: Int {
        firstDay.days(until: lastDay) + 1
    }
}

/// Whether countdowns count days or, for younger children, sleeps.
public enum CountdownUnit: String, Codable, Sendable, CaseIterable {
    case sleeps
    case days
}

/// Where a countdown stands on a given day.
public enum CountdownStatus: Hashable, Sendable {
    case upcoming(days: Int)
    case happening(day: Int, of: Int)
    case over
}

/// What a tile shows: a big value and a small label beside it, such as "12" and "sleeps".
public struct CountdownPhrase: Hashable, Sendable {
    public var value: String
    public var label: String

    public init(value: String, label: String) {
        self.value = value
        self.label = label
    }
}

public enum Countdowns {
    /// Turns calendar events into countdowns. Every event in a countdown calendar counts.
    /// A timed event that runs less than three hours into its last day, such as a party
    /// that ends at 1 AM, ends the day before.
    public static func make(from events: [AgendaEvent], timeZone: TimeZone) -> [Countdown] {
        events.map { event in
            let span = Agenda.daySpan(of: event, timeZone: timeZone)
            let parts = EmojiTitle.split(event.title)
            let isShortTail = !event.isAllDay && span.last > span.first
                && event.end.timeIntervalSince(span.last.start(in: timeZone)) < 3 * 3600
            return Countdown(
                id: event.id,
                title: parts.title,
                emoji: parts.emoji,
                firstDay: span.first,
                lastDay: isShortTail ? span.last.adding(days: -1) : span.last,
                color: event.color
            )
        }
    }

    public static func status(of countdown: Countdown, on today: LocalDay) -> CountdownStatus {
        if today < countdown.firstDay {
            return .upcoming(days: today.days(until: countdown.firstDay))
        }
        if today <= countdown.lastDay {
            return .happening(day: countdown.firstDay.days(until: today) + 1, of: countdown.length)
        }
        return .over
    }

    /// Countdowns that have not finished and start within `days`, soonest first. A
    /// repeating event, such as a yearly birthday, shows only its next time.
    public static func upcoming(_ countdowns: [Countdown], on today: LocalDay, within days: Int = 366) -> [Countdown] {
        var seenSeries = Set<Substring>()
        return countdowns
            .filter { $0.lastDay >= today && today.days(until: $0.firstDay) <= days }
            .sorted { ($0.firstDay, $0.title.lowercased(), $0.id) < ($1.firstDay, $1.title.lowercased(), $1.id) }
            .filter { seenSeries.insert(series(of: $0)).inserted }
    }

    /// The event a countdown comes from. The occurrences of a repeating event have ids
    /// such as "event|start", which share the part before the last "|".
    private static func series(of countdown: Countdown) -> Substring {
        guard let bar = countdown.id.lastIndex(of: "|") else { return Substring(countdown.id) }
        return countdown.id[..<bar]
    }

    public static func phrase(for status: CountdownStatus, unit: CountdownUnit) -> CountdownPhrase {
        switch status {
        case .upcoming(let days):
            let word = switch unit {
            case .sleeps: days == 1 ? "sleep" : "sleeps"
            case .days: days == 1 ? "day" : "days"
            }
            return CountdownPhrase(value: String(days), label: word)
        case .happening(let day, let total):
            return total == 1
                ? CountdownPhrase(value: "Today!", label: "")
                : CountdownPhrase(value: "Day \(day)", label: "of \(total)")
        case .over:
            return CountdownPhrase(value: "Done", label: "")
        }
    }

    /// A sentence for Siri and the photo frame, such as "12 sleeps until Epic Universe".
    public static func sentence(for countdown: Countdown, on today: LocalDay, unit: CountdownUnit) -> String {
        switch status(of: countdown, on: today) {
        case .upcoming(let days):
            let phrase = phrase(for: .upcoming(days: days), unit: unit)
            return "\(phrase.value) \(phrase.label) until \(countdown.title)"
        case .happening(let day, let total):
            return total == 1 ? "\(countdown.title) is today!" : "\(countdown.title): day \(day) of \(total)"
        case .over:
            return "\(countdown.title) is over"
        }
    }
}

/// Splits a leading emoji off a title, so "🎢 Epic Universe" can show its picture apart from its name.
public enum EmojiTitle {
    public static func split(_ text: String) -> (emoji: String?, title: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, first.isPictograph else { return (nil, trimmed) }
        let rest = trimmed.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        // A title that is only an emoji keeps it as the title.
        return rest.isEmpty ? (nil, trimmed) : (String(first), rest)
    }
}

extension Character {
    /// True for characters drawn as emoji pictures, such as 🎢 or ❤️, but not for plain digits or symbols.
    var isPictograph: Bool {
        guard let scalar = unicodeScalars.first else { return false }
        if scalar.properties.isEmojiPresentation { return true }
        return scalar.properties.isEmoji && unicodeScalars.count > 1
    }
}
