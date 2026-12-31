import Foundation

/// Reads and writes the server's ISO 8601 time text.
enum ISOTime {
    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// Accepts "2027-01-12T08:00:00Z", fractional seconds, an offset such as "+00:00",
    /// a space in place of the "T", and text with no zone (read as UTC).
    static func parse(_ text: String) -> Date? {
        if let date = quick(text) { return date }
        return slow(text)
    }

    /// The usual server forms read digit by digit, with no formatter: every screen that orders
    /// or places blocks asks for their times many times over in one redraw. Seconds are needed;
    /// a fraction must have three digits, a zone must be "Z", "+hh:mm" or "-hh:mm", and none
    /// means UTC. Anything else is nil and goes to `slow`.
    static func quick(_ text: String) -> Date? {
        var copy = text
        return copy.withUTF8 { bytes -> Date? in
            let count = bytes.count
            guard count >= 19 else { return nil }

            func number(_ from: Int, _ length: Int) -> Int? {
                var value = 0
                for index in from..<(from + length) {
                    let digit = Int(bytes[index]) - 48
                    guard digit >= 0, digit <= 9 else { return nil }
                    value = value * 10 + digit
                }
                return value
            }
            func has(_ character: UInt8, at index: Int) -> Bool { bytes[index] == character }

            let dash = UInt8(ascii: "-"), colon = UInt8(ascii: ":")
            guard has(dash, at: 4), has(dash, at: 7), has(colon, at: 13), has(colon, at: 16),
                  has(UInt8(ascii: "T"), at: 10) || has(UInt8(ascii: " "), at: 10),
                  let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
                  let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
                  year >= 1900, (1...12).contains(month), day >= 1, day <= daysIn(month: month, year: year),
                  hour <= 23, minute <= 59, second <= 59 else { return nil }

            var next = 19
            var thousandths = 0
            if next < count, has(UInt8(ascii: "."), at: next) {
                guard count >= next + 4, let read = number(next + 1, 3) else { return nil }
                thousandths = read
                next += 4
            }

            var offset = 0
            if next < count {
                if has(UInt8(ascii: "Z"), at: next) {
                    guard count == next + 1 else { return nil }
                } else {
                    let plus = has(UInt8(ascii: "+"), at: next)
                    guard plus || has(dash, at: next), count == next + 6, has(colon, at: next + 3),
                          let hours = number(next + 1, 2), let minutes = number(next + 4, 2),
                          hours <= 14, minutes <= 59 else { return nil }
                    offset = (hours * 3600 + minutes * 60) * (plus ? 1 : -1)
                }
            }

            let seconds = daysSince1970(year: year, month: month, day: day) * 86_400
                + hour * 3600 + minute * 60 + second - offset
            return Date(timeIntervalSince1970: Double(seconds) + Double(thousandths) / 1000)
        }
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    /// Days from 1 Jan 1970 in the Gregorian calendar. The year is counted from March, so the leap
    /// day falls at its end.
    static func daysSince1970(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let monthFromMarch = (month + 9) % 12
        let dayOfYear = (153 * monthFromMarch + 2) / 5 + day - 1
        return y * 365 + y / 4 - y / 100 + y / 400 + dayOfYear - 719_468
    }

    /// The formatters: any other form they can read.
    static func slow(_ text: String) -> Date? {
        var value = text.trimmingCharacters(in: .whitespaces)
        if value.isEmpty { return nil }
        if !value.contains("T"), let space = value.firstIndex(of: " ") {
            value.replaceSubrange(space...space, with: "T")
        }
        if let date = read(value) { return date }
        return read(value + "Z")
    }

    private static func read(_ value: String) -> Date? {
        if let date = fractional.date(from: value) { return date }
        return plain.date(from: value)
    }

    /// UTC text with a zone, whole seconds: the form a block's times are sent in.
    static func string(from date: Date) -> String {
        plain.string(from: date)
    }

    /// UTC text with milliseconds ("2027-01-12T08:00:00.250Z"): the form actions carry in `at`,
    /// and the form the server stores. From whole milliseconds since 1970, with the last three
    /// digits written by hand, because a formatter can round a Date one millisecond down.
    static func string(fromMilliseconds milliseconds: Int64) -> String {
        let seconds = Date(timeIntervalSince1970: TimeInterval(milliseconds / 1000))
        return String(plain.string(from: seconds).dropLast()) + String(format: ".%03dZ", Int(milliseconds % 1000))
    }
}

/// Dates as words, in London time. Each formatter is made once: making one costs far more than
/// using it, and rows ask for their dates on every redraw.
enum LondonFormat {
    /// "Thu 3 Dec, 21:14"
    static let dayAndTime = make("EEE d MMM, HH:mm")
    /// "Mon 14 Dec"
    static let weekdayAndDay = make("EEE d MMM")
    /// "Sunday 6 December"
    static let longDay = make("EEEE d MMMM")
    /// "4 Dec"
    static let shortDay = make("d MMM")
    /// "2026-12-04"
    static let dayKey = make("yyyy-MM-dd")

    private static func make(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = DayKey.timeZone
        formatter.dateFormat = format
        return formatter
    }
}

/// The app's day runs 04:00 to 04:00, Europe/London. Day keys are "YYYY-MM-DD".
enum DayKey {
    static let timeZone: TimeZone = TimeZone(identifier: "Europe/London") ?? .gmt

    /// Made once: building a Calendar on every use showed up on Today's render path.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }()

    /// The day key a moment belongs to: before 04:00 it is still the day before. Read off the
    /// London clock, as the server's src/day.js does: taking 4 hours off the moment is an hour out
    /// on the two mornings a year the clocks change.
    static func key(for date: Date) -> String {
        var moment = date
        if calendar.component(.hour, from: date) < 4 {
            moment = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        }
        return dateKey(for: moment)
    }

    /// The date on the London calendar, which turns over at midnight. For birthdays: at 02:00 it is already
    /// theirs, though his own day still has two hours to go.
    static func dateKey(for date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(twoDigits(parts.month ?? 0))-\(twoDigits(parts.day ?? 0))"
    }

    /// By hand, not String(format:): screens ask for the day key many times in one redraw.
    private static func twoDigits(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }

    /// A clock time on a day key, in London time. Hours before 04:00 fall on the next calendar date.
    static func date(day: String, hour: Int, minute: Int) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2] + (hour < 4 ? 1 : 0)
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)
    }

    /// The day key `days` after (or before) another.
    static func key(_ day: String, addingDays days: Int) -> String {
        guard let noon = date(day: day, hour: 12, minute: 0),
              let moved = calendar.date(byAdding: .day, value: days, to: noon) else { return day }
        return key(for: moved)
    }
}
