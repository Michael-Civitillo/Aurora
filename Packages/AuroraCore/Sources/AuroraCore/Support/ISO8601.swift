import Foundation

/// A small, dependency-free parser for the timestamps the feeds send.
///
/// It accepts `2026-11-26T18:50:00-05:00`, `2026-11-26T20:10:19.955Z` and
/// `2026-11-26T14:00:00.000Z`: seconds are required, a fraction is optional, and the
/// zone must be `Z` or a numeric offset. The feeds mix these forms in one response,
/// which is why the stock date strategies are not enough.
public enum ISO8601 {
    public static func date(from string: String) -> Date? {
        let bytes = Array(string.utf8)
        guard bytes.count >= 20 else { return nil }

        func number(_ range: Range<Int>) -> Int? {
            guard range.upperBound <= bytes.count else { return nil }
            var value = 0
            for index in range {
                let byte = bytes[index]
                guard byte >= 48, byte <= 57 else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }

        let dash: UInt8 = 45, colon: UInt8 = 58
        guard let year = number(0..<4), bytes[4] == dash,
              let month = number(5..<7), bytes[7] == dash,
              let day = number(8..<10),
              bytes[10] == 84 || bytes[10] == 116 || bytes[10] == 32,   // T, t or a space
              let hour = number(11..<13), bytes[13] == colon,
              let minute = number(14..<16), bytes[16] == colon,
              let second = number(17..<19),
              (1...12).contains(month), (1...31).contains(day),
              hour <= 23, minute <= 59, second <= 60
        else { return nil }

        var index = 19
        var fraction = 0.0
        if bytes[index] == 46 || bytes[index] == 44 {   // . or ,
            index += 1
            let firstDigit = index
            var scale = 0.1
            while index < bytes.count, bytes[index] >= 48, bytes[index] <= 57 {
                fraction += Double(bytes[index] - 48) * scale
                scale /= 10
                index += 1
            }
            guard index > firstDigit else { return nil }
        }

        guard index < bytes.count else { return nil }
        var offsetSeconds = 0
        switch bytes[index] {
        case 90, 122:   // Z or z
            guard index == bytes.count - 1 else { return nil }
        case 43, 45:    // + or -
            let sign = bytes[index] == 43 ? 1 : -1
            let start = index + 1
            let hours: Int?
            let minutes: Int?
            switch bytes.count - start {
            case 5 where bytes[start + 2] == colon:   // +05:30
                hours = number(start..<start + 2)
                minutes = number(start + 3..<start + 5)
            case 4:                                   // +0530
                hours = number(start..<start + 2)
                minutes = number(start + 2..<start + 4)
            case 2:                                   // +05
                hours = number(start..<start + 2)
                minutes = 0
            default:
                return nil
            }
            guard let hours, let minutes, hours <= 23, minutes <= 59 else { return nil }
            offsetSeconds = sign * (hours * 3600 + minutes * 60)
        default:
            return nil
        }

        let days = Gregorian.daysFromCivil(year: year, month: month, day: day)
        let seconds = days * 86_400 + hour * 3600 + minute * 60 + second - offsetSeconds
        return Date(timeIntervalSince1970: Double(seconds) + fraction)
    }
}

/// Decodes an element if it is well formed and yields nil otherwise.
///
/// Wrapping array elements in `Lossy` lets one malformed entry in an unofficial feed
/// be skipped instead of failing the whole response.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// A JSON number that may arrive as an integer, a decimal or a numeric string.
struct LenientNumber: Decodable {
    let value: Double?

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let double = try? container.decode(Double.self) {
            value = double
        } else if let text = try? container.decode(String.self) {
            value = Double(text)
        } else {
            value = nil
        }
    }

    /// The nearest whole number, or nil when there is none or it is too big for an Int.
    var rounded: Int? {
        guard let value, value.isFinite else { return nil }
        return Int(exactly: value.rounded())
    }
}
