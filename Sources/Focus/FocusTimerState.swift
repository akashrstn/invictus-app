import Foundation

/// A running focus timer: when it started, how long it was planned for and how much +25 added.
/// Pure and Codable: the controller saves it so a relaunch shows the same timer.
struct FocusTimerState: Codable, Equatable {
    /// The timer's id, made on the phone: `start_timer` sends it, `extend_timer` and
    /// `stop_timer` name it as `timer_id`.
    var id: String
    var blockId: String?
    var title: String
    var firstStep: String?
    /// The block's area (BlockArea's raw value).
    var area: String
    /// The area colour as "#RRGGBB", for the Live Activity.
    var areaHex: String
    var startedAt: Date
    var plannedMinutes: Int
    var extendedMinutes: Int
    /// Opened on a block that had already run over, so the server has not been told: a timer that begins
    /// after its block's end would count as extra time. +25 min tells it. Nil in older saves.
    var isUntold: Bool? = nil

    static let extendStep = 25
    static let defaultMinutes = 25

    var totalMinutes: Int { plannedMinutes + extendedMinutes }

    var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(totalMinutes * 60)) }

    /// The time it takes, which is not free for anything else.
    var span: DayMoves.Span { (start: startedAt, end: endsAt) }

    /// Seconds left, never below 0.
    func remaining(at date: Date) -> TimeInterval {
        max(0, endsAt.timeIntervalSince(date))
    }

    /// "24:37", or "1:05:00" from an hour up; "0:00" once the time is up.
    func clockLeft(at date: Date) -> String {
        let total = Int(max(0, remaining(at: date)).rounded(.up))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Whole minutes left, a part minute counting as one.
    func minutesLeft(at date: Date) -> Int {
        let seconds = remaining(at: date)
        if seconds <= 0 { return 0 }
        return Int((seconds / 60).rounded(.up))
    }

    /// What VoiceOver reads for the dial: "1 minute left, until 10:00".
    func spokenLeft(at date: Date) -> String {
        if isOver(at: date) { return "Time is up" } // spoken
        let minutes = minutesLeft(at: date)
        return "\(minutes) \(minutes == 1 ? "minute" : "minutes") left, until \(TimelineLayout.clock(endsAt))" // spoken
    }

    /// How much of the time has gone, 0 at the start to 1 at the end, clamped.
    func progress(at date: Date) -> Double {
        let total = endsAt.timeIntervalSince(startedAt)
        guard total > 0 else { return 1 }
        let gone = date.timeIntervalSince(startedAt) / total
        return min(1, max(0, gone))
    }

    /// What the ring shows: the part still left, 1 down to 0.
    func fractionLeft(at date: Date) -> Double {
        1 - progress(at: date)
    }

    func isOver(at date: Date) -> Bool {
        date >= endsAt
    }

    /// Adds minutes and returns how many were added. Once the time is up they count from now, so
    /// +25 always gives 25 minutes: the overrun is added too.
    @discardableResult
    mutating func extend(by minutes: Int, at date: Date? = nil) -> Int {
        var added = max(0, minutes)
        if let date, isOver(at: date) {
            added += Int((date.timeIntervalSince(endsAt) / 60).rounded(.up))
        }
        extendedMinutes += added
        return added
    }

    /// The minutes a timer for a block runs: what is left of the block while it is on, else its
    /// whole length; 25 when its times cannot be read.
    static func plannedMinutes(blockStart: Date?, blockEnd: Date?, now: Date) -> Int {
        guard let blockStart, let blockEnd, blockEnd > blockStart else { return defaultMinutes }
        if blockStart <= now && now < blockEnd {
            return max(1, Int((blockEnd.timeIntervalSince(now) / 60).rounded(.up)))
        }
        return max(1, Int((blockEnd.timeIntervalSince(blockStart) / 60).rounded()))
    }

    /// What the Live Activity shows.
    var activityState: FocusActivityAttributes.ContentState {
        FocusActivityAttributes.ContentState(startedAt: startedAt, endsAt: endsAt, title: title,
                                             firstStep: firstStep, areaHex: areaHex,
                                             extendedMinutes: extendedMinutes)
    }
}
