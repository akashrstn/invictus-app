import Foundation

/// When a quick add goes on the day. Only times here, no store and no views, so it can be tested
/// anywhere; the phone's blocks come in as the time each day has taken (QuickAdd.swift).
/// "Today" is always the day he has open (OpenDay), which can already be tomorrow by the clock.
enum QuickWhen: String, CaseIterable, Identifiable {
    case none, next, later, tomorrow, pick
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "No Time"
        case .next: return "Next Free Time"
        case .later: return "This Evening"
        case .tomorrow: return "Tomorrow"
        case .pick: return "Pick a Time"
        }
    }

    /// When his morning starts on a day, "HH:MM", if he set one.
    typealias Morning = (_ day: String) -> String?
    static let noMorning: Morning = { _ in nil }
    /// "Tomorrow" starts here on a day with no wake time.
    static let usualMorning = (hour: 9, minute: 0)
    /// His evening starts at 19:00 (Akash, 29 Dec 2026).
    static let eveningHour = 19

    /// The start this comes to for something `minutes` long; nil when there is no room.
    /// "This evening" is from 19:00, "Tomorrow" from the morning of the day after the open one.
    func start(minutes: Int, picked: Date, today: String, now: Date, morning: Morning = QuickWhen.noMorning,
               busy: (String) -> [DayMoves.Span]) -> Date? {
        let length = TimeInterval(minutes * 60)
        func free(from: Date, day: String) -> Date? {
            DayMoves.nextFree(length: length, from: max(from, QuickWhen.earliest(on: day, now: now)), busy: busy(day),
                              latest: QuickWhen.end(of: day, after: from))
        }
        switch self {
        case .none:
            return nil
        case .next:
            return free(from: QuickWhen.opening(of: today, now: now, morning: morning), day: today)
        case .later:
            guard let evening = DayKey.date(day: today, hour: QuickWhen.eveningHour, minute: 0) else { return nil }
            return free(from: evening, day: today)
        case .tomorrow:
            let day = DayKey.key(today, addingDays: 1)
            return free(from: QuickWhen.opening(of: day, now: now, morning: morning), day: day)
        case .pick:
            let day = DayKey.key(for: picked)
            return DayMoves.landing(near: picked, length: length, busy: busy(day),
                                    earliest: QuickWhen.earliest(on: day, now: now),
                                    latest: QuickWhen.end(of: day, after: now))
        }
    }

    /// The first moment to offer on a day: now, or its morning when the day has not begun yet
    /// (tomorrow, or a day he opened the evening before).
    static func opening(of day: String, now: Date, morning: Morning = QuickWhen.noMorning) -> Date {
        guard DayKey.key(for: now) < day else { return now }
        let at = clock(morning(day)) ?? usualMorning
        return max(DayKey.date(day: day, hour: at.hour, minute: at.minute) ?? now, now)
    }

    /// The first moment a block can have on a day: never before the day's own 04:00 (a day opened the
    /// evening before does not reach back into tonight), and a minute from now, so it is not in the
    /// past by the time the server reads it.
    static func earliest(on day: String, now: Date) -> Date {
        let soon = now.addingTimeInterval(60)
        return max(soon, DayKey.date(day: day, hour: 4, minute: 0) ?? soon)
    }

    /// The clock time of `picked`, on a day: a time picker keeps the date it was given, which is the
    /// wrong one either side of midnight.
    static func clockTime(of picked: Date, on day: String) -> Date {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: picked)
        return DayKey.date(day: day, hour: parts.hour ?? 0, minute: parts.minute ?? 0) ?? picked
    }

    /// The app's day ends at 04:00.
    static func end(of day: String, after: Date) -> Date {
        DayKey.date(day: DayKey.key(day, addingDays: 1), hour: 4, minute: 0) ?? after
    }

    /// "07:30" as numbers; nil before 04:00, which still belongs to the day before.
    private static func clock(_ text: String?) -> (hour: Int, minute: Int)? {
        let parts = (text ?? "").split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (4..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }

    // MARK: - In words

    /// "Today, 15:45 to 16:15"
    static func span(_ start: Date, minutes: Int, today: String) -> String {
        let end = start.addingTimeInterval(TimeInterval(minutes * 60))
        return "\(dayName(DayKey.key(for: start), today: today)), \(format(start, "HH:mm")) to \(format(end, "HH:mm"))"
    }

    /// "Call mum is on tomorrow at 14:30"
    static func added(_ title: String, start: Date, today: String) -> String {
        let day = dayName(DayKey.key(for: start), today: today)
        let relative = day == "Today" || day == "Tomorrow"
        return "\(title) is on \(relative ? day.lowercased() : day) at \(format(start, "HH:mm"))."
    }

    /// "No room left today"
    func noRoom(picked: Date, today: String) -> String {
        let day: String
        switch self {
        case .none, .next, .later: day = today
        case .tomorrow: day = DayKey.key(today, addingDays: 1)
        case .pick: day = DayKey.key(for: picked)
        }
        let name = QuickWhen.dayName(day, today: today)
        return name == "Today" || name == "Tomorrow" ? "No Room Left \(name)" : "No Room Left on \(name)"
    }

    /// Why a picked time landed somewhere else; nil when it did not.
    func moved(from picked: Date, to start: Date, now: Date) -> String? {
        guard self == .pick, abs(start.timeIntervalSince(picked)) >= DayMoves.step else { return nil }
        return picked < now.addingTimeInterval(60) ? "That time has passed, so this is the nearest free time."
            : "Something is already there, so this is the nearest free time."
    }

    private static func dayName(_ day: String, today: String) -> String {
        if day == today { return "Today" }
        if day == DayKey.key(today, addingDays: 1) { return "Tomorrow" }
        guard let noon = DayKey.date(day: day, hour: 12, minute: 0) else { return day }
        return format(noon, "EEE d MMM")
    }

    private static let formatters: [String: DateFormatter] = {
        var made: [String: DateFormatter] = [:]
        for pattern in ["HH:mm", "EEE d MMM"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_GB")
            formatter.timeZone = DayKey.timeZone
            formatter.dateFormat = pattern
            made[pattern] = formatter
        }
        return made
    }()

    private static func format(_ date: Date, _ pattern: String) -> String {
        formatters[pattern]?.string(from: date) ?? ""
    }
}
