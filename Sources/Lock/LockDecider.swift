import Foundation

/// The 22:00 lock as a pure function: the Swift mirror of the server's `src/lock.js`, tested
/// against the same table (Fixtures/lock-cases.json). No clock reads and no I/O: the caller
/// passes the local time (or a moment, read on the app's Europe/London clock) and the inputs.
enum LockScreen: String, CaseIterable, Equatable {
    case normal = "normal"
    case nightLocked = "night_locked"
    case weekThenNight = "week_then_night"
    case normalTomorrowShown = "normal_tomorrow_shown"
    case normalMorningPlanning = "normal_morning_planning"
    case runningOnly = "running_only"
    case morningPlanning = "morning_planning"

    /// The table row this screen belongs to.
    var row: Int {
        switch self {
        case .normal: return 1
        case .nightLocked: return 2
        case .weekThenNight: return 3
        case .normalTomorrowShown: return 4
        case .normalMorningPlanning: return 5
        case .runningOnly: return 6
        case .morningPlanning: return 7
        }
    }

    /// The tab bar is hidden (the + stays) on the locked screens and while only the running
    /// timer or gym session may show.
    var hidesTabBar: Bool {
        switch self {
        case .nightLocked, .weekThenNight, .runningOnly: return true
        default: return false
        }
    }

    /// The lock owns the screen: a block push lands here and does not start a timer.
    var holdsScreen: Bool {
        self == .nightLocked || self == .weekThenNight
    }
}

/// What the lock decides from. Offline is not an input: it never changes the screen.
struct LockInputs: Equatable {
    var planForTargetDay: Bool
    var skipLogged: Bool
    var timerOrGymRunning: Bool
    var sunday: Bool
    var weekDone: Bool
    var planForToday: Bool

    init(planForTargetDay: Bool = false, skipLogged: Bool = false, timerOrGymRunning: Bool = false,
         sunday: Bool = false, weekDone: Bool = false, planForToday: Bool = false) {
        self.planForTargetDay = planForTargetDay
        self.skipLogged = skipLogged
        self.timerOrGymRunning = timerOrGymRunning
        self.sunday = sunday
        self.weekDone = weekDone
        self.planForToday = planForToday
    }

    /// The table's snake_case keys, all six required as booleans; other keys (time, online, ...)
    /// are ignored. Nil when a flag is missing or not a boolean. Used by `-lockInputs <json>`.
    static func fromJSON(_ text: String) -> LockInputs? {
        struct Flags: Decodable {
            let planForTargetDay: Bool
            let skipLogged: Bool
            let timerOrGymRunning: Bool
            let sunday: Bool
            let weekDone: Bool
            let planForToday: Bool
        }
        guard let data = text.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let flags = try? decoder.decode(Flags.self, from: data) else { return nil }
        return LockInputs(planForTargetDay: flags.planForTargetDay, skipLogged: flags.skipLogged,
                          timerOrGymRunning: flags.timerOrGymRunning, sunday: flags.sunday,
                          weekDone: flags.weekDone, planForToday: flags.planForToday)
    }
}

struct LockDecision: Equatable {
    let screen: LockScreen
    var row: Int { screen.row }
}

enum LockDecider {
    struct BadTime: Error, Equatable {
        let text: String
    }

    /// Minutes since midnight for "HH:MM" (00:00 to 23:59, two digits each); nil otherwise.
    static func minutes(of time: String) -> Int? {
        let chars = Array(time)
        guard chars.count == 5, chars[2] == ":" else { return nil }
        let digits = [chars[0], chars[1], chars[3], chars[4]]
        guard digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let hour = Int(String(chars[0...1])), let minute = Int(String(chars[3...4])),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    /// The night runs 22:00 to 03:59.
    static func isNight(minutes: Int) -> Bool {
        minutes >= 22 * 60 || minutes < 4 * 60
    }

    /// The table, first match wins (as on the server): at night a plan for the target day
    /// (row 4) beats a logged skip (row 5), which beats a running timer (row 6), which beats an
    /// unfinished Sunday week (row 3); otherwise the night screen (row 2). By day a plan for today
    /// gives normal tabs (row 1), none the morning planning screen (row 7).
    static func decide(time: String, inputs: LockInputs) throws -> LockDecision {
        guard let minutes = minutes(of: time) else { throw BadTime(text: time) }
        return decide(minutes: minutes, inputs: inputs)
    }

    static func decide(minutes: Int, inputs: LockInputs) -> LockDecision {
        let screen: LockScreen
        if !isNight(minutes: minutes) {
            screen = inputs.planForToday ? .normal : .morningPlanning
        } else if inputs.planForTargetDay {
            screen = .normalTomorrowShown
        } else if inputs.skipLogged {
            screen = .normalMorningPlanning
        } else if inputs.timerOrGymRunning {
            screen = .runningOnly
        } else if inputs.sunday && !inputs.weekDone {
            screen = .weekThenNight
        } else {
            screen = .nightLocked
        }
        return LockDecision(screen: screen)
    }

    /// The same decision at a moment, read on the app's Europe/London clock.
    static func decide(now: Date, inputs: LockInputs) -> LockDecision {
        decide(minutes: clockMinutes(at: now), inputs: inputs)
    }

    /// Local minutes since midnight at a moment.
    static func clockMinutes(at date: Date) -> Int {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// "HH:MM" at a moment, local time.
    static func clockText(at date: Date) -> String {
        let minutes = clockMinutes(at: date)
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// The day that follows tonight: the day after today's day key (which holds until 04:00).
    static func targetDay(now: Date) -> String {
        DayKey.key(DayKey.key(for: now), addingDays: 1)
    }

    /// True when the day key is a Sunday, so Sunday night includes Monday's small hours.
    static func isSunday(dayKey: String) -> Bool {
        guard let noon = DayKey.date(day: dayKey, hour: 12, minute: 0) else { return false }
        return DayKey.calendar.component(.weekday, from: noon) == 1
    }
}
