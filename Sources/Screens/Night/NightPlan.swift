import Foundation

/// The rules behind "Plan tomorrow", kept apart from the views so they can be tested: the hours
/// that can be filled, where one tap puts something, what waits to be placed and in what order,
/// what is left over from today, and whether the server still has to be told.
enum NightPlan {
    static let defaultWake = "08:00"
    static let defaultSleep = "23:00"
    /// How long something gets when nothing says how long it takes (the server's default too).
    static let defaultMinutes = 30

    // MARK: - The hours

    struct Window: Equatable {
        let start: Date
        let end: Date
    }

    /// From wake to sleep ("HH:MM", nil when he set none), never before now. A sleep time after
    /// midnight falls on the same day's night, as the day runs to 04:00.
    static func window(day: String, wake: String? = nil, sleep: String? = nil, now: Date) -> Window {
        let wakes = wake.flatMap { clock($0) }.flatMap { $0.hour < 4 ? nil : DayKey.date(day: day, hour: $0.hour, minute: $0.minute) }
        let start = wakes ?? moment(defaultWake, day: day) ?? now
        let usual = max(moment(defaultSleep, day: day) ?? start, start)
        let sleeps = sleep.flatMap { moment($0, day: day) }
        let end = sleeps.flatMap { $0 > start ? $0 : nil } ?? usual
        return Window(start: max(start, DayMoves.roundedUp(now)), end: end)
    }

    static func moment(_ text: String, day: String) -> Date? {
        clock(text).flatMap { DayKey.date(day: day, hour: $0.hour, minute: $0.minute) }
    }

    private static func clock(_ text: String) -> (hour: Int, minute: Int)? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 2, let hour = parts[0], let minute = parts[1],
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return (hour, minute)
    }

    // MARK: - Where a tap lands

    /// The first free time that is long enough; nil when none is.
    static func firstStart(minutes: Int, window: Window, busy: [DayMoves.Span]) -> Date? {
        DayMoves.nextFree(length: TimeInterval(minutes * 60), from: window.start, busy: busy, latest: window.end)
    }

    /// A routine with a note of its own, not a to-do or a job.
    static func isRoutine(_ block: Block, _ routines: RoutinesPayload) -> Bool {
        block.linkType == "routine" && routines.routine(named: block.link, title: block.title)?.isRoutine == true
    }

    /// Where the server will put a block sent on to `day`: its first free time. Nil when there is no
    /// room, or when that day has it already or gets it by itself (a routine).
    static func opening(for block: Block, on day: String, held: [Block], busy: [DayMoves.Span],
                        routines: RoutinesPayload, times: DayTimes, now: Date) -> DayMoves.Span? {
        if isRoutine(block, routines) { return nil }
        if block.linkType == "routine", held.contains(where: { $0.link == block.link }) { return nil }
        let hours = window(day: day, wake: times.wake(day), sleep: times.sleep(day), now: now)
        guard block.minutes > 0, let start = firstStart(minutes: block.minutes, window: hours, busy: busy) else { return nil }
        return (start: start, end: start.addingTimeInterval(TimeInterval(block.minutes * 60)))
    }

    /// Every free stretch long enough, in time order: the other times to choose from.
    static func openings(minutes: Int, window: Window, busy: [DayMoves.Span]) -> [DayMoves.Span] {
        let length = TimeInterval(minutes * 60)
        var out: [DayMoves.Span] = []
        var cursor = DayMoves.roundedUp(window.start)
        for span in busy.sorted(by: { $0.start < $1.start }) where span.end > cursor {
            if span.start >= window.end { break }
            if span.start.timeIntervalSince(cursor) >= length { out.append((cursor, span.start)) }
            cursor = DayMoves.roundedUp(span.end)
        }
        if window.end.timeIntervalSince(cursor) >= length { out.append((cursor, window.end)) }
        return out
    }

    // MARK: - Fixed events the day does not hold yet

    struct Event: Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
    }

    /// The server puts a day's events on it as fixed blocks when it makes the day. One added since,
    /// or a day not made yet, has none, so those are shown and kept clear of from the event itself.
    /// `held` are the day's fixed blocks. An event before 04:00 belongs to the night before.
    static func missingEvents(_ events: [(title: String, start: String, end: String)], day: String,
                              held: [(title: String, start: Date)]) -> [Event] {
        events.compactMap { event -> Event? in
            guard let from = clock(event.start), from.hour >= 4, let start = moment(event.start, day: day) else { return nil }
            if held.contains(where: { $0.title == event.title && $0.start == start }) { return nil }
            var end = moment(event.end, day: day) ?? start
            if end <= start { end = start.addingTimeInterval(3600) }
            return Event(id: "event:\(day):\(event.start):\(event.title)", title: event.title, start: start, end: end)
        }
    }

    // MARK: - What waits to be placed

    struct ToDo: Equatable {
        let id: String
        let title: String
        /// Day key, if it has one.
        let due: String?
        let rank: String?
    }

    /// Open to-dos with no block yet: the ones due by the planned day first, soonest first, then
    /// the rest in his own order. (A block carries its to-do's title, not its id.)
    static func waiting(_ todos: [ToDo], placedTitles: Set<String>, day: String) -> [ToDo] {
        func key(_ todo: ToDo) -> (String, String, String) {
            let due = todo.due.flatMap { $0 <= day ? $0 : nil }
            // A row not synced yet has no rank: at the end for now, as in the to-do list.
            return (due ?? "9999", todo.rank ?? "~", todo.id)
        }
        return todos.filter { !placedTitles.contains($0.title) }.sorted { key($0) < key($1) }
    }

    // MARK: - Today in review

    struct Past: Equatable, Identifiable {
        let id: String
        let title: String
        let state: String
        let kind: String
        let hasChunk: Bool
        /// A routine or a meal: tomorrow has its own.
        let comesBack: Bool
        /// How long it was.
        var minutes = 0
        /// Its card's board, for the colour.
        var board: String? = nil
        /// The module it is from (Block.place).
        var place: String? = nil

        /// The server moves only a planned block to the next day.
        var canCarry: Bool { state == "planned" && !comesBack }
    }

    /// Today's blocks as done and left over. Fixed events and free time are neither, and what he
    /// took off the day is gone.
    static func review(_ blocks: [Past]) -> (done: [Past], left: [Past]) {
        (blocks.filter { $0.state == "done" },
         blocks.filter { block in
             ["planned", "started"].contains(block.state) && block.kind != "fixed"
                 && (block.kind != "free" || block.hasChunk)
         })
    }

    // MARK: - What the server still needs

    /// Picks from an older build or the week review still have no block. "send_inbox" is what
    /// places a chunk pick (as block "pick:<id>") and turns a wish into an idea.
    static func hasWaitingPicks(_ picks: [(id: String, type: String?)], blockIds: Set<String>, sent: Bool) -> Bool {
        picks.contains { pick in
            switch pick.type {
            case "chunk": return !blockIds.contains("pick:" + pick.id)
            case "wish": return !sent
            default: return false
            }
        }
    }
}
