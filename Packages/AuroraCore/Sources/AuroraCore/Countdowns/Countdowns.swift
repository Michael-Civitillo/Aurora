import Foundation

/// Something the family is looking forward to: an event in a countdown calendar, an
/// event picked from any calendar, or a countdown made in Aurora.
public struct Countdown: Identifiable, Hashable, Sendable {
    public let id: String
    /// The event title without its leading emoji.
    public var title: String
    /// The emoji the event title started with, if any.
    public var emoji: String?
    public var firstDay: LocalDay
    public var lastDay: LocalDay
    public var color: RGBColor
    /// Where it comes from, which decides how the family changes it.
    public var origin: CountdownOrigin

    public init(
        id: String,
        title: String,
        emoji: String? = nil,
        firstDay: LocalDay,
        lastDay: LocalDay? = nil,
        color: RGBColor = PaletteColor.sunshine.rgb,
        origin: CountdownOrigin = .countdownCalendar
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.firstDay = firstDay
        self.lastDay = max(firstDay, lastDay ?? firstDay)
        self.color = color
        self.origin = origin
    }

    /// How many days it lasts, at least one.
    public var length: Int {
        firstDay.days(until: lastDay) + 1
    }
}

/// Where a countdown comes from.
public enum CountdownOrigin: Hashable, Sendable {
    /// An event in one of the countdown calendars, where every event counts.
    case countdownCalendar
    /// An event picked from any of the device's calendars. Holds the calendar's
    /// identifier for the event, as kept in `CountdownSettings.pickedEventIDs`.
    case pickedEvent(String)
    /// A countdown made in Aurora, with no calendar behind it. Holds its id in
    /// `CountdownSettings.localCountdowns`.
    case local(UUID)

    /// The identifier of a picked event, or nil for a countdown from anywhere else.
    public var pickedEventID: String? {
        if case .pickedEvent(let id) = self { id } else { nil }
    }

    /// The id of a countdown made in Aurora, or nil for one from the calendar.
    public var localID: UUID? {
        if case .local(let id) = self { id } else { nil }
    }

    /// Breaks ties when the same event comes from two places: a countdown calendar's
    /// copy is kept over a picked one.
    fileprivate var rank: Int {
        switch self {
        case .countdownCalendar: 0
        case .pickedEvent: 1
        case .local: 2
        }
    }
}

/// A countdown made in Aurora rather than read from a calendar. It is saved with the
/// settings on this device, so it needs no calendar account and no calendar access.
public struct LocalCountdown: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var title: String
    /// The picture shown beside it, such as 🎂.
    public var emoji: String?
    public var firstDay: LocalDay
    /// The last day of something that lasts several days, such as a trip. The same as
    /// `firstDay` for a single day.
    public var lastDay: LocalDay
    /// Comes round again every year, as a birthday does.
    public var repeatsYearly: Bool
    public var color: PaletteColor

    public init(
        id: UUID = UUID(),
        title: String,
        emoji: String? = nil,
        firstDay: LocalDay,
        lastDay: LocalDay? = nil,
        repeatsYearly: Bool = false,
        color: PaletteColor = .sunshine
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.firstDay = firstDay
        self.lastDay = max(firstDay, lastDay ?? firstDay)
        self.repeatsYearly = repeatsYearly
        self.color = color
    }

    enum CodingKeys: String, CodingKey {
        case id, title, emoji, firstDay, lastDay, repeatsYearly, color
    }

    /// Only the first day is required: without it there is nothing to count down to.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let firstDay = try container.decode(LocalDay.self, forKey: .firstDay)
        self.init(
            id: container.value(.id, default: UUID()),
            title: container.value(.title, default: ""),
            emoji: container.value(.emoji, default: nil),
            firstDay: firstDay,
            lastDay: container.value(.lastDay, default: nil),
            repeatsYearly: container.value(.repeatsYearly, default: false),
            color: container.value(.color, default: .sunshine)
        )
    }

    /// How many days it lasts, at least one.
    public var length: Int {
        firstDay.days(until: lastDay) + 1
    }

    /// The days it covers the next time it comes round, counting one still under way on
    /// `today`. A one-off countdown keeps the days it was made with. A yearly one keeps
    /// its month and day, and one made for February 29 falls on February 28 in other years.
    public func nextTime(from today: LocalDay) -> (first: LocalDay, last: LocalDay) {
        guard repeatsYearly else { return (firstDay, lastDay) }
        let extraDays = firstDay.days(until: lastDay)
        // A year back catches a time that began last year and is still under way, such
        // as a trip over New Year. A yearly countdown never comes before its first time.
        var year = max(firstDay.year, today.year - 1)
        while true {
            let monthStart = LocalDay(year: year, month: firstDay.month, day: 1)
            let first = LocalDay(year: year, month: firstDay.month, day: min(firstDay.day, monthStart.daysInMonth))
            let last = first.adding(days: extraDays)
            if last >= today { return (first, last) }
            year += 1
        }
    }

    /// True once a one-off countdown's last day has passed. A yearly one never finishes.
    public func isFinished(on today: LocalDay) -> Bool {
        !repeatsYearly && lastDay < today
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
    /// Turns calendar events into countdowns. Every event in a countdown calendar counts,
    /// as does every event the family picked; `origin` says which each one is.
    /// A timed event that runs less than three hours into its last day, such as a party
    /// that ends at 1 AM, ends the day before.
    public static func make(
        from events: [AgendaEvent],
        timeZone: TimeZone,
        origin: (AgendaEvent) -> CountdownOrigin = { _ in .countdownCalendar }
    ) -> [Countdown] {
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
                color: event.color,
                origin: origin(event)
            )
        }
    }

    /// Turns countdowns made in Aurora into countdowns, each at the next time it comes
    /// round. A title that starts with an emoji gets it as its picture, as an event's does.
    public static func make(from local: [LocalCountdown], on today: LocalDay) -> [Countdown] {
        local.map { item in
            let days = item.nextTime(from: today)
            let emoji = item.emoji.flatMap { $0.isEmpty ? nil : $0 }
            let parts = emoji == nil ? EmojiTitle.split(item.title) : (emoji: emoji, title: item.title)
            return Countdown(
                id: "local-\(item.id.uuidString)",
                title: parts.title,
                emoji: parts.emoji,
                firstDay: days.first,
                lastDay: days.last,
                color: item.color.rgb,
                origin: .local(item.id)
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
    /// repeating event, such as a yearly birthday, shows only its next time, and an event
    /// that is both in a countdown calendar and picked shows once.
    public static func upcoming(_ countdowns: [Countdown], on today: LocalDay, within days: Int = 366) -> [Countdown] {
        var seenSeries = Set<Substring>()
        return countdowns
            .filter { $0.lastDay >= today && today.days(until: $0.firstDay) <= days }
            .sorted {
                ($0.firstDay, $0.title.lowercased(), $0.id, $0.origin.rank)
                    < ($1.firstDay, $1.title.lowercased(), $1.id, $1.origin.rank)
            }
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
