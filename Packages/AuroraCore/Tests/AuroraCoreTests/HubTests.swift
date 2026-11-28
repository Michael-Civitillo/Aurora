import Foundation
import Testing
@testable import AuroraCore

@Suite struct BriefingChangeTests {
    private let settings = BriefingSettings(speaksAloud: true, minuteOfDay: 7 * 60 + 15)

    private func at(_ hour: Double, day offset: Int = 0) -> Date {
        instant(nov26Orlando + Double(offset) * 86_400 + hour * 3600)
    }

    private func due(_ hour: Double, day offset: Int = 0, changedAt: Date?, settings: BriefingSettings? = nil) -> Bool {
        BriefingSchedule.isDue(now: at(hour, day: offset), timeZone: newYork, settings: settings ?? self.settings, lastPlayed: nil, changedAt: changedAt)
    }

    @Test func aTimeChosenAfterItPassedWaitsForTomorrow() {
        // Switched on at 7:25 with the 7:15 default: not at once, and not later that hour.
        let switchedOn = at(7 + 25 / 60)
        #expect(!due(7 + 25.25 / 60, changedAt: switchedOn))
        #expect(!due(7.75, changedAt: switchedOn))
        // The next morning it plays as usual, catch-up hour included.
        #expect(due(7.25, day: 1, changedAt: switchedOn))
        #expect(due(7.75, day: 1, changedAt: switchedOn))
    }

    @Test func movingTheTimeEarlierWaitsForTomorrow() {
        var earlier = settings
        earlier.minuteOfDay = 6 * 60 + 45
        let changed = at(7 + 25 / 60)
        #expect(!due(7.5, changedAt: changed, settings: earlier))
        #expect(due(6.8, day: 1, changedAt: changed, settings: earlier))
    }

    @Test func aTimeStillAheadPlaysToday() {
        // Scrolling the wheel past earlier times and settling on 7:40 still plays at 7:40.
        var later = settings
        later.minuteOfDay = 7 * 60 + 40
        let changed = at(7 + 25 / 60)
        #expect(!due(7.5, changedAt: changed, settings: later))
        #expect(due(7 + 40.5 / 60, changedAt: changed, settings: later))
        // A change on an earlier day does not hold today's briefing back.
        #expect(due(7.25, changedAt: at(7.5, day: -1)))
        #expect(due(7.25, changedAt: nil))
    }
}
