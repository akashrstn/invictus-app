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
    /// The area colour as "#RRGGBB".
    var areaHex: String
    var startedAt: Date
    var plannedMinutes: Int
    var extendedMinutes: Int
    /// Opened on a block that had already run over, so the server has not been told: a timer that begins
    /// after its block's end would count as extra time. +25 min tells it. Nil in older saves. False: a
    /// server that counts it itself was told, and until it answers the time left here is a guess.
    var isUntold: Bool? = nil
    /// It stands still from here. Nil in older saves, as the two below.
    var pausedAt: Date? = nil
    /// Begun elsewhere: the server's times are the truth.
    var isFromServer: Bool? = nil
    /// The server has named this id.
    var isKnown: Bool? = nil

    static let extendStep = 25
    static let defaultMinutes = 25

    var totalMinutes: Int { plannedMinutes + extendedMinutes }

    var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(totalMinutes * 60)) }

    /// When it will be over, for planning around it: a paused one still needs all its time left.
    func end(at now: Date) -> Date {
        pausedAt == nil ? endsAt : now.addingTimeInterval(remaining(at: now))
    }

    /// The time it takes, which is not free for anything else.
    func span(at now: Date) -> DayMoves.Span { (start: startedAt, end: end(at: now)) }

    /// Seconds left, never below 0.
    func remaining(at date: Date) -> TimeInterval {
        max(0, endsAt.timeIntervalSince(pausedAt ?? date))
    }

    /// "24:37", or "1:05:00" from an hour up; "0:00" once the time is up.
    func clockLeft(at date: Date) -> String {
        CardTime.countdown(remaining(at: date))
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
        let left = "\(minutes) \(minutes == 1 ? "minute" : "minutes") left" // spoken
        return pausedAt == nil ? "\(left), until \(TimelineLayout.clock(endsAt))" : "Paused, \(left)" // spoken
    }

    /// How much of the time has gone, 0 at the start to 1 at the end, clamped.
    func progress(at date: Date) -> Double {
        let total = endsAt.timeIntervalSince(startedAt)
        guard total > 0 else { return 1 }
        let gone = (pausedAt ?? date).timeIntervalSince(startedAt) / total
        return min(1, max(0, gone))
    }

    /// What the ring shows: the part still left, 1 down to 0.
    func fractionLeft(at date: Date) -> Double {
        1 - progress(at: date)
    }

    /// Never while it is paused.
    func isOver(at date: Date) -> Bool {
        pausedAt == nil && date >= endsAt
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
}
