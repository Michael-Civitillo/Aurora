import Foundation

/// Works with the hourly wait predictions the feed sends for some parks (Disney's, so far).
public enum RideForecast {
    /// Predictions still ahead: after `now` and before the park closes, or within
    /// twelve hours when the closing time is unknown. Earliest first.
    public static func upcoming(_ forecast: [WaitForecastPoint], after now: Date, closing: Date?) -> [WaitForecastPoint] {
        let limit = closing ?? now.addingTimeInterval(12 * 3600)
        return forecast
            .filter { $0.time > now && $0.time < limit }
            .sorted { $0.time < $1.time }
    }

    /// The lowest predicted wait still ahead today. Ties go to the earliest hour.
    public static func best(in forecast: [WaitForecastPoint], after now: Date, closing: Date?) -> WaitForecastPoint? {
        upcoming(forecast, after: now, closing: closing)
            .min { ($0.waitMinutes, $0.time) < ($1.waitMinutes, $1.time) }
    }

    /// A better time to ride, worth mentioning only when the ride is running and waiting
    /// would save at least ten minutes and a quarter of the current wait.
    public static func suggestion(for attraction: LiveAttraction, now: Date, closing: Date?) -> WaitForecastPoint? {
        guard let current = attraction.currentWait,
              let best = best(in: attraction.forecast, after: now, closing: closing)
        else { return nil }
        let saving = current - best.waitMinutes
        guard saving >= 10, Double(best.waitMinutes) <= Double(current) * 0.75 else { return nil }
        return best
    }
}

/// Rides the family can ask Siri about, kept so names can be matched without the network.
public struct RideDirectoryEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var parkID: String
    public var parkName: String
    public var destinationID: String

    public init(id: String, name: String, parkID: String, parkName: String, destinationID: String) {
        self.id = id
        self.name = name
        self.parkID = parkID
        self.parkName = parkName
        self.destinationID = destinationID
    }
}

public enum RideDirectory {
    /// Every ride, plus shows with a standby line, in the parks the family follows. By name.
    ///
    /// - Parameter saved: The list as it was. A resort with nothing in `live`, as when its
    ///   waits couldn't be fetched, keeps the rides it has there.
    public static func entries(
        from live: [DestinationLive],
        parks: [FollowedPark],
        keeping saved: [RideDirectoryEntry] = []
    ) -> [RideDirectoryEntry] {
        let parksByID = Dictionary(parks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var entries: [RideDirectoryEntry] = []
        for destination in live {
            for attraction in destination.attractions {
                guard let parkID = attraction.parkID, let park = parksByID[parkID],
                      attraction.kind == .ride || (attraction.kind == .show && attraction.hasStandbyQueue),
                      seen.insert(attraction.id).inserted
                else { continue }
                entries.append(RideDirectoryEntry(
                    id: attraction.id,
                    name: attraction.name,
                    parkID: parkID,
                    parkName: park.name,
                    destinationID: destination.destinationID
                ))
            }
        }
        let answered = Set(live.filter { !$0.attractions.isEmpty }.map(\.destinationID))
        entries += saved.filter { ride in
            !answered.contains(ride.destinationID) && parksByID[ride.parkID] != nil && seen.insert(ride.id).inserted
        }
        return entries.sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    /// Entries whose names match what someone said, best matches first. Spacing,
    /// punctuation, accents and trademark signs are ignored, so "tron light cycle"
    /// finds "TRON Lightcycle / Run".
    public static func search(_ entries: [RideDirectoryEntry], matching text: String, limit: Int = 10) -> [RideDirectoryEntry] {
        let query = normalize(text)
        guard !query.isEmpty else { return [] }
        let squashedQuery = query.replacingOccurrences(of: " ", with: "")
        let words = query.split(separator: " ").map(String.init)
        let ranked: [(rank: Int, entry: RideDirectoryEntry)] = entries.compactMap { entry in
            let name = normalize(entry.name)
            let squashed = name.replacingOccurrences(of: " ", with: "")
            if squashed == squashedQuery { return (0, entry) }
            if squashed.hasPrefix(squashedQuery) { return (1, entry) }
            if squashed.contains(squashedQuery) { return (2, entry) }
            if words.allSatisfy({ squashed.contains($0) }) { return (3, entry) }
            return nil
        }
        return ranked
            .sorted { ($0.rank, $0.entry.name.lowercased()) < ($1.rank, $1.entry.name.lowercased()) }
            .prefix(max(0, limit))
            .map(\.entry)
    }

    /// Lowercase letters and digits separated by single spaces. Apostrophes vanish, so
    /// "Peter Pan's" becomes "peter pans"; other punctuation becomes a space.
    public static func normalize(_ text: String) -> String {
        let marks: Set<Unicode.Scalar> = ["\u{2122}", "\u{00AE}", "\u{00A9}"]   // ™ ® ©
        var unmarked = String.UnicodeScalarView()
        unmarked.append(contentsOf: text.unicodeScalars.filter { !marks.contains($0) })
        let folded = String(unmarked).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var result = ""
        var pendingSpace = false
        for character in folded.lowercased() {
            if character.isLetter || character.isNumber {
                if pendingSpace, !result.isEmpty { result.append(" ") }
                pendingSpace = false
                result.append(character)
            } else if character == "'" || character == "\u{2019}" {
                continue
            } else {
                pendingSpace = true
            }
        }
        return result
    }
}
