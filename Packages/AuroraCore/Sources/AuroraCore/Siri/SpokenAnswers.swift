import Foundation

/// Times written the way people say them: "8 PM", "8:30 PM", "noon".
public enum SpokenTime {
    public static func text(_ date: Date, in timeZone: TimeZone) -> String {
        let minuteOfDay = NightSchedule.minuteOfDay(for: date, in: timeZone)
        let hour = minuteOfDay / 60
        let minute = minuteOfDay % 60
        if minute == 0, hour == 12 { return "noon" }
        if minute == 0, hour == 0 { return "midnight" }
        let suffix = hour < 12 ? "AM" : "PM"
        let clockHour = hour % 12 == 0 ? 12 : hour % 12
        return minute == 0 ? "\(clockHour) \(suffix)" : "\(clockHour):\(minute < 10 ? "0" : "")\(minute) \(suffix)"
    }

    static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// "Friday", from the day's weekday number (1 is Sunday).
    public static func weekday(_ day: LocalDay) -> String {
        weekdayNames[(day.weekday - 1) % 7]
    }
}

/// The sentences Aurora speaks when Siri asks it something. Kept apart from the
/// intents so they can be tested.
public enum SpokenAnswers {
    /// A name read aloud: no trademark signs, and no slashes for Siri to pronounce.
    public static func spokenName(_ name: String) -> String {
        var text = name
        for mark in ["\u{2122}", "\u{00AE}", "\u{00A9}"] {
            text = text.replacingOccurrences(of: mark, with: "")
        }
        text = text.replacingOccurrences(of: " / ", with: " ").replacingOccurrences(of: "/", with: " ")
        return text.split(whereSeparator: { $0 == " " }).joined(separator: " ")
    }

    /// "Slinky Dog Dash has a 65 minute wait. It should be down to about 25 minutes around 8 PM."
    public static func rideWait(_ ride: LiveAttraction, suggestion: WaitForecastPoint?, timeZone: TimeZone) -> String {
        let name = spokenName(ride.name)
        switch ride.status {
        case .operating:
            guard let wait = ride.standbyWait else {
                return "\(name) is open, but it isn't posting a wait right now."
            }
            var answer = wait == 0 ? "\(name) has no wait right now." : "\(name) has a \(wait) minute wait."
            if let suggestion {
                let time = SpokenTime.text(suggestion.time, in: timeZone)
                answer += suggestion.waitMinutes == 0
                    ? " It should have no wait around \(time)."
                    : " It should be down to about \(minutes(suggestion.waitMinutes)) around \(time)."
            }
            return answer
        case .down:
            return "\(name) is temporarily down."
        case .closed:
            return "\(name) is closed right now."
        case .refurbishment:
            return "\(name) is closed for refurbishment."
        case .unknown:
            return "I don't have a status for \(name) right now."
        }
    }

    /// Up to `limit` rides, in the order given: "TRON Lightcycle Run: 105 minutes. Slinky Dog Dash is down."
    public static func favoriteWaits(_ rides: [LiveAttraction], limit: Int = 5) -> String {
        guard !rides.isEmpty else {
            return "You haven't starred any rides yet. Tap the star next to a ride in Aurora to add it."
        }
        let lines = rides.prefix(max(1, limit)).map { ride -> String in
            let name = spokenName(ride.name)
            switch ride.status {
            case .operating:
                guard let wait = ride.standbyWait else { return "\(name) has no posted wait." }
                return wait == 0 ? "\(name): no wait." : "\(name): \(minutes(wait))."
            case .down: return "\(name) is down."
            case .closed: return "\(name) is closed."
            case .refurbishment: return "\(name) is closed for refurbishment."
            case .unknown: return "\(name) has no status."
            }
        }
        return lines.joined(separator: " ")
    }

    /// Today's hours for a park, or when it next opens.
    public static func parkHours(parkName: String, schedule: ParkSchedule?, now: Date) -> String {
        let name = spokenName(parkName)
        guard let schedule else {
            return "I couldn't find hours for \(name)."
        }
        let zone = schedule.timeZone
        // After midnight, a park still open on last night's hours counts from that day.
        let current = schedule.currentOperatingHours(at: now)
        let today = current?.day ?? schedule.parkDay(at: now)
        if let hours = current {
            if now < hours.opens {
                return "\(name) opens at \(SpokenTime.text(hours.opens, in: zone)) today and closes at \(SpokenTime.text(hours.closes, in: zone))."
            }
            if now < hours.closes {
                return "\(name) is open until \(SpokenTime.text(hours.closes, in: zone))."
            }
        }
        let next = (1...14).lazy
            .map { today.adding(days: $0) }
            .compactMap { schedule.operatingHours(on: $0) }
            .first
        let todayPart = schedule.operatingHours(on: today) == nil ? "\(name) isn't open today." : "\(name) has closed for today."
        guard let next else {
            return todayPart
        }
        // Beyond the coming week a weekday alone would be unclear, so the date is said.
        let daysAway = today.days(until: next.day)
        let when = daysAway == 1 ? "Tomorrow"
            : daysAway < 7 ? "On \(SpokenTime.weekday(next.day))"
            : "On \(SpokenTime.date(next.day))"
        return "\(todayPart) \(when) it's open from \(SpokenTime.text(next.opens, in: zone)) to \(SpokenTime.text(next.closes, in: zone))."
    }

    public static func dinner(_ meal: AgendaEvent?) -> String {
        guard let meal else {
            return "Nothing is planned for dinner tonight."
        }
        return "For dinner tonight: \(EmojiTitle.split(meal.title).title)."
    }

    public static func countdown(_ countdown: Countdown?, today: LocalDay, unit: CountdownUnit) -> String {
        guard let countdown else {
            return "There are no countdowns coming up."
        }
        let sentence = Countdowns.sentence(for: countdown, on: today, unit: unit)
        return sentence.hasSuffix("!") ? sentence : sentence + "."
    }

    static func minutes(_ value: Int) -> String {
        value == 1 ? "1 minute" : "\(value) minutes"
    }
}
