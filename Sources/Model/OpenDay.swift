import Foundation

/// The day he has open (his rule, 23 Dec 2026). Once today is finished and tomorrow is planned he
/// can press "Start new day" and tomorrow opens there and then. If he does not press, the day
/// turns over by itself at the wake time he set for the new day, or at 04:00 when he set none.
/// The press is the synced setting `open_day`; the server works out the same day by the same rule.
enum OpenDay {
    static let settingKey = "open_day"

    /// The day to show. `wake` is the wake time ("HH:MM") set for the clock's day, if any.
    static func shown(setting: String?, wake: String? = nil, now: Date) -> String {
        let clock = DayKey.key(for: now)
        // Pressed early: tomorrow is already open. Further ahead than that is not a press.
        if setting == DayKey.key(clock, addingDays: 1) { return DayKey.key(clock, addingDays: 1) }
        if setting != clock, let wake, let at = moment(wake, day: clock), now < at {
            return DayKey.key(clock, addingDays: -1)
        }
        return clock
    }

    /// The same, from what the phone has cached.
    static func shown(settings: [Setting], days: [DaySetting], now: Date) -> String {
        let clock = DayKey.key(for: now)
        return shown(setting: settings.first { $0.key == settingKey }?.value,
                     wake: days.first { $0.day == clock }?.wakeTime, now: now)
    }

    /// The day the button opens: the one after the shown day, or the clock's day if that is later.
    static func following(_ shown: String, now: Date) -> String {
        max(DayKey.key(shown, addingDays: 1), DayKey.key(for: now))
    }

    /// Offered when nothing on the open day is left and the next day has a plan, and always while
    /// the old day is only still showing because it is before his wake time.
    static func canStartNew(shown: String, now: Date, anythingLeft: Bool, nextIsPlanned: Bool) -> Bool {
        let clock = DayKey.key(for: now)
        if shown < clock { return true }
        // Never two days ahead of the clock.
        if shown > clock { return false }
        return !anythingLeft && nextIsPlanned
    }

    /// "HH:MM" on a day; nil before 04:00, which still belongs to the day before.
    private static func moment(_ wake: String, day: String) -> Date? {
        let parts = wake.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (4..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return DayKey.date(day: day, hour: parts[0], minute: parts[1])
    }
}
