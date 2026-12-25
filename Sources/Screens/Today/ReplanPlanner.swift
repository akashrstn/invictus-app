import Foundation

/// His per-block replan (3 Dec 2026), worked out on the phone so the sheet can show the exact
/// result before one confirm: each missed block gets Now (the next free time from now, in his
/// order), Later (off today; a board chunk is offered again the next night) or Keep (stays at
/// its planned time). Blocks he is not asked about never move. The server checks the same
/// result (`replan_blocks`) and refuses all of it if the day changed meanwhile.
enum ReplanChoice: String, CaseIterable, Identifiable {
    case now, later, keep
    var id: String { rawValue }

    var title: String {
        switch self {
        case .now: return "Now"
        case .later: return "Later"
        case .keep: return "Keep"
        }
    }
}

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
        var onBoard: Bool
        /// A to-do or a routine: taken off, it is still on its list.
        var isListed = false

        var length: TimeInterval { end.timeIntervalSince(start) }
        var minutes: Int { Int((length / 60).rounded()) }
    }

    /// Where a block ends up.
    enum Destination: Equatable {
        /// Now: today, at this slot.
        case slot(start: Date, end: Date)
        /// Now was chosen but nothing fits before the day ends.
        case noRoom
        /// Later: off today; `onBoard` says whether a board chunk comes back the next night.
        case off(onBoard: Bool)
        /// Keep: where it was.
        case stays
    }

    struct Entry: Equatable, Identifiable {
        var item: Item
        var choice: ReplanChoice
        var destination: Destination
        var id: String { item.id }
    }

    /// Slots start on a 5 minute mark.
    static let step: TimeInterval = 5 * 60

    let items: [Item]
    let now: Date
    /// No Now slot may end after this (the app keeps to midnight; the server allows 04:00).
    let latestEnd: Date
    /// Asked about, but on now and not started: they stay unless he says otherwise.
    let onNow: Set<String>
    /// The ones Today calls missed; nil: all it asks about.
    let missed: Set<String>?
    /// The timer that runs, with the time it takes, wherever its block was planned.
    let running: Running?

    struct Running: Equatable {
        let title: String
        let start: Date
        let end: Date
    }

    /// `now` counts in whole minutes, as the sheet's clock does, so the slot he taps is the one it showed.
    init(items: [Item], now: Date, latestEnd: Date, onNow: Set<String> = [], missed: Set<String>? = nil,
         running: Running? = nil) {
        self.items = items.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        self.now = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        self.latestEnd = latestEnd
        self.onNow = onNow
        self.missed = missed
        self.running = running
    }

    /// The blocks to ask about: planned (not started, not finished), not fixed, and their start
    /// has passed, so they were missed or are under way without being started. In his order.
    var affected: [Item] {
        items.filter { $0.state == Block.statePlanned && !$0.isFixed && $0.start < now }
    }

    /// The first moment a Now block may start: now, up to the next 5 minute mark.
    var earliest: Date {
        let seconds = now.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (seconds / ReplanPlanner.step).rounded(.up) * ReplanPlanner.step)
    }

    /// Now, but Keep for the block that is on now. Also what a block that joins an open sheet starts on.
    func usualChoice(for id: String) -> ReplanChoice { onNow.contains(id) ? .keep : .now }

    /// The usual choice for every block (the starting point for `suggestedChoices`).
    func defaultChoices() -> [String: ReplanChoice] {
        Dictionary(uniqueKeysWithValues: affected.map { ($0.id, usualChoice(for: $0.id)) })
    }

    /// What the sheet opens on, so accepting it is two taps: Now where it fits, in his order;
    /// where it does not, Later for a board block (its board offers it again) and Keep for the
    /// rest. He can change any row; nothing is sent until he confirms.
    func suggestedChoices() -> [String: ReplanChoice] {
        var choices = defaultChoices()
        for item in affected {
            let entry = preview(choices).first { $0.id == item.id }
            if entry?.destination == .noRoom {
                choices[item.id] = item.onBoard ? .later : .keep
            }
        }
        return choices
    }

    /// The choices a sheet opened again starts on: today's suggestion, and what he had changed himself.
    static func reopened(_ suggested: [String: ReplanChoice], earlier: [String: ReplanChoice],
                         suggestedThen: [String: ReplanChoice]) -> [String: ReplanChoice] {
        var choices = suggested
        for (id, choice) in earlier where choices[id] != nil && suggestedThen[id] != choice { choices[id] = choice }
        return choices
    }

    /// What each affected block's choice comes to. Now blocks take the first free time that fits, in
    /// his order, around everything still on the day; an exact fit is used. A later, shorter block may
    /// go into an earlier gap that the ones before it did not fit; otherwise his order is kept.
    func preview(_ choices: [String: ReplanChoice]) -> [Entry] {
        let asked = affected
        let leaving = Set(asked.filter { (choices[$0.id] ?? usualChoice(for: $0.id)) != .keep }.map(\.id))
        var taken: [(Date, Date)] = items
            .filter { !leaving.contains($0.id) && ($0.state == Block.statePlanned || $0.state == Block.stateStarted) }
            .map { ($0.start, $0.end) }
        if let running { taken.append((running.start, running.end)) }
        var entries: [Entry] = []
        for item in asked {
            let choice = choices[item.id] ?? usualChoice(for: item.id)
            switch choice {
            case .keep:
                entries.append(Entry(item: item, choice: choice, destination: .stays))
            case .later:
                entries.append(Entry(item: item, choice: choice, destination: .off(onBoard: item.onBoard)))
            case .now:
                if let start = ReplanPlanner.firstFit(length: item.length, from: earliest, taken: taken, latestEnd: latestEnd) {
                    let end = start.addingTimeInterval(item.length)
                    taken.append((start, end))
                    entries.append(Entry(item: item, choice: choice, destination: .slot(start: start, end: end)))
                } else {
                    entries.append(Entry(item: item, choice: choice, destination: .noRoom))
                }
            }
        }
        return entries
    }

    /// The earliest start at or after `from` where `length` fits without touching `taken`.
    static func firstFit(length: TimeInterval, from: Date, taken: [(Date, Date)], latestEnd: Date) -> Date? {
        var start = from
        var moved = true
        while moved {
            moved = false
            for (s, e) in taken where s < start.addingTimeInterval(length) && e > start {
                start = e
                moved = true
            }
        }
        return start.addingTimeInterval(length) <= latestEnd ? start : nil
    }

    /// Something to send: false while any Now block has no room, or nothing would change.
    static func canConfirm(_ entries: [Entry]) -> Bool {
        if entries.contains(where: { $0.destination == .noRoom }) { return false }
        return entries.contains { $0.choice != .keep }
    }

    /// The confirm button: "Move 2 blocks", "Take 1 block off today", "Move 1, take 1 off".
    static func confirmTitle(_ entries: [Entry]) -> String {
        let moving = entries.filter { $0.choice == .now }.count
        let off = entries.filter { $0.choice == .later }.count
        func blocks(_ n: Int) -> String { n == 1 ? "1 Block" : "\(n) Blocks" }
        switch (moving, off) {
        case (0, 0): return "Nothing to Change"
        case (_, 0): return "Move \(blocks(moving))"
        case (0, _): return "Take \(blocks(off)) Off Today"
        default: return "Move \(moving), Take \(off) Off"
        }
    }

    /// The line Today shows after a confirm: "Moved 2 blocks", "Took 1 block off today".
    static func doneLine(_ entries: [Entry]) -> String {
        let moving = entries.filter { $0.choice == .now }.count
        let off = entries.filter { $0.choice == .later }.count
        func blocks(_ n: Int) -> String { n == 1 ? "1 Block" : "\(n) Blocks" }
        switch (moving, off) {
        case (_, 0): return "Moved \(blocks(moving)). Nothing else changed."
        case (0, _): return "Took \(blocks(off)) off today."
        default: return "Moved \(moving) and took \(off) off today."
        }
    }

    /// The action's `moves`, in the server's words.
    static func moves(_ entries: [Entry]) -> [[String: Any]] {
        entries.map { entry in
            var move: [String: Any] = [
                "block_id": entry.item.id, "choice": entry.choice.rawValue,
                "seen_start_at": entry.item.startText, "seen_end_at": entry.item.endText,
            ]
            if case let .slot(start, end) = entry.destination {
                move["start_at"] = ISOTime.string(from: start)
                move["end_at"] = ISOTime.string(from: end)
            }
            return move
        }
    }

    /// "Today 16:15 to 17:05, 50 min", "No room left today", "Back to its board, 90 min",
    /// "Comes off today, 30 min", "Stays at 08:00". Always the place and the length.
    static func destinationText(_ entry: Entry) -> String {
        let length = lengthText(minutes: entry.item.minutes)
        switch entry.destination {
        case let .slot(start, end):
            return "Today \(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end)), \(length)"
        case .noRoom:
            return "No Room Left Today"
        case .off(let onBoard):
            return onBoard ? "Back to Its Board, \(length)" : "Comes Off Today, \(length)"
        case .stays:
            return "Stays at \(TimelineLayout.clock(entry.item.start))"
        }
    }

    /// Why it lands there, in one short line, so a row never surprises him: what it follows,
    /// an exact fit, a board offering it again, or why Now has no room.
    func reasonText(_ entry: Entry, in entries: [Entry]) -> String {
        switch entry.destination {
        case let .slot(start, end):
            let leaving = Set(entries.filter { $0.choice != .keep }.map(\.id))
            var around: [(title: String, start: Date, end: Date)] = items
                .filter { !leaving.contains($0.id) && $0.state != Block.stateNotNeeded }
                .map { ($0.title, $0.start, $0.end) }
            if let running { around.append((running.title, running.start, running.end)) }
            for other in entries where other.id != entry.id {
                if case let .slot(s, e) = other.destination { around.append((other.item.title, s, e)) }
            }
            let before = around.first { $0.end == start }
            // Only what stays put counts as after: a block moved here later is named on its own row.
            let staying = items.filter { !leaving.contains($0.id) && $0.state != Block.stateNotNeeded }
            let after = staying.first { $0.start == end }
            if let before, let after { return "Fits exactly between \(before.title) and \(after.title)." }
            if let after { return "Fits the gap before \(after.title)." }
            if let before { return "Right after \(before.title)." }
            if start == earliest { return "Starts at the next free time." }
            return "The first free time it fits."
        case .noRoom:
            return "Needs \(ReplanPlanner.lengthText(minutes: entry.item.minutes).lowercased()) and no gap that long is left today. Choose Later or Keep."
        case .off(let onBoard):
            if onBoard { return "Off today. Its board offers it again tonight." }
            return entry.item.isListed ? "Off today. A to-do stays on your list, and a daily routine comes back tomorrow."
                : "Off today. It is on no list, so it is not offered again."
        case .stays:
            let isMissed = missed?.contains(entry.item.id) ?? true
            return isMissed ? "Shown as missed. Nothing moves." : "Not missed yet. Nothing moves."
        }
    }

    /// "50 min", "1 h 30 min".
    static func lengthText(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) Min" }
        return m == 0 ? "\(h) Hr" : "\(h) Hr \(m) Min"
    }
}

extension ReplanPlanner.Item {
    init?(_ block: Block) {
        guard let start = block.start, let end = block.end else { return nil }
        self.init(id: block.id, title: block.title, start: start, end: end,
                  startText: block.startAt, endText: block.endAt, state: block.state,
                  isFixed: block.kind == "fixed", onBoard: block.chunkId != nil, isListed: block.linkType == "routine")
    }
}

extension ReplanPlanner {
    /// The planner for a day's cached blocks. Now slots end by midnight, or by his bedtime when that is
    /// later; once both have gone, by the day's own end at 04:00.
    static func forDay(_ blocks: [Block], day: String, now: Date, bedtime: Date? = nil,
                       timer: FocusTimerState? = nil) -> ReplanPlanner {
        let held = blocks.filter { $0.day == day }
        let items = held.compactMap(Item.init)
        // The words Today uses. A block waiting behind one he started is neither missed nor on now, and
        // it is for him to move, so it opens on Now like the missed ones.
        let summary = NowSummary.make(held, now: now, timer: timer)
        var onNow: Set<String> = []
        if summary.isCurrentLead, !summary.isHis {
            onNow = Set(items.filter { $0.start <= now && now < $0.end }.map(\.id))
        }
        // To the next 5 minute mark, where slots start.
        let running = timer.map { Running(title: $0.title, start: $0.startedAt, end: DayMoves.roundedUp($0.endsAt)) }
        // Hours before 04:00 belong to the day key, so 00:00 is the midnight that ends it.
        let midnight = DayKey.date(day: day, hour: 0, minute: 0) ?? now.addingTimeInterval(24 * 3600)
        let end = QuickWhen.end(of: day, after: now)
        let usual = min(max(midnight, bedtime ?? midnight), end)
        return ReplanPlanner(items: items, now: now, latestEnd: max(now < usual ? usual : end, now),
                             onNow: onNow, missed: Set(summary.missed), running: running)
    }
}
