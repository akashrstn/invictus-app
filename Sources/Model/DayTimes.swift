import Foundation

/// When he gets up and goes to bed, per day (his rule, 23 Dec 2026: he sets both, and can change
/// them at any time; the plan follows). Pure rules, no store and no views. Times are "HH:MM" on the
/// London clock, as the server keeps them (its table `day_settings`; nil means the usual time).
struct DayTimes: Equatable {
    /// The usual times, from the Rhythm note: the server sends them with every sync as settings.
    static let usualWakeKey = "rhythm_wake"
    static let usualSleepKey = "rhythm_sleep"
    static let step = 5

    struct Saved: Equatable {
        var wake: String?
        var sleep: String?
    }

    /// What he set himself, by day key.
    var saved: [String: Saved] = [:]
    var usualWake: String?
    var usualSleep: String?

    /// An older server sends neither usual times nor set ones: the controls stay hidden.
    var isSupported: Bool { usualWake != nil || usualSleep != nil || !saved.isEmpty }

    func wake(_ day: String) -> String? { saved[day]?.wake ?? usualWake }
    func sleep(_ day: String) -> String? { saved[day]?.sleep ?? usualSleep }
    /// He has set at least one of the day's times himself.
    func isSet(_ day: String) -> Bool { saved[day]?.wake != nil || saved[day]?.sleep != nil }

    func wakeDate(_ day: String) -> Date? { DayTimes.wakeDate(day: day, wake: wake(day)) }
    func sleepDate(_ day: String) -> Date? { DayTimes.sleepDate(day: day, sleep: sleep(day), wake: wake(day)) }

    // MARK: - Clock text

    /// Minutes after midnight for "HH:MM"; nil for anything else.
    static func minutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy { ("0"..."9").contains($0) } }),
              let hour = Int(parts[0]), let minute = Int(parts[1]), hour < 24, minute < 60 else { return nil }
        return hour * 60 + minute
    }

    static func text(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60)
    }

    // MARK: - On a day

    static func wakeDate(day: String, wake: String?) -> Date? {
        guard let at = minutes(wake) else { return nil }
        return DayKey.date(day: day, hour: at / 60, minute: at % 60)
    }

    /// Bedtime of a planning day: the first time that clock comes round after waking, so 00:30 is
    /// on the next calendar date (the server's rule too).
    static func sleepDate(day: String, sleep: String?, wake: String?) -> Date? {
        guard let at = minutes(sleep) else { return nil }
        let onNextDate = at >= 4 * 60 && (minutes(wake).map { at <= $0 } ?? false)
        return DayKey.date(day: onNextDate ? DayKey.key(day, addingDays: 1) : day, hour: at / 60, minute: at % 60)
    }

    /// The date a bedtime falls on from midnight: "Early Tuesday" for 00:30 at the end of Monday
    /// (Akash, 28 Dec 2026). Nil on the day's own date. `short` for "Tue".
    static func earlyName(day: String, sleep: String?, wake: String?, short: Bool = false) -> String? {
        guard let at = minutes(sleep),
              at < 4 * 60 || (minutes(wake).map { at <= $0 } ?? false) else { return nil }
        let name = TodayView.weekday(dayKey: DayKey.key(day, addingDays: 1))
        return short ? String(name.prefix(3)) : "Early \(name)"
    }

    func earlyName(_ day: String, short: Bool = false) -> String? {
        DayTimes.earlyName(day: day, sleep: sleep(day), wake: wake(day), short: short)
    }

    /// Why a pair cannot be saved, or nil. A day runs from 04:00 to 04:00: waking before that would fall
    /// at the end of it, and the server refuses a bedtime that is not after waking and by 04:00.
    static func problem(wake: String?, sleep: String?) -> String? {
        if let at = minutes(wake), at < 4 * 60 { return "A day starts at 04:00, so pick 04:00 or later." }
        if let wake, wake == sleep { return "Wake up and sleep can't be the same time." }
        if let up = minutes(wake), let bed = minutes(sleep), bed > 4 * 60, bed < up {
            return "A day ends at 04:00, so pick a sleep time up to then."
        }
        return nil
    }

    /// Whether a new wake time for `day` would put yesterday back on Today, though this day has already
    /// begun (OpenDay). The server keeps the day open then, and so must the phone.
    static func wouldClose(_ day: String, before: String?, after: String?, setting: String?, now: Date) -> Bool {
        day == DayKey.key(for: now) && OpenDay.shown(setting: setting, wake: before, now: now) == day
            && OpenDay.shown(setting: setting, wake: after, now: now) != day
    }

    /// The day whose waking "Wake Up" on Today is about. From noon today's is behind him, and what he
    /// sets then is tomorrow's (Akash, 29 Dec 2026: he set 09:00 in the evening and tomorrow stayed at 08:00).
    static func wakeDay(on day: String, now: Date) -> String {
        guard let noon = DayKey.date(day: day, hour: 12, minute: 0), now >= noon else { return day }
        return DayKey.key(day, addingDays: 1)
    }

    // MARK: - Hours of sleep

    /// The minutes between going to bed at the end of `day` and waking on the next one. Nil when a
    /// time is missing or the two do not make a night.
    func sleepMinutes(after day: String) -> Int? {
        guard let bed = sleepDate(day), let up = wakeDate(DayKey.key(day, addingDays: 1)) else { return nil }
        let length = Int((up.timeIntervalSince(bed) / 60).rounded())
        return (1...16 * 60).contains(length) ? length : nil
    }

    /// "Bed 21:00 tonight, 11 h of sleep": the night these times are about, by its other end, which is
    /// not one of the day's own two times. Until he is up it is the night before the day; once he is,
    /// the one that ends it.
    func sleepLine(for day: String, now: Date) -> String? {
        guard let length = sleepLength(for: day, now: now) else { return nil }
        let night = night(for: day, now: now), isTonight = night == DayKey.key(for: now)
        let end: String
        if night == day {
            guard let up = wake(DayKey.key(day, addingDays: 1)) else { return nil }
            end = "Up \(up) \(isTonight ? "Tomorrow" : "Next Day")"
        } else {
            guard let bed = sleep(night) else { return nil }
            end = "Bed \(bed) \(isTonight ? "Tonight" : "Night Before")"
        }
        return "\(end), \(length) of Sleep"
    }

    /// The same for the night that ends `day`.
    func sleepLine(after day: String, now: Date) -> String? {
        sleepMinutes(after: day).map {
            "\(DayTimes.lengthText($0)) of Sleep \(day == DayKey.key(for: now) ? "Tonight" : "That Night")"
        }
    }

    /// Under the bedtime wheel: which date it is once past midnight, and the sleep it leaves.
    func bedLine(_ day: String, now: Date) -> String? {
        let parts = [earlyName(day), sleepLine(after: day, now: now)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Only the "8 h" of it.
    func sleepLength(for day: String, now: Date) -> String? {
        guard wakeDate(day) != nil else { return nil }
        return sleepMinutes(after: night(for: day, now: now)).map { DayTimes.lengthText($0) }
    }

    private func night(for day: String, now: Date) -> String {
        guard let up = wakeDate(day), now < up else { return day }
        return DayKey.key(day, addingDays: -1)
    }

    static func lengthText(_ minutes: Int) -> String {
        ReplanPlanner.lengthText(minutes: minutes)
    }

    // MARK: - In the morning

    /// The morning card shows on the clock's own day, from 04:00 to noon, until he answers it.
    static func asksInMorning(day: String, now: Date, answered: String?) -> Bool {
        guard day == DayKey.key(for: now), answered != day,
              let noon = DayKey.date(day: day, hour: 12, minute: 0) else { return false }
        return now < noon
    }

    /// "I'm up now" as a wake time. Rounded down: a wake time still to come would put yesterday
    /// back on Today until it passed (OpenDay).
    static func upNow(_ now: Date) -> String {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: now)
        return text((parts.hour ?? 0) * 60 + (parts.minute ?? 0) / step * step)
    }

    // MARK: - What no longer fits

    /// A block as the overflow rule needs it.
    struct Item: Equatable {
        let id: String
        let start: Date
        let end: Date
        /// Planned and not fixed: only these can go elsewhere.
        let movable: Bool
    }

    /// The blocks still to come that end after bedtime, in time order. Worked out from the synced day,
    /// so it survives a relaunch (the server does the same on the laptop).
    func overflow(_ items: [Item], day: String, now: Date) -> [String] {
        guard let bed = sleepDate(day) else { return [] }
        return items.filter { $0.movable && $0.end > bed && $0.end > now }
            .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
            .map(\.id)
    }

    /// Remembers "Keep" for a block: a different bedtime asks again.
    func keepKey(_ id: String, day: String) -> String { "\(day) \(sleep(day) ?? "") \(id)" }

    // MARK: - Bedtime

    static let nudgeLead: TimeInterval = 60 * 60

    /// An hour before bed on each day he set a sleep time for, still ahead, nearest first. The usual
    /// time alone gives no reminder.
    func nudges(after now: Date) -> [(day: String, at: Date)] {
        saved.compactMap { day, times -> (day: String, at: Date)? in
            guard times.sleep != nil, let bed = sleepDate(day) else { return nil }
            let at = bed.addingTimeInterval(-DayTimes.nudgeLead)
            return at > now ? (day, at) : nil
        }
        .sorted { $0.at < $1.at }
    }
}

/// What happens to a block that no longer fits before bed.
enum OverflowChoice: String, CaseIterable, Identifiable {
    case tomorrow, off, keep

    var id: String { rawValue }

    /// `nextDay` is "tomorrow", or the weekday when the day is itself still ahead.
    func title(nextDay: String = "tomorrow") -> String {
        switch self {
        case .tomorrow: return nextDay.titled
        case .off: return "Not Needed"
        case .keep: return "Keep"
        }
    }

    /// A routine comes round by itself, so sending it to tomorrow would put it there twice (the server
    /// names its blocks "routine:<day>:<name>").
    static func options(_ id: String) -> [OverflowChoice] { id.hasPrefix("routine:") ? [.off, .keep] : allCases }

    /// What is chosen before he touches it.
    static func suggested(_ id: String) -> OverflowChoice { options(id)[0] }

    /// The one button's label: "Move 2, take 1 off".
    static func confirmTitle(_ choices: [OverflowChoice], nextDay: String = "tomorrow") -> String {
        let moved = choices.filter { $0 == .tomorrow }.count, off = choices.filter { $0 == .off }.count
        func blocks(_ count: Int) -> String { count == 1 ? "1 Block" : "\(count) Blocks" }
        if moved > 0, off > 0 { return "Move \(moved), Take \(off) Off" }
        if moved > 0 { return "Move \(blocks(moved)) to \(nextDay.titled)" }
        if off > 0 { return "Take \(blocks(off)) Off" }
        return choices.count == 1 ? "Keep It" : "Keep Them All"
    }

    /// Afterwards: "2 blocks moved to tomorrow". Nil when all stay.
    static func doneLine(_ choices: [OverflowChoice], nextDay: String = "tomorrow") -> String? {
        let moved = choices.filter { $0 == .tomorrow }.count, off = choices.filter { $0 == .off }.count
        if moved > 0, off > 0 { return "\(moved) Moved to \(nextDay.titled), \(off) Taken Off" }
        if moved > 0 { return moved == 1 ? "1 Block Moved to \(nextDay.titled)" : "\(moved) Blocks Moved to \(nextDay.titled)" }
        if off > 0 { return off == 1 ? "1 Block Taken Off the Day" : "\(off) Blocks Taken Off the Day" }
        return nil
    }
}
