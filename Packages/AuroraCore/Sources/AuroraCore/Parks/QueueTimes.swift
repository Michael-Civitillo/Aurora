import Foundation

// Queue-Times.com publishes a crowd calendar for each park: a level for every day, from
// 0 for the quietest day it has measured to 100 for the busiest, with predictions for
// the weeks ahead. The calendar is a web page rather than part of its API, so Aurora
// reads the page, at most a couple of times a day, and credits and links the site
// wherever the levels appear.

/// A day on a park's Queue-Times crowd calendar.
public struct QueueTimesDay: Hashable, Codable, Sendable {
    public var day: LocalDay
    /// The crowd level, from 0 for the quietest day Queue-Times has measured at the park
    /// to 100 for the busiest.
    public var percent: Int
    /// Queue-Times' own word for it, such as "Very quiet".
    public var label: String?
    /// True for a prediction, false for a day already measured.
    public var isForecast: Bool

    public init(day: LocalDay, percent: Int, label: String? = nil, isForecast: Bool) {
        self.day = day
        self.percent = percent
        self.label = label
        self.isForecast = isForecast
    }
}

/// A park as Queue-Times lists it.
public struct QueueTimesPark: Hashable, Codable, Sendable {
    public var id: Int
    public var name: String
    public var timeZoneID: String?

    public init(id: Int, name: String, timeZoneID: String? = nil) {
        self.id = id
        self.name = name
        self.timeZoneID = timeZoneID
    }
}

public enum QueueTimes {
    public static let siteURL = URL(string: "https://queue-times.com")!

    /// A park's crowd calendar for a month, in English so the labels can be read.
    public static func calendarURL(park: Int, year: Int, month: Int) -> URL {
        URL(string: "https://queue-times.com/en-US/parks/\(park)/calendar/\(year)/\(month < 10 ? "0" : "")\(month)")!
    }

    /// The crowd calendar page for a park, to link to.
    public static func calendarPage(park: Int) -> URL {
        URL(string: "https://queue-times.com/en-US/parks/\(park)/calendar")!
    }

    /// Queue-Times' numbers for the Orlando parks Aurora follows from the start, by their
    /// ThemeParks.wiki identifiers.
    public static let knownParks: [String: Int] = [
        "75ea578a-adc8-4116-a54d-dccb60765ef9": 6,     // Magic Kingdom
        "47f90d2c-e191-4239-a466-5892ef59a88b": 5,     // EPCOT
        "288747d1-8b4f-4a64-867e-ea7c9b27bad8": 7,     // Hollywood Studios
        "1c84a229-8862-4648-9c71-378ddd2c7693": 8,     // Animal Kingdom
        "eb3f4560-2383-4a36-9152-6b3e5ed6bc57": 65,    // Universal Studios Florida
        "267615cc-8943-4c2a-ae2c-5da728ca591f": 64,    // Islands of Adventure
        "12dbb85b-265f-44e6-bccf-f1faa17211fc": 334,   // Epic Universe
    ]

    /// Reads the days off a crowd calendar page. Days without a level are left out. An empty
    /// result means that none has one yet, that the page is not a calendar, or that its
    /// layout has changed.
    public static func parseCalendar(_ html: String) -> [QueueTimesDay] {
        let (cell, percent, level) = (CalendarPatterns.cell, CalendarPatterns.percent, CalendarPatterns.level)
        let text = html as NSString
        var days: [LocalDay: QueueTimesDay] = [:]
        for match in cell.matches(in: html, range: NSRange(location: 0, length: text.length)) {
            guard let year = Int(text.substring(with: match.range(at: 1))),
                  let month = Int(text.substring(with: match.range(at: 2))),
                  let dayOfMonth = Int(text.substring(with: match.range(at: 3))),
                  (1...12).contains(month), (1...31).contains(dayOfMonth)
            else { continue }
            let content = text.substring(with: match.range(at: 4))
            let contentRange = NSRange(location: 0, length: (content as NSString).length)
            guard let found = percent.firstMatch(in: content, range: contentRange),
                  let value = Int((content as NSString).substring(with: found.range(at: 1))),
                  (0...100).contains(value)
            else { continue }
            let label = level.firstMatch(in: content, range: contentRange)
                .map { (content as NSString).substring(with: $0.range(at: 1)) }
                .flatMap { $0.isEmpty ? nil : $0 }
            let day = LocalDay(year: year, month: month, day: dayOfMonth)
            days[day] = QueueTimesDay(
                day: day,
                percent: value,
                label: label,
                isForecast: content.contains("calendar-day-forecast")
            )
        }
        return days.values.sorted { $0.day < $1.day }
    }

    /// The patterns that read a calendar page, built once.
    private enum CalendarPatterns {
        /// A day's square, with its date and what is inside it.
        static let cell = try! NSRegularExpression(
            pattern: #"<a[^>]*?\bcalendar-day\b[^>]*?href="[^"]*/calendar/(\d{4})/(\d{1,2})/(\d{1,2})"[^>]*>(.*?)</a>"#,
            options: [.dotMatchesLineSeparators, .caseInsensitive]
        )
        static let percent = try! NSRegularExpression(pattern: #"calendar-day-percent['"][^>]*>\s*(\d{1,3})"#)
        static let level = try! NSRegularExpression(pattern: #"calendar-day-level['"][^>]*>\s*([^<]*?)\s*<"#)
    }

    /// Reads Queue-Times' list of parks, from its API.
    public static func parseParks(_ data: Data) throws -> [QueueTimesPark] {
        struct Group: Decodable {
            let parks: [Lossy<Park>]?
        }
        struct Park: Decodable {
            let id: Int
            let name: String
            let timezone: String?
        }
        let groups = try JSONDecoder().decodeFeed([Lossy<Group>].self, from: data)
        return groups.compactMap(\.value).flatMap { ($0.parks ?? []).compactMap(\.value) }
            .map { QueueTimesPark(id: $0.id, name: $0.name, timeZoneID: $0.timezone) }
    }

    /// The Queue-Times park for a park Aurora follows: from the list for the Orlando
    /// parks, or else the park in the same time zone whose name shares the most words.
    /// Nil when nothing matches well enough, or two parks match equally.
    public static func park(for parkID: String, name: String, timeZoneID: String?, in parks: [QueueTimesPark]) -> Int? {
        if let known = knownParks[parkID] { return known }
        let wanted = words(in: name)
        guard !wanted.isEmpty else { return nil }
        let scored = parks
            .filter { timeZoneID == nil || $0.timeZoneID == nil || $0.timeZoneID == timeZoneID }
            .map { (park: $0, score: likeness(wanted, words(in: $0.name))) }
        guard let best = scored.max(by: { $0.score < $1.score }), best.score >= 0.5 else { return nil }
        guard scored.filter({ $0.score == best.score }).count == 1 else { return nil }
        return best.park.id
    }

    /// The words of a park's name that tell parks apart.
    static func words(in name: String) -> Set<String> {
        let ignored: Set<String> = [
            "disney", "disneys", "park", "parks", "theme", "the", "at", "of", "and", "resort", "universal", "universals", "orlando",
        ]
        let words = name.lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
        return Set(words).subtracting(ignored)
    }

    /// The share of words two names have in common.
    static func likeness(_ a: Set<String>, _ b: Set<String>) -> Double {
        let all = a.union(b)
        return all.isEmpty ? 0 : Double(a.intersection(b).count) / Double(all.count)
    }
}

/// Reads Queue-Times' crowd calendars.
public struct QueueTimesClient: Sendable {
    private let http: any HTTPClient

    /// The calendar is a web page, which refuses requests that ask only for JSON.
    public init(http: any HTTPClient = URLSessionHTTPClient(accept: "text/html")) {
        self.http = http
    }

    /// A park's crowd levels for a month: measured days and predictions. Empty when the page
    /// came but has none, as for a month Queue-Times hasn't predicted yet. Asking again soon
    /// would find no more, so that isn't an error to try again after.
    public func calendar(park: Int, year: Int, month: Int) async throws -> [QueueTimesDay] {
        let body = try await http.get(QueueTimes.calendarURL(park: park, year: year, month: month)).successBody()
        return QueueTimes.parseCalendar(String(decoding: body, as: UTF8.self))
    }

    /// Every park Queue-Times covers.
    public func parks() async throws -> [QueueTimesPark] {
        let body = try await http.get(URL(string: "https://queue-times.com/parks.json")!).successBody()
        return try QueueTimes.parseParks(body)
    }
}
