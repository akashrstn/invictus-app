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

    /// UTC text with a zone, whole seconds.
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
        let parts = calendar.dateComponents([.year, .month, .day], from: moment)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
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
