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
}
