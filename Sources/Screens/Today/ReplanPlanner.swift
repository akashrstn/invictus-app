import Foundation

/// A new time for each missed block (Akash, 28 and 29 Dec 2026), worked out on the phone so he sees
/// the exact result before he agrees: the next free time today, else the first one tomorrow. Work is
/// never put in the evening. Blocks he is not asked about never move.
struct ReplanPlanner {
    /// A block as the planner needs it: pure values, so tests need no store.
    struct Item: Equatable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var startText: String
        var endText: String
        var state: String
        var isFixed: Bool
        /// Kept out of the evening.
        var isWork = true
        /// Why it has no place on another day (it comes back by itself), or nil.
        var returns: Returns?

        var length: TimeInterval { end.timeIntervalSince(start) }
        var minutes: Int { Int((length / 60).rounded()) }
    }

    enum Returns: Equatable { case routine, meal }

    /// Where a block ends up.
    enum Destination: Equatable {
        case slot(start: Date, end: Date)
        /// Off the day: it comes back by itself.
        case off
        /// No free time today or tomorrow: it stays as it is until he picks one.
        case noRoom
    }

    struct Entry: Equatable, Identifiable {
        var item: Item
        var destination: Destination
        var id: String { item.id }
    }

    /// Another day: its waking hours and the time already taken.
    struct Day {
        var hours: DayMoves.Span
        var busy: [DayMoves.Span]
    }

    /// Slots start on a 5 minute mark.
    static let step: TimeInterval = 5 * 60
    /// The server takes a block at most this many days on.
    static let farthest = 60

    let day: String
    let items: [Item]
    let now: Date
    /// Nothing today may end after this.
    let latestEnd: Date
    /// The blocks to find a time for.
    let asked: Set<String>
    /// The timer that runs, with the time it takes, wherever its block was planned.
    let running: DayMoves.Span?
    /// Any later day, asked for when it is needed.
    let other: (String) -> Day?
    /// The server takes a day and a time for a block sent on; without that it only takes tomorrow's first gap.
    let picksDays: Bool

    /// `now` counts in whole minutes, as the clock on the screen does, so the time he taps is the one it showed.
    init(day: String, items: [Item], now: Date, latestEnd: Date, asked: Set<String>, running: DayMoves.Span? = nil,
         picksDays: Bool = true, other: @escaping (String) -> Day? = { _ in nil }) {
        self.day = day
        self.items = items.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        self.now = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        self.latestEnd = latestEnd
        self.asked = asked
        self.running = running
        self.picksDays = picksDays
        self.other = other
    }

    /// The blocks to find a time for, in his order.
    var affected: [Item] {
        items.filter { asked.contains($0.id) && $0.state == Block.statePlanned && !$0.isFixed }
    }

    /// The first moment a block may start: now, up to the next 5 minute mark.
    var earliest: Date { DayMoves.roundedUp(now) }

    // MARK: - Where they can go

    /// The hours an item may use on a day; nil when none are left, or when it has no business there.
    func hours(for item: Item, on date: String) -> DayMoves.Span? {
        var span: DayMoves.Span
        if date == day {
            span = (start: earliest, end: latestEnd)
        } else {
            guard date > day, item.returns == nil, picksDays || date == DayKey.key(day, addingDays: 1),
                  date <= DayKey.key(day, addingDays: ReplanPlanner.farthest), let there = other(date) else { return nil }
            span = (start: max(there.hours.start, earliest), end: there.hours.end)
        }
        if item.isWork, let evening = DayKey.date(day: date, hour: QuickWhen.eveningHour, minute: 0) { span.end = min(span.end, evening) }
        return span.end.timeIntervalSince(span.start) >= item.length ? span : nil
    }

    /// He may pick a time on this day.
    func canPick(_ item: Item, on date: String) -> Bool { (date == day || picksDays) && hours(for: item, on: date) != nil }

    /// Time that is gone on a day, whatever becomes of the blocks that need a new one.
    private func held(on date: String, without leaving: Set<String>) -> [DayMoves.Span] {
        guard date == day else { return other(date)?.busy ?? [] }
        let blocks = items.filter { !leaving.contains($0.id) && ($0.state == Block.statePlanned || $0.state == Block.stateStarted) }
        return blocks.map { (start: $0.start, end: $0.end) } + (running.map { [$0] } ?? [])
    }

    /// Where a time he picks really lands, clear of what is there. The times only offered to other blocks
    /// are not taken: those find another.
    func landing(_ item: Item, near wanted: Date) -> Date? {
        let date = DayKey.key(for: wanted)
        guard canPick(item, on: date), let hours = hours(for: item, on: date) else { return nil }
        return DayMoves.landing(near: wanted, length: item.length, busy: held(on: date, without: asked.union([item.id])),
                                earliest: hours.start, latest: hours.end)
    }

    /// The first free time from tomorrow's morning on, or today's when `date` is today.
    func first(_ item: Item, on date: String) -> Date? {
        guard let hours = hours(for: item, on: date) else { return nil }
        return DayMoves.nextFree(length: item.length, from: hours.start, busy: held(on: date, without: asked.union([item.id])), latest: hours.end)
    }

    /// A time for each: the first free one in his order, today and then tomorrow. A later, shorter block
    /// may use a gap the ones before it did not fit.
    func preview() -> [Entry] { preview(staying: []) }

    private func preview(staying: Set<String>) -> [Entry] {
        let tomorrow = DayKey.key(day, addingDays: 1)
        var taken = [day: held(on: day, without: asked.subtracting(staying)), tomorrow: held(on: tomorrow, without: [])]
        var entries: [Entry] = []
        for item in affected {
            var place: DayMoves.Span?
            for date in [day, tomorrow] where place == nil {
                guard let hours = hours(for: item, on: date),
                      let start = DayMoves.nextFree(length: item.length, from: hours.start, busy: taken[date] ?? [], latest: hours.end)
                else { continue }
                let slot: DayMoves.Span = (start: start, end: start.addingTimeInterval(item.length))
                taken[date, default: []].append(slot)
                place = slot
            }
            let destination: Destination = place.map { .slot(start: $0.start, end: $0.end) } ?? (item.returns == nil ? .noRoom : .off)
            entries.append(Entry(item: item, destination: destination))
        }
        // One that stays while its old time still runs keeps that time from the others.
        let stuck = Set(entries.filter { $0.destination == .noRoom && $0.item.end > earliest }.map(\.id))
        return stuck.isSubset(of: staying) ? entries : preview(staying: staying.union(stuck))
    }

    // MARK: - In words

    /// Something would change.
    static func canConfirm(_ entries: [Entry]) -> Bool { entries.contains { $0.destination != .noRoom } }

    /// The line Today shows after: "Moved 2 blocks. 1 is for later."
    static func doneLine(_ entries: [Entry]) -> String {
        let off = entries.filter { $0.destination == .off }.count
        let moving = entries.filter { $0.destination != .noRoom }.count - off
        var parts: [String] = []
        if moving > 0 { parts.append("Moved \(moving == 1 ? "1 block" : "\(moving) blocks").") } // in a sentence
        if off > 0 { parts.append("\(off == 1 ? "1 is" : "\(off) are") for later.") } // in a sentence
        return parts.joined(separator: " ")
    }

    /// Why it lands there, when that could surprise him; nil when it simply took the next free time.
    func reason(_ entry: Entry) -> String? {
        switch entry.destination {
        case .slot(let start, _):
            guard DayKey.key(for: start) != day else { return nil }
            let length = ReplanPlanner.lengthText(minutes: entry.item.minutes)
            return "It needs \(length), and no gap that long is left \(entry.item.isWork ? "before your evening" : "today")." // in a sentence
        case .off:
            return entry.item.returns == .meal ? "No room is left today, and tomorrow has its own meals."
                : "No room is left today, and it comes back by itself."
        case .noRoom:
            return "Nothing is free today or tomorrow. Swipe it right to pick a time."
        }
    }

    /// "50 Min", "1 Hr 30 Min".
    static func lengthText(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) Min" }
        return m == 0 ? "\(h) Hr" : "\(h) Hr \(m) Min"
    }

    // MARK: - What is sent

    /// Those still true of the day as it is now: the block is planned, at the time it was missed at. A second
    /// tap on Keep These Times, or one after a change from the laptop, sends nothing for the others.
    static func standing(_ entries: [Entry], in blocks: [Block]) -> [Entry] {
        entries.filter { entry in
            blocks.contains {
                $0.id == entry.id && $0.state == Block.statePlanned && $0.startAt == entry.item.startText && $0.endAt == entry.item.endText
            }
        }
    }

    /// The changes, in the order the server needs them: blocks that go to another day first, so their time
    /// is free for the ones that move within this one.
    func drafts(_ entries: [Entry], newId: () -> String = { UUID().uuidString.lowercased() }) -> [ActionDraft] {
        var first: [ActionDraft] = [], moves: [[String: Any]] = []
        func move(_ entry: Entry, _ choice: String) -> [String: Any] {
            ["block_id": entry.item.id, "choice": choice, "seen_start_at": entry.item.startText, "seen_end_at": entry.item.endText]
        }
        for entry in entries {
            switch entry.destination {
            case .noRoom: continue
            case .off: moves.append(move(entry, "later"))
            case let .slot(start, end):
                if DayKey.key(for: start) == day {
                    var now = move(entry, "now")
                    now["start_at"] = ISOTime.string(from: start)
                    now["end_at"] = ISOTime.string(from: end)
                    moves.append(now)
                } else {
                    first.append(.missedTomorrow(entry.item.id, newBlockId: newId(), shown: (start: start, end: end), exact: picksDays))
                }
            }
        }
        return first + (moves.isEmpty ? [] : [.replanBlocks(day: day, moves: moves)])
    }
}

extension ReplanPlanner.Item {
    init?(_ block: Block, isRoutine: Bool = false) {
        guard let start = block.start, let end = block.end else { return nil }
        self.init(id: block.id, title: block.title, start: start, end: end,
                  startText: block.startAt, endText: block.endAt, state: block.state, isFixed: block.kind == "fixed",
                  isWork: block.isWork(isRoutine: isRoutine),
                  returns: block.linkType == "recipe" ? .meal : (isRoutine ? .routine : nil))
    }
}

extension Block {
    /// Work, for keeping it out of the evening: studying, applications, and any job that is not a routine,
    /// a meal, the gym or something he enjoys.
    func isWork(isRoutine: Bool) -> Bool {
        if isRoutine || linkType == "recipe" || linkType == "split" { return false }
        switch board {
        case "education", "applications": return true
        case "interests", "adventures": return false
        default: return kind == "study" || kind == "life"
        }
    }
}

extension ReplanPlanner {
    /// The planner for a day's cached blocks. Today ends at midnight, or at his bedtime when that is
    /// later; once both have gone, at the day's own end at 04:00. A time is found for what he missed, and
    /// `withWaiting` also for what waits behind the block he is still on.
    static func forDay(_ blocks: [Block], day: String, now: Date, bedtime: Date? = nil, timer: FocusTimerState? = nil,
                       withWaiting: Bool = false, isRoutine: (Block) -> Bool = { _ in false }, picksDays: Bool = true,
                       other: @escaping (String) -> Day? = { _ in nil }) -> ReplanPlanner {
        let held = blocks.filter { $0.day == day }
        let items = held.compactMap { Item($0, isRoutine: isRoutine($0)) }
        let summary = NowSummary.make(held, now: now, timer: timer)
        let asked = Set(summary.missed + (withWaiting ? summary.waiting : []))
        let running: DayMoves.Span? = timer.map { (start: $0.startedAt, end: DayMoves.roundedUp($0.end(at: now))) }
        // Hours before 04:00 belong to the day key, so 00:00 is the midnight that ends it.
        let midnight = DayKey.date(day: day, hour: 0, minute: 0) ?? now.addingTimeInterval(24 * 3600)
        let end = QuickWhen.end(of: day, after: now)
        let usual = min(max(midnight, bedtime ?? midnight), end)
        return ReplanPlanner(day: day, items: items, now: now, latestEnd: max(now < usual ? usual : end, now),
                             asked: asked, running: running, picksDays: picksDays, other: other)
    }
}
