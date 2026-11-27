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
    /// Shows during the park's regular hours.
    public var regular: [ShowTimes]
    /// Shows for a separately ticketed event, or after the park's regular closing time.
    public var afterHours: [ShowTimes]
    /// False when the park has shows but no times for the day yet. Universal's parks post
    /// the day's times in the morning, and drop each one once it has played.
    public var hasPostedTimes: Bool

    public init(regular: [ShowTimes] = [], afterHours: [ShowTimes] = [], hasPostedTimes: Bool = true) {
        self.regular = regular
        self.afterHours = afterHours
        self.hasPostedTimes = hasPostedTimes
    }

    public var isEmpty: Bool {
        regular.isEmpty && afterHours.isEmpty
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

    /// A park's parades and fireworks on `day`. Shows marked as part of a ticketed event,
    /// or starting at or after `closing`, are kept apart from the regular day.
    public static func lineup(in attractions: [LiveAttraction], parkID: String, on day: LocalDay, timeZone: TimeZone, closing: Date?) -> ShowLineup {
        let performances = headliners(in: attractions, parkID: parkID, on: day, timeZone: timeZone)
        let isAfterHours = { (performance: Performance) in
            performance.isTicketedEvent || (closing.map { performance.time >= $0 } ?? false)
        }
        let shows = attractions.filter { $0.kind == .show && $0.parkID == parkID }
        let hasPostedTimes = shows.isEmpty || shows.contains { show in
            show.showtimes.contains { ($0.label ?? "").lowercased() != "operating" && LocalDay($0.start, in: timeZone) == day }
        }
        return ShowLineup(
            regular: grouped(performances.filter { !isAfterHours($0) }),
            afterHours: grouped(performances.filter(isAfterHours)),
            hasPostedTimes: hasPostedTimes
        )
    }
}
