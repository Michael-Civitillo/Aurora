import Foundation

/// A stretch of hours when rain is likely.
public struct RainWindow: Hashable, Sendable {
    public var start: Date
    public var end: Date
    /// The highest chance of rain in the window, 0 to 100.
    public var peakChance: Int

    public init(start: Date, end: Date, peakChance: Int) {
        self.start = start
        self.end = end
        self.peakChance = peakChance
    }
}

public enum RainOutlook {
    /// Hours between `start` and `end` with at least `threshold` percent chance of rain,
    /// joined into windows. Each forecast hour covers the hour that follows it.
    public static func windows(in hourly: [HourlyWeather], from start: Date, to end: Date, threshold: Int = 50) -> [RainWindow] {
        var windows: [RainWindow] = []
        for hour in hourly.sorted(by: { $0.time < $1.time }) {
            let hourEnd = hour.time.addingTimeInterval(3600)
            guard hourEnd > start, hour.time < end, let chance = hour.precipitationChance, chance >= threshold else { continue }
            if var last = windows.last, last.end >= hour.time {
                last.end = hourEnd
                last.peakChance = max(last.peakChance, chance)
                windows[windows.count - 1] = last
            } else {
                windows.append(RainWindow(start: hour.time, end: hourEnd, peakChance: chance))
            }
        }
        return windows
    }

    /// Whether the hours between `start` and `end` should stay dry: none of them has more than
    /// a slight chance of rain, or has rain or storms for its weather. That asks for more than
    /// `windows` finding nothing, as an afternoon with a 45% chance of storms isn't a dry one,
    /// though rain isn't likely in any one of its hours.
    ///
    /// Nil when the forecast says nothing about those hours.
    public static func staysDry(in hourly: [HourlyWeather], from start: Date, to end: Date, slightChance: Int = 20) -> Bool? {
        let hours = hourly.filter { $0.time.addingTimeInterval(3600) > start && $0.time < end }
        guard !hours.isEmpty else { return nil }
        return hours.allSatisfy { ($0.precipitationChance ?? 0) < slightChance && !$0.condition.isWet }
    }
}
