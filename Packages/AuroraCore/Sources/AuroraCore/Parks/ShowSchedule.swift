import Foundation

/// One performance of a show worth planning a day around.
public struct Performance: Hashable, Sendable {
    public var name: String
    public var time: Date
    /// True when the performance is part of a separately ticketed event, such as a
    /// holiday party, rather than the regular park day.
    public var isTicketedEvent: Bool

    public init(name: String, time: Date, isTicketedEvent: Bool = false) {
        self.name = name
        self.time = time
        self.isTicketedEvent = isTicketedEvent
    }
}

/// One show and every time it plays that day.
public struct ShowTimes: Hashable, Sendable {
    public var name: String
    public var times: [Date]
    public var isTicketedEvent: Bool

    public init(name: String, times: [Date], isTicketedEvent: Bool = false) {
        self.name = name
        self.times = times
        self.isTicketedEvent = isTicketedEvent
    }
}

/// A park's parades and fireworks for one day.
public struct ShowLineup: Hashable, Sendable {
    /// Shows any guest that day can see. Nighttime shows often play at or after the
    /// park's posted closing time, so they count too.
    public var regular: [ShowTimes]
    /// Shows for a separately ticketed event, such as a holiday party.
    public var ticketed: [ShowTimes]
    /// False when the park has shows but no times for the day yet. Universal's parks post
    /// the day's times in the morning, and drop each one once it has played (see
    /// `ShowtimeLog`).
    public var hasPostedTimes: Bool

    public init(regular: [ShowTimes] = [], ticketed: [ShowTimes] = [], hasPostedTimes: Bool = true) {
        self.regular = regular
        self.ticketed = ticketed
        self.hasPostedTimes = hasPostedTimes
    }

    public var isEmpty: Bool {
        regular.isEmpty && ticketed.isEmpty
    }
}

/// Picks the parades and fireworks out of a park's shows. The feed only has times for
/// today (Disney lists the whole day, Universal what is still to come), so there is no
/// schedule for the days ahead.
public enum ShowSchedule {
    /// The day's headline shows in a park: parades and cavalcades, fireworks, and evening
    /// shows that play once or twice, such as a nighttime spectacular. Character meets and
    /// the street performers who play all day are left out.
    public static func headliners(in attractions: [LiveAttraction], parkID: String, on day: LocalDay, timeZone: TimeZone) -> [Performance] {
        var performances: [Performance] = []
        for show in attractions where show.kind == .show && show.parkID == parkID {
            let name = show.name.trimmingCharacters(in: .whitespaces)
            let lowered = name.lowercased()
            guard !lowered.hasPrefix("meet ") else { continue }
            let showings = show.showtimes.filter { ($0.label ?? "").lowercased() != "operating" && LocalDay($0.start, in: timeZone) == day }
            guard !showings.isEmpty else { continue }
            let isHeadliner = ["parade", "cavalcade", "fireworks"].contains { lowered.contains($0) }
            let isEveningShow = showings.count <= 2
                && showings.allSatisfy { NightSchedule.minuteOfDay(for: $0.start, in: timeZone) >= 18 * 60 }
            guard isHeadliner || isEveningShow else { continue }
            performances += showings.map { showing in
                Performance(name: name, time: showing.start, isTicketedEvent: (showing.label ?? "").localizedCaseInsensitiveContains("ticketed"))
            }
        }
        return performances.sorted { ($0.time, $0.name) < ($1.time, $1.name) }
    }

    /// Performances gathered by show, in order of each show's first performance, so a
    /// parade that runs twice reads as one line with two times. A show's ticketed-event
    /// performances are kept apart from its regular ones.
    public static func grouped(_ performances: [Performance]) -> [ShowTimes] {
        var order: [ShowTimes] = []
        for performance in performances.sorted(by: { ($0.time, $0.name) < ($1.time, $1.name) }) {
            if let index = order.firstIndex(where: { $0.name == performance.name && $0.isTicketedEvent == performance.isTicketedEvent }) {
                order[index].times.append(performance.time)
            } else {
                order.append(ShowTimes(name: performance.name, times: [performance.time], isTicketedEvent: performance.isTicketedEvent))
            }
        }
        return order
    }

    /// Whether a performance belongs to a separately ticketed event: the feed says so, or
    /// it falls within the hours of one of the park's ticketed events that day.
    public static func isTicketed(_ performance: Performance, events: [ParkHours]) -> Bool {
        performance.isTicketedEvent || events.contains { $0.opens <= performance.time && performance.time < $0.closes }
    }

    /// A park's parades and fireworks on `day`, with the shows of its ticketed events
    /// (see `ParkSchedule.ticketedEvents(on:)`) kept apart from the regular day.
    ///
    /// - Parameters:
    ///   - opens: When the park opens on `day`. Once it has opened by `now`, a park with
    ///     no times left has played them all, rather than not posted them yet.
    public static func lineup(
        in attractions: [LiveAttraction],
        parkID: String,
        on day: LocalDay,
        timeZone: TimeZone,
        ticketedEvents: [ParkHours] = [],
        opens: Date? = nil,
        now: Date? = nil
    ) -> ShowLineup {
        let performances = headliners(in: attractions, parkID: parkID, on: day, timeZone: timeZone)
        let ticketed = { (performance: Performance) in isTicketed(performance, events: ticketedEvents) }
        let shows = attractions.filter { $0.kind == .show && $0.parkID == parkID }
        let hasOpened = if let opens, let now { now >= opens } else { false }
        let hasPostedTimes = shows.isEmpty || hasOpened || shows.contains { show in
            show.showtimes.contains { ($0.label ?? "").lowercased() != "operating" && LocalDay($0.start, in: timeZone) == day }
        }
        return ShowLineup(
            regular: grouped(performances.filter { !ticketed($0) }),
            ticketed: grouped(performances.filter(ticketed)),
            hasPostedTimes: hasPostedTimes
        )
    }
}

/// Show times seen in the feed, kept after the feed drops them. Universal drops each time
/// once it has played, so without them a show that plays all day looks like an evening
/// show once only its evening times are left. The app saves it for Siri.
public struct ShowtimeLog: Hashable, Codable, Sendable {
    /// Every time seen in the last day, by show identifier, earliest first.
    public private(set) var times: [String: [TimeSpan]] = [:]

    public init() {}

    /// Adds the times the shows list now, and forgets those more than a day old. A time
    /// still to come that the feed no longer lists has been moved or cancelled, so it is
    /// forgotten too. One due within ten minutes is kept, as the feed may drop a time as
    /// its show begins.
    public mutating func record(_ attractions: [LiveAttraction], at now: Date) {
        let soon = now.addingTimeInterval(10 * 60)
        for show in attractions where show.kind == .show {
            let kept = (times[show.id] ?? []).filter { $0.start <= soon }
            var spans = Dictionary(kept.map { ($0.start, $0) }, uniquingKeysWith: { $1 })
            for span in show.showtimes {
                spans[span.start] = span
            }
            times[show.id] = spans.isEmpty ? nil : spans.values.sorted { $0.start < $1.start }
        }
        let cutoff = now.addingTimeInterval(-86_400)
        times = times.compactMapValues { spans in
            let kept = spans.filter { $0.start >= cutoff }
            return kept.isEmpty ? nil : kept
        }
    }

    /// `attractions` with the times already played that the feed no longer lists put
    /// back. Times still to come are the feed's own, and `record` forgets a time the feed
    /// has moved or cancelled, so such a show isn't listed twice.
    public func restoring(_ attractions: [LiveAttraction], at now: Date) -> [LiveAttraction] {
        guard !times.isEmpty else { return attractions }
        return attractions.map { attraction in
            guard attraction.kind == .show, let seen = times[attraction.id] else { return attraction }
            let listed = Set(attraction.showtimes.map(\.start))
            let played = seen.filter { $0.start < now && !listed.contains($0.start) }
            guard !played.isEmpty else { return attraction }
            var restored = attraction
            restored.showtimes = (played + attraction.showtimes).sorted { $0.start < $1.start }
            return restored
        }
    }
}
