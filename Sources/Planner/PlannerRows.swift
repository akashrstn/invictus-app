import Foundation

/// The planner's boards, cards, steps, events and deadlines as the server has them (sync cap `plan1`),
/// and what each of his changes does to them. A plain value, so the changes still waiting to be sent can
/// be laid over the server's rows and taken off again (PlannerStore).
struct PlannerRows: Codable, Equatable {
    struct Board: Codable, Equatable, Identifiable {
        let id: String
        var title: String
        var sortRank: String?
        var archivedAt: String?
        var version: Int?
    }

    /// A part of a board: on Education, one for each module.
    struct Lane: Codable, Equatable, Identifiable {
        let id: String
        var boardId: String
        var title: String
        var sortRank: String?
        var archivedAt: String?
        var version: Int?
    }

    struct Card: Codable, Equatable, Identifiable {
        let id: String
        var boardId: String
        var laneId: String?
        var title: String
        /// todo | doing | done
        var col: String
        var sortRank: String?
        var minutes: Int?
        /// nil | weekly | days:N
        var recur: String?
        var doneAt: String?
        var deletedAt: String?
        var version: Int?

        var isDone: Bool { col == "done" }
    }

    /// A step of a card or of a to-do.
    struct Step: Codable, Equatable, Identifiable {
        let id: String
        var chunkId: String?
        var taskId: String?
        var title: String
        var sortRank: String?
        var doneAt: String?
        var deletedAt: String?
        var version: Int?
    }

    struct Event: Codable, Equatable, Identifiable {
        let id: String
        /// event | shift | special (a birthday, an anniversary)
        var kind: String
        var title: String
        /// The day it is on, or the first one when it repeats.
        var day: String
        var startTime: String?
        var endTime: String?
        var place: String?
        /// nil | weekly | monthly | yearly
        var recur: String?
        /// The last day it may fall on.
        var untilDay: String?
        /// Days it does not happen, with spaces between.
        var skipDays: String?
        /// When to remind him, with spaces between (Reminder).
        var remind: String?
        /// A special day he has dealt with: the day he swiped its card off Today.
        var wishedDay: String?
        var notes: String?
        var source: String?
        var deletedAt: String?
        var version: Int?

        var isSpecial: Bool { kind == "special" }
        var skipped: [String] { (skipDays ?? "").split(separator: " ").map(String.init) }
    }

    struct Deadline: Codable, Equatable, Identifiable {
        let id: String
        var title: String
        var dueDay: String?
        var dueTime: String?
        var laneId: String?
        var remind: String?
        var notes: String?
        var doneAt: String?
        var deletedAt: String?
        var version: Int?
    }

    var boards: [String: Board] = [:]
    var lanes: [String: Lane] = [:]
    var chunks: [String: Card] = [:]
    var steps: [String: Step] = [:]
    var events: [String: Event] = [:]
    var deadlines: [String: Deadline] = [:]
}

// MARK: - From the server

/// A list read row by row: one the phone cannot read is left out instead of failing the whole sync.
struct SoftList<Row: Decodable>: Decodable {
    let rows: [Row]

    private struct Any_: Decodable {}

    init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        var rows: [Row] = []
        while !list.isAtEnd {
            if let row = try? list.decode(Row.self) { rows.append(row) } else { _ = try list.decode(Any_.self) }
        }
        self.rows = rows
    }
}

extension PlannerRows {
    /// The rows after a sync's answer.
    func merging(_ changed: SyncTables?, gone: SyncGone?, full: Bool) -> PlannerRows {
        var next = self
        PlannerRows.merge(&next.boards, changed?.boards, gone?.boards, full)
        PlannerRows.merge(&next.lanes, changed?.lanes, gone?.lanes, full)
        PlannerRows.merge(&next.chunks, changed?.chunks, gone?.chunks, full)
        PlannerRows.merge(&next.steps, changed?.steps, gone?.steps, full)
        PlannerRows.merge(&next.events, changed?.events, gone?.events, full)
        PlannerRows.merge(&next.deadlines, changed?.deadlines, gone?.deadlines, full)
        return next
    }

    private static func merge<Row: Identifiable>(_ rows: inout [String: Row], _ fresh: SoftList<Row>?, _ gone: [LooseText]?,
                                                 _ full: Bool) where Row.ID == String {
        if full, fresh != nil { rows = [:] }
        for row in fresh?.rows ?? [] { rows[row.id] = row }
        for id in gone ?? [] { rows[id.text] = nil }
    }
}

// MARK: - His changes

extension PlannerRows {
    private enum Table { case chunks, steps, events, deadlines }

    private static func table(_ type: String) -> Table? {
        switch type {
        case "add_chunk", "edit_chunk", "move_chunk", "finish_chunk", "reopen_chunk", "delete_chunk", "restore_chunk": return .chunks
        case "add_step", "edit_step", "tick_step", "untick_step", "delete_step", "restore_step": return .steps
        case "add_event", "edit_event", "delete_event", "restore_event", "skip_event_day", "change_event_day", "wish_event": return .events
        case "add_deadline", "edit_deadline", "delete_deadline", "restore_deadline", "done_deadline", "reopen_deadline": return .deadlines
        default: return nil
        }
    }

    /// Whether an action changes these rows. An undo that names an event is `change_event_day` taken back.
    static func covers(type: String, data: [String: Any]) -> Bool {
        table(type) != nil || (type == "undo" && data["event_id"] != nil)
    }

    /// Changes the server refuses when the row is no longer as the phone last saw it.
    static func needsVersion(_ type: String) -> Bool {
        ["edit_chunk", "move_chunk", "edit_step", "edit_event", "edit_deadline", "skip_event_day", "change_event_day"].contains(type)
    }

    func version(type: String, id: String) -> Int? {
        switch PlannerRows.table(type) {
        case .chunks: return chunks[id]?.version
        case .steps: return steps[id]?.version
        case .events: return events[id]?.version
        case .deadlines: return deadlines[id]?.version
        case nil: return nil
        }
    }

    func title(type: String, id: String) -> String? {
        switch PlannerRows.table(type) {
        case .chunks: return chunks[id]?.title
        case .steps: return steps[id]?.title
        case .events: return events[id]?.title
        case .deadlines: return deadlines[id]?.title
        case nil: return nil
        }
    }

    /// The server took a change: it is part of its rows now, at the version it answered with.
    mutating func settle(type: String, data: [String: Any], at: String, version answered: Int?, newVersion: Int?) {
        apply(type: type, data: data, at: at)
        // A wish leaves the version as it was.
        guard type != "wish_event", let id = data["id"] as? String else { return }
        // No version in the answer: one on from the last.
        let version = answered ?? (self.version(type: type, id: id) ?? 0) + 1
        switch PlannerRows.table(type) {
        case .chunks: chunks[id]?.version = version
        case .steps: steps[id]?.version = version
        case .events:
            events[id]?.version = version
            if let new = data["new_id"] as? String { events[new]?.version = newVersion ?? 1 }
        case .deadlines: deadlines[id]?.version = version
        case nil: break
        }
    }

    /// Does to the rows what the server will do. `at` is when he did it.
    mutating func apply(type: String, data: [String: Any], at: String) {
        if type == "undo" { return takeBackDay(data) }
        guard let id = data["id"] as? String else { return }
        switch PlannerRows.table(type) {
        case .chunks: applyChunk(type, id, data, at)
        case .steps: applyStep(type, id, data, at)
        case .events: applyEvent(type, id, data, at)
        case .deadlines: applyDeadline(type, id, data, at)
        case nil: break
        }
    }

    /// A key that is there with no text is null: the field is emptied.
    private static func set(_ field: inout String?, _ key: String, _ data: [String: Any]) {
        if let value = data[key] { field = value as? String }
    }

    private static func setList(_ field: inout String?, _ key: String, _ data: [String: Any]) {
        if let value = data[key] { field = (value as? [String] ?? []).joined(separator: " ") }
    }

    private mutating func applyChunk(_ type: String, _ id: String, _ data: [String: Any], _ at: String) {
        if type == "add_chunk" {
            guard chunks[id] == nil, let board = data["board"] as? String, let title = data["title"] as? String else { return }
            chunks[id] = Card(id: id, boardId: board, laneId: data["lane"] as? String, title: title,
                              col: data["col"] as? String ?? "todo", sortRank: PlannerRank.last,
                              minutes: data["minutes"] as? Int, recur: data["recur"] as? String)
            return
        }
        guard var card = chunks[id] else { return }
        switch type {
        case "edit_chunk":
            if let title = data["title"] as? String { card.title = title }
            if let minutes = data["minutes"] { card.minutes = minutes as? Int }
            PlannerRows.set(&card.recur, "recur", data)
        case "move_chunk":
            let board = data["board"] as? String ?? card.boardId, col = data["col"] as? String ?? card.col
            var lane = board == card.boardId ? card.laneId : nil
            PlannerRows.set(&lane, "lane", data)
            if let rank = data["rank"] as? String {
                card.sortRank = rank
            } else if board != card.boardId || lane != card.laneId || col != card.col {
                card.sortRank = PlannerRank.last
            }
            card.boardId = board
            card.laneId = lane
            if (col == "done") != card.isDone { card.doneAt = col == "done" ? at : nil }
            card.col = col
        case "finish_chunk" where !card.isDone: card.col = "done"; card.doneAt = at
        case "reopen_chunk" where card.isDone: card.col = "todo"; card.doneAt = nil
        case "delete_chunk": card.deletedAt = at
        case "restore_chunk": card.deletedAt = nil
        default: return
        }
        chunks[id] = card
    }

    private mutating func applyStep(_ type: String, _ id: String, _ data: [String: Any], _ at: String) {
        if type == "add_step" {
            guard steps[id] == nil, let title = data["title"] as? String else { return }
            steps[id] = Step(id: id, chunkId: data["chunk_id"] as? String, taskId: data["task_id"] as? String, title: title,
                             sortRank: PlannerRank.last + at.filter(\.isNumber))
            return
        }
        guard var step = steps[id] else { return }
        switch type {
        case "edit_step": if let title = data["title"] as? String { step.title = title }
        case "tick_step": step.doneAt = step.doneAt ?? at
        case "untick_step": step.doneAt = nil
        case "delete_step": step.deletedAt = at
        case "restore_step": step.deletedAt = nil
        default: return
        }
        steps[id] = step
    }

    private static func fill(_ event: inout Event, _ data: [String: Any]) {
        if let kind = data["kind"] as? String { event.kind = kind }
        if let title = data["title"] as? String { event.title = title }
        if let day = data["day"] as? String { event.day = day }
        set(&event.startTime, "start_time", data)
        set(&event.endTime, "end_time", data)
        set(&event.place, "place", data)
        set(&event.notes, "notes", data)
        set(&event.recur, "recur", data)
        set(&event.untilDay, "until_day", data)
        setList(&event.remind, "remind", data)
        // Once only again: what was said about its other days goes too.
        if data["recur"] != nil, event.recur == nil {
            event.untilDay = nil
            event.skipDays = nil
        }
    }

    private mutating func applyEvent(_ type: String, _ id: String, _ data: [String: Any], _ at: String) {
        if type == "add_event" {
            guard events[id] == nil, let title = data["title"] as? String, let day = data["day"] as? String else { return }
            var event = Event(id: id, kind: "event", title: title, day: day, source: "app")
            PlannerRows.fill(&event, data)
            events[id] = event
            return
        }
        guard var event = events[id] else { return }
        switch type {
        case "edit_event": PlannerRows.fill(&event, data)
        case "delete_event": event.deletedAt = at
        case "restore_event": event.deletedAt = nil
        case "wish_event":
            guard let day = data["day"] as? String else { return }
            event.wishedDay = data["done"] as? Bool ?? true ? day : nil
        case "skip_event_day":
            guard let day = data["day"] as? String else { return }
            PlannerRows.skip(&event, day, data["skip"] as? Bool ?? true)
        case "change_event_day":
            guard let day = data["day"] as? String, let newId = data["new_id"] as? String, events[newId] == nil else { return }
            var fields = data
            fields["day"] = data["to_day"] as? String ?? day
            var once = Event(id: newId, kind: event.kind, title: event.title, day: day, startTime: event.startTime,
                             endTime: event.endTime, place: event.place, remind: event.remind, notes: event.notes, source: "app")
            PlannerRows.fill(&once, fields)
            events[newId] = once
            PlannerRows.skip(&event, day, true)
        default: return
        }
        events[id] = event
    }

    private static func skip(_ event: inout Event, _ day: String, _ skip: Bool) {
        var days = event.skipped.filter { $0 != day }
        if skip { days.append(day) }
        event.skipDays = days.isEmpty ? nil : days.sorted().joined(separator: " ")
    }

    private mutating func takeBackDay(_ data: [String: Any]) {
        guard let id = data["event_id"] as? String, let day = data["event_day"] as? String else { return }
        if let new = data["new_id"] as? String { events[new] = nil }
        if var event = events[id] {
            PlannerRows.skip(&event, day, false)
            events[id] = event
        }
    }

    private mutating func applyDeadline(_ type: String, _ id: String, _ data: [String: Any], _ at: String) {
        if type == "add_deadline" {
            guard deadlines[id] == nil, let title = data["title"] as? String else { return }
            deadlines[id] = Deadline(id: id, title: title)
        }
        guard var row = deadlines[id] else { return }
        switch type {
        case "add_deadline", "edit_deadline":
            if let title = data["title"] as? String { row.title = title }
            PlannerRows.set(&row.dueDay, "due_day", data)
            PlannerRows.set(&row.dueTime, "due_time", data)
            PlannerRows.set(&row.laneId, "lane", data)
            PlannerRows.set(&row.notes, "notes", data)
            PlannerRows.setList(&row.remind, "remind", data)
        case "done_deadline": row.doneAt = row.doneAt ?? at
        case "reopen_deadline": row.doneAt = nil
        case "delete_deadline": row.deletedAt = at
        case "restore_deadline": row.deletedAt = nil
        default: return
        }
        deadlines[id] = row
    }
}

// MARK: - What the screens read

extension PlannerRows.Event {
    /// Whether it happens on a day. The same rules as the server's (src/planner/calendar.js): the 31st falls
    /// on a short month's last day, and 29 February on the 28th in other years.
    func falls(on day: String) -> Bool {
        guard recur != nil else { return self.day == day }
        guard day >= self.day, untilDay.map({ day <= $0 }) ?? true, !skipped.contains(day) else { return false }
        guard let first = CalendarDay(self.day), let that = CalendarDay(day) else { return false }
        switch recur {
        case "weekly": return (that.number - first.number) % 7 == 0
        case "monthly": return that.day == min(first.day, that.monthLength)
        case "yearly": return that.month == first.month && that.day == min(first.day, that.monthLength)
        default: return false
        }
    }

    /// The first day it happens on, from a day on; nil when there is none within the next year.
    func next(from day: String) -> String? {
        if recur == nil { return self.day >= day ? self.day : nil }
        var key = max(day, self.day)
        for _ in 0...366 {
            if falls(on: key) { return key }
            guard let after = CalendarDay(key)?.adding(1) else { return nil }
            key = after.key
        }
        return nil
    }

    /// "14:30 to 15:30", "All Day".
    var timeText: String {
        guard let startTime else { return "All Day" }
        guard let endTime, endTime != startTime else { return startTime }
        return "\(startTime) to \(endTime)" // in a sentence
    }

    var repeatText: String? {
        switch recur {
        case "weekly": return "Every Week"
        case "monthly": return "Every Month"
        case "yearly": return "Every Year"
        default: return nil
        }
    }
}

extension PlannerRows {
    /// What is on a day, whole-day things first, then by time.
    func events(on day: String) -> [Event] {
        events.values.filter { $0.deletedAt == nil && $0.falls(on: day) }
            .sorted { ($0.startTime ?? "", $0.title, $0.id) < ($1.startTime ?? "", $1.title, $1.id) }
    }

    /// Those with a day by day, then those that still need one. The ones done are left out.
    var openDeadlines: [Deadline] {
        deadlines.values.filter { $0.deletedAt == nil && $0.doneAt == nil }.sorted(by: PlannerRows.sooner)
    }

    func deadlines(on day: String) -> [Deadline] {
        deadlines.values.filter { $0.deletedAt == nil && $0.dueDay == day }.sorted(by: PlannerRows.sooner)
    }

    static func sooner(_ lhs: Deadline, _ rhs: Deadline) -> Bool {
        (lhs.dueDay ?? "9999", lhs.dueTime ?? "99", lhs.title, lhs.id) < (rhs.dueDay ?? "9999", rhs.dueTime ?? "99", rhs.title, rhs.id)
    }

    var openBoards: [Board] {
        boards.values.filter { $0.archivedAt == nil }.sorted { ($0.sortRank ?? "~", $0.id) < ($1.sortRank ?? "~", $1.id) }
    }

    func lanes(of board: String) -> [Lane] {
        lanes.values.filter { $0.boardId == board && $0.archivedAt == nil }
            .sorted { ($0.sortRank ?? "~", $0.id) < ($1.sortRank ?? "~", $1.id) }
    }

    func cards(of board: String) -> [Card] {
        chunks.values.filter { $0.boardId == board && $0.deletedAt == nil }
    }

    func steps(ofCard id: String) -> [Step] {
        steps.values.filter { $0.chunkId == id && $0.deletedAt == nil }
            .sorted { ($0.sortRank ?? "~", $0.id) < ($1.sortRank ?? "~", $1.id) }
    }

    /// A board's parts with their cards. The last one, with no part, is for cards in none (or in a part
    /// that has been put away); it is there when it has cards, or when the board has no parts at all.
    struct Group: Equatable, Identifiable {
        let lane: Lane?
        /// The ones under way first, then in his own order.
        let open: [Card]
        /// The newest first.
        let done: [Card]
        var id: String { lane?.id ?? "" }
    }

    func groups(of board: String) -> [Group] {
        let cards = cards(of: board), lanes = lanes(of: board), known = Set(lanes.map(\.id))
        func group(_ lane: Lane?, _ cards: [Card]) -> Group {
            func key(_ card: Card) -> (Int, String, String) { (card.col == "doing" ? 0 : 1, card.sortRank ?? "~", card.id) }
            return Group(lane: lane, open: cards.filter { !$0.isDone }.sorted { key($0) < key($1) },
                         done: cards.filter(\.isDone).sorted { ($0.doneAt ?? "", $0.id) > ($1.doneAt ?? "", $1.id) })
        }
        var groups = lanes.map { lane in group(lane, cards.filter { $0.laneId == lane.id }) }
        let loose = cards.filter { !known.contains($0.laneId ?? "") }
        if !loose.isEmpty || lanes.isEmpty { groups.append(group(nil, loose)) }
        return groups
    }

    /// A rank that puts a card above the others of its part and column; nil when it is there already.
    func topRank(for card: Card) -> String? {
        let ranks = chunks.values.filter {
            $0.boardId == card.boardId && $0.laneId == card.laneId && $0.col == card.col && $0.deletedAt == nil && $0.id != card.id
        }.compactMap(\.sortRank)
        guard let first = ranks.min(), (card.sortRank ?? "~") >= first else { return nil }
        return PlannerRank.before(first)
    }
}

/// The server's order keys: text of 0-9 and a-z, compared letter by letter (src/planner/rank.js).
enum PlannerRank {
    /// After every rank the server makes: where a card waits until the server gives it its own.
    static let last = "~"
    private static let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")

    /// A rank before another; nil when there is no room.
    static func before(_ rank: String) -> String? {
        var made = ""
        for letter in rank {
            guard let index = digits.firstIndex(of: letter) else { return nil }
            if index > 1 { return made + String(digits[index / 2]) }
            made.append("0")
            // Below it already: anything after this will do.
            if index == 1 { return made + "i" }
        }
        return nil
    }
}

/// A day of the calendar in numbers.
struct CalendarDay: Equatable {
    let year: Int, month: Int, day: Int

    init?(_ key: String) {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    var key: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Days since 1970.
    var number: Int { ISOTime.daysSince1970(year: year, month: month, day: day) }

    /// Monday is 0.
    var weekday: Int { ((number + 3) % 7 + 7) % 7 }

    var monthLength: Int {
        switch month {
        case 2: return year % 400 == 0 || (year % 4 == 0 && year % 100 != 0) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    func adding(_ days: Int) -> CalendarDay {
        var next = CalendarDay(year: year, month: month, day: day + days)
        while next.day > next.monthLength {
            next = CalendarDay(year: next.month == 12 ? next.year + 1 : next.year, month: next.month % 12 + 1, day: next.day - next.monthLength)
        }
        while next.day < 1 {
            let before = CalendarDay(year: next.month == 1 ? next.year - 1 : next.year, month: next.month == 1 ? 12 : next.month - 1, day: 1)
            next = CalendarDay(year: before.year, month: before.month, day: next.day + before.monthLength)
        }
        return next
    }

    /// The first of a month before or after this one.
    func addingMonths(_ months: Int) -> CalendarDay {
        let count = year * 12 + month - 1 + months
        return CalendarDay(year: count / 12, month: count % 12 + 1, day: 1)
    }
}
