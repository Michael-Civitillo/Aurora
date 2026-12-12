import Foundation

/// Photos taken on today's date in earlier years.
public enum OnThisDay {
    /// How far back to look at most, so a photo with a broken date can't send the search
    /// back through centuries.
    public static let mostYears = 100

    /// The most photos one earlier year adds to the day's, so a day with hundreds of
    /// photos, such as a day at a park, doesn't take over the frame.
    public static let mostPerYear = 20

    /// Today's date in each earlier year from `earliestYear`, newest first. A February 29
    /// comes round only in leap years.
    public static func days(before today: LocalDay, backTo earliestYear: Int) -> [LocalDay] {
        let first = max(earliestYear, today.year - mostYears)
        guard first < today.year else { return [] }
        return stride(from: today.year - 1, through: first, by: -1).compactMap { year in
            if today.month == 2, today.day == 29, !isLeapYear(year) { return nil }
            return LocalDay(year: year, month: today.month, day: today.day)
        }
    }

    /// The stretches of time those days cover for someone in `timeZone`, newest first, for
    /// asking the photo library for the photos taken in them.
    public static func spans(before today: LocalDay, backTo earliestYear: Int, timeZone: TimeZone) -> [Range<Date>] {
        days(before: today, backTo: earliestYear).map { day in
            day.start(in: timeZone)..<day.adding(days: 1).start(in: timeZone)
        }
    }

    /// How many years before `today` a photo taken at `taken` was, when it was taken on
    /// today's date in an earlier year. Nil otherwise.
    public static func yearsAgo(_ taken: Date, today: LocalDay, timeZone: TimeZone) -> Int? {
        let day = LocalDay(taken, in: timeZone)
        guard day.month == today.month, day.day == today.day, day.year < today.year else { return nil }
        return today.year - day.year
    }

    /// Which of a year's `count` photos to show, by their places oldest first: all of
    /// them, or `most` spread evenly through the day, which also thins out bursts of
    /// near-identical shots.
    public static func picks(from count: Int, most: Int = mostPerYear) -> [Int] {
        guard count > most else { return Array(0..<max(count, 0)) }
        guard most > 0 else { return [] }
        return (0..<most).map { $0 * count / most }
    }

    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }
}

/// The line under the clock that says when, and at which park, a photo was taken.
public enum PhotoCaption {
    /// "Magic Kingdom · 3 years ago today", "EPCOT · March 2024", "Today", or "March 2024".
    /// Nil when the photo has neither a date nor a park.
    ///
    /// - Parameters:
    ///   - taken: When the photo was taken, if the library knows.
    ///   - park: The name of the park it was taken at, if any.
    public static func text(taken: Date?, park: String?, today: LocalDay, timeZone: TimeZone) -> String? {
        let when = taken.map { date(of: $0, today: today, timeZone: timeZone) }
        let parts = [park, when].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func date(of taken: Date, today: LocalDay, timeZone: TimeZone) -> String {
        if let years = OnThisDay.yearsAgo(taken, today: today, timeZone: timeZone) {
            return years == 1 ? "1 year ago today" : "\(years) years ago today"
        }
        let day = LocalDay(taken, in: timeZone)
        if day == today { return "Today" }
        return "\(SpokenTime.monthNames[(day.month - 1) % 12]) \(day.year)"
    }
}

/// Tells which of the family's parks a place is at, for the photos taken there.
public struct ParkFinder: Sendable {
    /// How far from a park's point a photo can be taken and still count as taken there.
    /// ThemeParks.wiki places Disney's parks at their entrance, so this reaches to the far
    /// side of a park the size of EPCOT. Where two parks are in reach, the nearer one wins.
    public static let reach: Double = 1_200

    /// A park with its numbers worked out once, since a library can have thousands of
    /// photos to check against it.
    private struct Spot: Sendable {
        let park: ParkLocation
        let metersPerDegreeLongitude: Double
    }

    private static let metersPerDegreeLatitude = 111_195.0
    private let spots: [Spot]
    private let reach: Double

    public init(parks: [ParkLocation], reach: Double = ParkFinder.reach) {
        self.reach = reach
        spots = parks.map { park in
            Spot(park: park, metersPerDegreeLongitude: Self.metersPerDegreeLatitude * cos(park.latitude * .pi / 180))
        }
    }

    public var isEmpty: Bool {
        spots.isEmpty
    }

    /// The nearest park within reach of a place, or nil when none is.
    public func park(latitude: Double, longitude: Double) -> ParkLocation? {
        // Short distances on a sphere are near enough to flat for this.
        let latitudeReach = reach / Self.metersPerDegreeLatitude
        var nearest: (park: ParkLocation, squared: Double)?
        for spot in spots {
            let latitudeDegrees = latitude - spot.park.latitude
            // Most photos are nowhere near any park, so they are turned away on latitude alone.
            guard abs(latitudeDegrees) <= latitudeReach else { continue }
            var longitudeDegrees = longitude - spot.park.longitude
            if longitudeDegrees > 180 { longitudeDegrees -= 360 }
            if longitudeDegrees < -180 { longitudeDegrees += 360 }
            let north = latitudeDegrees * Self.metersPerDegreeLatitude
            let east = longitudeDegrees * spot.metersPerDegreeLongitude
            let squared = north * north + east * east
            if squared <= reach * reach, squared < nearest?.squared ?? .infinity {
                nearest = (spot.park, squared)
            }
        }
        return nearest?.park
    }
}
