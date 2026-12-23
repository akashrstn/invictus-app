import Foundation
import Observation
import SwiftData

/// An action about to be queued: its type and its `data` object.
struct ActionDraft {
    let type: String
    let data: [String: Any]

    static func tickBlock(_ id: String) -> ActionDraft { ActionDraft(type: "tick_block", data: ["block_id": id]) }
    static func untickBlock(_ id: String) -> ActionDraft { ActionDraft(type: "untick_block", data: ["block_id": id]) }
    static func notNeededBlock(_ id: String) -> ActionDraft { ActionDraft(type: "not_needed_block", data: ["block_id": id]) }
    static func startBlock(_ id: String) -> ActionDraft { ActionDraft(type: "start_block", data: ["block_id": id]) }
    static func replanFromNow(day: String) -> ActionDraft { ActionDraft(type: "replan_from_now", data: ["day": day]) }
    /// The per-block replan he confirmed: `moves` from ReplanPlanner.moves.
    static func replanBlocks(day: String, moves: [[String: Any]]) -> ActionDraft {
        ActionDraft(type: "replan_blocks", data: ["day": day, "moves": moves])
    }

    // MARK: The planner's day actions (src/planner/day-actions.js): the client makes block ids.

    /// Moves a planned block to another time on its day.
    static func moveBlock(_ id: String, start: Date, end: Date) -> ActionDraft {
        ActionDraft(type: "move_block", data: ["block_id": id, "start_at": ISOTime.string(from: start),
                                               "end_at": ISOTime.string(from: end)])
    }
    /// Off today and onto tomorrow, in the first gap the server finds there.
    static func missedTomorrow(_ id: String, newBlockId: String) -> ActionDraft {
        ActionDraft(type: "missed_tomorrow", data: ["block_id": id, "new_block_id": newBlockId])
    }
    /// An open to-do onto a day at a time.
    static func placeTask(_ taskId: String, blockId: String, day: String, start: Date, minutes: Int) -> ActionDraft {
        ActionDraft(type: "place_task", data: ["task_id": taskId, "block_id": blockId, "day": day,
                                               "start_at": ISOTime.string(from: start), "minutes": minutes])
    }
    /// A board chunk onto a day at a time. `title`, `kind` and `first` are only for showing it on
    /// the phone at once; the server reads its own.
    static func placeChunk(_ chunk: NightChunk, blockId: String, day: String, start: Date, minutes: Int) -> ActionDraft {
        ActionDraft(type: "place_chunks", data: ["day": day, "items": [
            ["chunk": chunk.id, "block_id": blockId, "start_at": ISOTime.string(from: start), "minutes": minutes,
             "title": chunk.title, "kind": chunk.kind, "first": chunk.first] as [String: Any],
        ]])
    }
    /// Puts back every row an earlier action wrote. The server names a change by its audit id, which
    /// starts with the action's id. `block_id` is for the phone, which takes that block off the day.
    static func undoAction(_ actionId: String, blockId: String) -> ActionDraft {
        ActionDraft(type: "undo", data: ["audit_id": actionId + "#undo", "block_id": blockId])
    }

    /// A day's times. A field not named is left as it was; a nil time goes back to the usual one.
    enum DayTimeField: String {
        case wake = "wake_time", sleep = "sleep_time"
    }
    static func setDayTimes(_ changes: [DayTimeField: String?], day: String) -> ActionDraft {
        var data: [String: Any] = ["day": day]
        for (field, time) in changes {
            if let time { data[field.rawValue] = time } else { data[field.rawValue] = NSNull() }
        }
        return ActionDraft(type: "set_day_times", data: data)
    }

    static func addSmallTask(id: String, title: String, area: String, module: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["id": id, "title": title, "area": area]
        if let module { data["module"] = module }
        return ActionDraft(type: "add_small_task", data: data)
    }
    static func tickSmallTask(_ id: String) -> ActionDraft { ActionDraft(type: "tick_small_task", data: ["task_id": id]) }
    static func dropSmallTask(_ id: String) -> ActionDraft { ActionDraft(type: "drop_small_task", data: ["task_id": id]) }

    static func addTask(id: String, list: PlannerTaskList, title: String,
                        area: String? = nil, module: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["id": id, "list": list.rawValue, "title": title]
        if let area { data["area"] = area }
        if let module { data["module"] = module }
        return ActionDraft(type: "add_task", data: data)
    }
    static func tickTask(_ id: String) -> ActionDraft { ActionDraft(type: "tick_task", data: ["id": id]) }
    static func untickTask(_ id: String) -> ActionDraft { ActionDraft(type: "untick_task", data: ["id": id]) }
    static func deleteTask(_ id: String) -> ActionDraft { ActionDraft(type: "delete_task", data: ["id": id]) }

    static func tickDeadline(_ key: String) -> ActionDraft { ActionDraft(type: "tick_deadline", data: ["deadline_key": key]) }
    static func untickDeadline(_ key: String) -> ActionDraft { ActionDraft(type: "untick_deadline", data: ["deadline_key": key]) }
    /// How far he scrolled through a book chapter in the reader (0...1); the server keeps the furthest.
    static func readProgress(path: String, fraction: Double) -> ActionDraft {
        ActionDraft(type: "read_progress", data: ["path": path, "fraction": fraction])
    }
    /// The progress slider on a book note: sets [pct:: N] on its reading-list line.
    static func setBookPct(_ list: NoteListLine, pct: Int) -> ActionDraft {
        ActionDraft(type: "set_book_pct", data: ["path": list.path, "line": list.line, "text": list.text, "pct": pct])
    }
    /// A task box ticked or unticked in the note reader: the server flips that line if it is unchanged.
    static func tickNoteTask(path: String, line: Int, text: String, checked: Bool) -> ActionDraft {
        ActionDraft(type: "tick_note_task", data: ["path": path, "line": line, "text": text, "checked": checked])
    }
    static func setSetting(key: String, value: String) -> ActionDraft {
        ActionDraft(type: "set_setting", data: ["key": key, "value": value])
    }

    /// A pick on the night screen. A wish carries `text`; a chunk, meal or gym pick names what in `ref`.
    /// A placed chunk carries its slot: `slotStart` "HH:MM" and `slotMin` minutes.
    static func addPick(id: String, day: String, type: String, ref: String? = nil, text: String? = nil,
                        slotStart: String? = nil, slotMin: Int? = nil) -> ActionDraft {
        var data: [String: Any] = ["id": id, "day": day, "type": type]
        if let ref { data["ref"] = ref }
        if let text { data["text"] = text }
        if let slotStart { data["slot_start"] = slotStart }
        if let slotMin { data["slot_min"] = slotMin }
        return ActionDraft(type: "add_pick", data: data)
    }
    // MARK: N6 capture and the review inbox

    /// A capture from the + sheet, the share sheet or the capture intent. `type` is one of
    /// thought, task, text, link, screenshot, photo; the server routes it (src/capture/route.js).
    static func addCapture(id: String, type: String, text: String? = nil, url: String? = nil,
                           uploadName: String? = nil, area: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["id": id, "type": type]
        if let text { data["text"] = text }
        if let url { data["url"] = url }
        if let uploadName { data["upload_name"] = uploadName }
        if let area { data["area"] = area }
        return ActionDraft(type: "add_capture", data: data)
    }
    static func undoCapture(_ id: String) -> ActionDraft { ActionDraft(type: "undo_capture", data: ["capture_id": id]) }
    /// His choice for a capture in the review inbox: event, task (with area), thought, quote, summary, bin.
    static func reviewCapture(_ id: String, choice: String, area: String? = nil, title: String? = nil,
                              date: String? = nil, start: String? = nil, end: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["capture_id": id, "choice": choice]
        if let area { data["area"] = area }
        if let title { data["title"] = title }
        if let date { data["date"] = date }
        if let start { data["start"] = start }
        if let end { data["end"] = end }
        return ActionDraft(type: "review_capture", data: data)
    }
    /// A chunk draft: approve, edit (with the new title) or bin.
    static func approveDraft(_ itemId: String, choice: String, title: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["item_id": itemId, "choice": choice]
        if let title { data["title"] = title }
        return ActionDraft(type: "approve_draft", data: data)
    }
    /// A carried task or Next steps line with no area: task (with area) or bin.
    static func resolveReview(_ itemId: String, choice: String, area: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["item_id": itemId, "choice": choice]
        if let area { data["area"] = area }
        return ActionDraft(type: "resolve_review", data: data)
    }

    static func removePick(_ id: String) -> ActionDraft { ActionDraft(type: "remove_pick", data: ["pick_id": id]) }
    /// Plan tomorrow is done: the server marks the day planned and places picks that have no block yet.
    static func sendInbox(day: String) -> ActionDraft { ActionDraft(type: "send_inbox", data: ["day": day]) }
    /// "Not tonight", with a reason of 3 characters or more.
    static func skipPlan(day: String, reason: String) -> ActionDraft {
        ActionDraft(type: "skip_plan", data: ["day": day, "reason": reason])
    }

    static func startTimer(id: String, blockId: String? = nil, minutes: Int? = nil) -> ActionDraft {
        var data: [String: Any] = ["id": id]
        if let blockId { data["block_id"] = blockId }
        if let minutes { data["minutes"] = minutes }
        return ActionDraft(type: "start_timer", data: data)
    }
    static func extendTimer(id: String, minutes: Int) -> ActionDraft {
        ActionDraft(type: "extend_timer", data: ["timer_id": id, "minutes": minutes])
    }
    static func stopTimer(id: String, outcome: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["timer_id": id]
        if let outcome { data["outcome"] = outcome }
        return ActionDraft(type: "stop_timer", data: data)
    }
}

/// The offline action queue. An action is saved and shown as done the moment it is made
/// (the optimistic change); `flush` sends the oldest due actions, 50 a request, until none are
/// left. `applied` and `duplicate` remove the action. `dropped` undoes the optimistic change and
/// sets the one-line `notice`. A failed request or an `error` result keeps the action and backs
/// off: 2 s, 4 s, 8 s and so on, up to 5 minutes.
@MainActor
@Observable
final class ActionQueue {
    static let batchSize = 50

    /// One line for the screen when the server dropped something. The screen clears it.
    var notice: String?
    /// A notice clears itself after this long: the change it names is long settled by then, and a
    /// stale line on Today read as a new fault (6 Dec 2026).
    static let noticeLasts: TimeInterval = 10 * 60
    @ObservationIgnored private var noticeAt: Date?
    /// How many actions are waiting. Kept in step with the store.
    private(set) var pendingCount = 0

    private let context: ModelContext
    private let api: APIClient
    private let now: () -> Date
    /// Called for each action the server applied (not a duplicate), with its answer: the undo
    /// toast hangs off an add_capture's route (N6).
    @ObservationIgnored var onApplied: (@MainActor (QueuedAction, ActionResult) -> Void)?
    /// Called when the server refused something and the notice says so: an Undo still on offer is
    /// for a change that never counted.
    @ObservationIgnored var onRefused: (@MainActor () -> Void)?
    /// Blocks ticked or taken off on this phone, until Today has looked (takeEndedHere).
    @ObservationIgnored private var endedHere = Set<String>()
    @ObservationIgnored private var nextOrder = 0
    @ObservationIgnored private var isFlushing = false
    /// To-dos put on a day since the app opened, by block id: the ids of the place_task and of
    /// every move after it, so `unplace` can take them back in order.
    @ObservationIgnored private var placings: [String: [String]] = [:]

    init(context: ModelContext, api: APIClient, now: @escaping () -> Date = { AppClock.now() }) {
        self.context = context
        self.api = api
        self.now = now
        let waiting = (try? context.fetch(FetchDescriptor<QueuedAction>())) ?? []
        self.nextOrder = (waiting.map { $0.order }.max() ?? 0) + 1
        self.pendingCount = waiting.count
    }

    /// The wait before try number `attempts + 1`: 2 s doubling each time, never over 5 minutes.
    nonisolated static func backoff(attempts: Int) -> TimeInterval {
        let steps = min(max(attempts, 1) - 1, 20)
        return min(2 * pow(2, Double(steps)), 300)
    }

    /// Everything waiting, oldest first.
    func pending() throws -> [QueuedAction] {
        try context.fetch(FetchDescriptor<QueuedAction>()).sorted { $0.order < $1.order }
    }

    /// The rows that queued actions point at, so a sync does not delete what the phone just made.
    func queuedTargetIds(kind: String, createdOnly: Bool) throws -> Set<String> {
        var ids = Set<String>()
        for action in try pending() where action.targetKind == kind {
            if createdOnly && !action.createdTarget { continue }
            if let id = action.targetId { ids.insert(id) }
        }
        return ids
    }

    // MARK: - Enqueue

    /// Saves the action and applies its optimistic change to the cache. Nothing is sent here.
    @discardableResult
    func enqueue(_ draft: ActionDraft) throws -> QueuedAction {
        let moment = now()
        let json = try JSONSerialization.data(withJSONObject: draft.data)
        let action = QueuedAction(id: UUID().uuidString.lowercased(), type: draft.type,
                                  atISO: ISOTime.stamp(from: moment), dataJSON: json,
                                  createdAt: moment, order: nextOrder)
        nextOrder += 1
        describeTarget(of: action, data: draft.data)
        context.insert(action)
        try applyOptimistic(action)
        if ["tick_block", "not_needed_block"].contains(action.type), let id = action.targetId { endedHere.insert(id) }
        try context.save()
        pendingCount += 1
        trackPlacing(action)
        return action
    }

    /// Whether the block was ended by a tap on this phone, rather than by a sync that brought a tick
    /// from the laptop. True once for each time.
    func takeEndedHere(_ blockId: String) -> Bool {
        endedHere.remove(blockId) != nil
    }

    /// The server undoes a change only while the row is as that change left it, so anything but a
    /// move (a start, a tick, a replan) ends the trail.
    private func trackPlacing(_ action: QueuedAction) {
        if action.targetKind == QueuedAction.targetReplan { placings = [:] }
        guard let block = action.targetId else { return }
        switch action.type {
        case "place_task": placings[block] = [action.id]
        case "move_block": placings[block]?.append(action.id)
        default: if action.targetKind == QueuedAction.targetBlock { placings[block] = nil }
        }
    }

    /// Takes a to-do off the day it was put on and leaves it on the list, by undoing what was done
    /// to it, last first ("not needed" would leave it tied to its old time, on no list). False, and
    /// nothing queued, when it was not placed since the app opened or has been started or ticked.
    func unplace(_ blockId: String) -> Bool {
        guard let trail = placings.removeValue(forKey: blockId) else { return false }
        for id in trail.reversed() {
            guard (try? enqueue(.undoAction(id, blockId: blockId))) != nil else { return false }
        }
        return true
    }

    /// Works out which cached row the action changes and what it sets there.
    private func describeTarget(of action: QueuedAction, data: [String: Any]) {
        switch action.type {
        case "tick_block", "untick_block", "not_needed_block", "start_block":
            action.targetKind = QueuedAction.targetBlock
            action.targetId = data["block_id"] as? String
            switch action.type {
            case "tick_block": action.optimisticValue = Block.stateDone
            case "untick_block": action.optimisticValue = Block.statePlanned
            case "not_needed_block": action.optimisticValue = Block.stateNotNeeded
            default: action.optimisticValue = Block.stateStarted
            }
        case "add_small_task":
            action.targetKind = QueuedAction.targetSmallTask
            action.targetId = data["id"] as? String
            action.targetTitle = data["title"] as? String
            action.optimisticValue = SmallTask.stateOpen
            action.createdTarget = true
        case "tick_small_task", "drop_small_task":
            action.targetKind = QueuedAction.targetSmallTask
            action.targetId = data["task_id"] as? String
            action.optimisticValue = action.type == "tick_small_task" ? SmallTask.stateDone : SmallTask.stateDropped
        case "add_task", "tick_task", "untick_task", "delete_task":
            action.targetKind = QueuedAction.targetPlannerTask
            action.targetId = data["id"] as? String
            action.targetTitle = data["title"] as? String
            action.createdTarget = action.type == "add_task"
            action.optimisticValue = action.type == "untick_task" ? "" : action.atISO
        case "tick_deadline", "untick_deadline":
            action.targetKind = QueuedAction.targetDeadline
            action.targetId = data["deadline_key"] as? String
            action.optimisticValue = action.type == "tick_deadline" ? "true" : "false"
        case "set_setting":
            action.targetKind = QueuedAction.targetSetting
            action.targetId = data["key"] as? String
            action.targetTitle = data["key"] as? String
            action.optimisticValue = data["value"] as? String
        case "add_pick":
            action.targetKind = QueuedAction.targetPick
            action.targetId = data["id"] as? String
            action.targetTitle = (data["text"] as? String) ?? (data["ref"] as? String)
            action.optimisticValue = "active"
            action.createdTarget = true
        case "remove_pick":
            action.targetKind = QueuedAction.targetPick
            action.targetId = data["pick_id"] as? String
            action.optimisticValue = "removed"
        case "missed_tomorrow", "undo":
            action.targetKind = QueuedAction.targetBlock
            action.targetId = data["block_id"] as? String
            action.optimisticValue = Block.stateNotNeeded
        case "move_block":
            action.targetKind = QueuedAction.targetBlockTime
            action.targetId = data["block_id"] as? String
            action.optimisticValue = data["start_at"] as? String
        case "place_task":
            action.targetKind = QueuedAction.targetNewBlock
            action.targetId = data["block_id"] as? String
            action.optimisticValue = Block.statePlanned
            action.createdTarget = true
        case "place_chunks":
            // The phone places one chunk an action, so a refusal names the chunk it is about.
            let item = (data["items"] as? [[String: Any]])?.first
            action.targetKind = QueuedAction.targetNewBlock
            action.targetId = item?["block_id"] as? String
            action.targetTitle = item?["title"] as? String
            action.optimisticValue = Block.statePlanned
            action.createdTarget = true
        case "set_day_times":
            action.targetKind = QueuedAction.targetDayTimes
            action.targetId = data["day"] as? String
            // Both fields are read from the data; this only marks that there is a change to show.
            action.optimisticValue = action.atISO
        case "replan_blocks":
            action.targetKind = QueuedAction.targetReplan
            action.targetId = data["day"] as? String
            action.targetTitle = "your day"
            action.optimisticValue = "moved"
        default:
            action.targetKind = QueuedAction.targetNone
        }
    }

    // MARK: - Optimistic changes

    private func block(_ id: String) throws -> Block? {
        try context.fetch(FetchDescriptor<Block>()).first { $0.id == id }
    }
    private func smallTask(_ id: String) throws -> SmallTask? {
        try context.fetch(FetchDescriptor<SmallTask>()).first { $0.id == id }
    }
    private func plannerTask(_ id: String) throws -> PlannerTask? {
        try context.fetch(FetchDescriptor<PlannerTask>()).first { $0.id == id }
    }
    private func deadline(_ key: String) throws -> Deadline? {
        try context.fetch(FetchDescriptor<Deadline>()).first { $0.key == key }
    }
    private func pick(_ id: String) throws -> Pick? {
        try context.fetch(FetchDescriptor<Pick>()).first { $0.id == id }
    }
    private func daySetting(_ day: String) throws -> DaySetting? {
        try context.fetch(FetchDescriptor<DaySetting>()).first { $0.day == day }
    }
    private func setting(_ key: String) throws -> Setting? {
        try context.fetch(FetchDescriptor<Setting>()).first { $0.key == key }
    }

    /// Makes the cache show the action as done, remembering what was there before.
    /// Does nothing when the row is not in the cache (for example after the plan was replaced).
    private func applyOptimistic(_ action: QueuedAction) throws {
        guard let id = action.targetId, let value = action.optimisticValue else { return }
        switch action.targetKind {
        case QueuedAction.targetBlock:
            guard let row = try block(id) else { return }
            action.targetTitle = row.title
            action.previousValue = row.state
            row.state = value
        case QueuedAction.targetBlockTime:
            guard let row = try block(id), let end = action.dataObject["end_at"] as? String else { return }
            action.targetTitle = row.title
            // Kept once: applied again after a sync, the row may already show the new time.
            if action.previousValue == nil { action.previousValue = row.startAt + "|" + row.endAt }
            row.startAt = value
            row.endAt = end
        case QueuedAction.targetNewBlock:
            guard try block(id) == nil else { return }
            try insertPlacedBlock(id: id, action: action)
        case QueuedAction.targetSmallTask:
            if let row = try smallTask(id) {
                if action.createdTarget { return }
                action.targetTitle = row.title
                action.previousValue = row.state
                row.state = value
            } else if action.createdTarget {
                let data = action.dataObject
                context.insert(SmallTask(id: id, title: data["title"] as? String ?? "",
                                         area: data["area"] as? String ?? "",
                                         module: data["module"] as? String,
                                         createdDay: DayKey.key(for: action.createdAt),
                                         state: value, source: "app"))
            }
        case QueuedAction.targetPlannerTask:
            if action.createdTarget {
                guard try plannerTask(id) == nil else { return }
                let data = action.dataObject
                guard let list = data["list"] as? String, let title = data["title"] as? String else { return }
                context.insert(PlannerTask(id: id, list: list, title: title, area: data["area"] as? String,
                                           module: data["module"] as? String, changedAt: action.atISO))
            } else if let row = try plannerTask(id) {
                action.targetTitle = row.title
                if action.type == "delete_task" {
                    action.previousValue = row.deletedAt
                    row.deletedAt = value
                } else {
                    action.previousValue = row.doneAt
                    row.doneAt = value.isEmpty ? nil : value
                }
            }
        case QueuedAction.targetDeadline:
            guard let row = try deadline(id) else { return }
            action.targetTitle = row.title
            action.previousValue = row.ticked ? "true" : "false"
            row.ticked = (value == "true")
        case QueuedAction.targetSetting:
            if let row = try setting(id) {
                action.previousValue = row.value
                row.value = value
            } else {
                action.previousValue = nil
                context.insert(Setting(key: id, value: value))
            }
        case QueuedAction.targetDayTimes:
            let data = action.dataObject
            let row: DaySetting
            if let found = try daySetting(id) {
                row = found
            } else {
                row = DaySetting(day: id)
                context.insert(row)
            }
            action.previousValue = (row.wakeTime ?? "") + "|" + (row.sleepTime ?? "")
            // A key that is there with no text is null: back to the usual time.
            if let wake = data["wake_time"] { row.wakeTime = wake as? String }
            if let sleep = data["sleep_time"] { row.sleepTime = sleep as? String }
        case QueuedAction.targetReplan:
            try applyReplan(action)
        case QueuedAction.targetPick:
            if action.createdTarget {
                if try pick(id) != nil { return }
                let data = action.dataObject
                context.insert(Pick(id: id, day: data["day"] as? String,
                                    title: (data["text"] as? String) ?? (data["ref"] as? String),
                                    type: data["type"] as? String, ref: data["ref"] as? String,
                                    text: data["text"] as? String, slotStart: data["slot_start"] as? String,
                                    slotMin: data["slot_min"] as? Int))
            } else if let row = try pick(id) {
                action.targetTitle = row.title
                action.previousValue = row.removedAt
                if row.isActive { row.removedAt = action.atISO }
            }
        default:
            return
        }
    }

    /// Undoes the optimistic change of a dropped action, if the cache still shows it.
    private func revertOptimistic(_ action: QueuedAction) throws {
        guard let id = action.targetId, let value = action.optimisticValue else { return }
        switch action.targetKind {
        case QueuedAction.targetBlock:
            guard let row = try block(id), row.state == value, let before = action.previousValue else { return }
            row.state = before
        case QueuedAction.targetBlockTime:
            let before = (action.previousValue ?? "").split(separator: "|").map(String.init)
            guard let row = try block(id), row.startAt == value, before.count == 2 else { return }
            row.startAt = before[0]
            row.endAt = before[1]
        case QueuedAction.targetNewBlock:
            if let row = try block(id) { context.delete(row) }
        case QueuedAction.targetSmallTask:
            guard let row = try smallTask(id) else { return }
            if action.createdTarget {
                context.delete(row)
            } else if row.state == value, let before = action.previousValue {
                row.state = before
            }
        case QueuedAction.targetPlannerTask:
            guard let row = try plannerTask(id) else { return }
            if action.createdTarget {
                if row.version == nil { context.delete(row) }
            } else if action.type == "delete_task" {
                if row.deletedAt == value { row.deletedAt = action.previousValue }
            } else if (row.doneAt ?? "") == value {
                row.doneAt = action.previousValue
            }
        case QueuedAction.targetDeadline:
            guard let row = try deadline(id), let before = action.previousValue else { return }
            if row.ticked == (value == "true") { row.ticked = (before == "true") }
        case QueuedAction.targetSetting:
            guard let row = try setting(id), row.value == value else { return }
            if let before = action.previousValue {
                row.value = before
            } else {
                context.delete(row)
            }
        case QueuedAction.targetPick:
            guard let row = try pick(id) else { return }
            if action.createdTarget {
                context.delete(row)
            } else {
                row.removedAt = action.previousValue
            }
        case QueuedAction.targetDayTimes:
            // Later changes to the day are undone first (orderedTargets), so this is what it was. The
            // row stays, with the usual times.
            let before = (action.previousValue ?? "").split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard let row = try daySetting(id), before.count == 2 else { return }
            row.wakeTime = before[0].isEmpty ? nil : before[0]
            row.sleepTime = before[1].isEmpty ? nil : before[1]
        case QueuedAction.targetReplan:
            try revertReplan(action)
        default:
            return
        }
    }

    /// A to-do or a chunk just placed: its block shows at once, and the server's row replaces it.
    private func insertPlacedBlock(id: String, action: QueuedAction) throws {
        let data = action.dataObject
        guard let day = data["day"] as? String else { return }
        let made: Block
        if action.type == "place_task" {
            guard let taskId = data["task_id"] as? String, let task = try plannerTask(taskId),
                  let startAt = data["start_at"] as? String, let start = ISOTime.parse(startAt),
                  let minutes = data["minutes"] as? Int else { return }
            action.targetTitle = task.title
            made = Block(id: id, day: day, startAt: startAt,
                         endAt: ISOTime.string(from: start.addingTimeInterval(TimeInterval(minutes) * 60)),
                         title: task.title, kind: "health", linkType: "routine", link: task.title)
        } else {
            guard let item = (data["items"] as? [[String: Any]])?.first,
                  let startAt = item["start_at"] as? String, let start = ISOTime.parse(startAt),
                  let minutes = item["minutes"] as? Int else { return }
            let first = item["first"] as? String ?? ""
            made = Block(id: id, day: day, startAt: startAt,
                         endAt: ISOTime.string(from: start.addingTimeInterval(TimeInterval(minutes) * 60)),
                         title: item["title"] as? String ?? "", kind: item["kind"] as? String ?? "life",
                         chunkId: item["chunk"] as? String, firstStep: first.isEmpty ? nil : first)
        }
        context.insert(made)
    }

    /// A replan's moves on the cache: Now blocks take their new times, Later blocks are not
    /// needed. What each block was before is kept (once) so a dropped replan can be undone.
    private func applyReplan(_ action: QueuedAction) throws {
        guard let moves = action.dataObject["moves"] as? [[String: Any]] else { return }
        var before: [String: [String]] = [:]
        for move in moves {
            guard let id = move["block_id"] as? String, let row = try block(id) else { continue }
            before[id] = [row.startAt, row.endAt, row.state]
            switch move["choice"] as? String {
            case "now":
                if let start = move["start_at"] as? String, let end = move["end_at"] as? String {
                    row.startAt = start
                    row.endAt = end
                }
            case "later":
                row.state = Block.stateNotNeeded
            default:
                break
            }
        }
        if action.previousValue == nil, let data = try? JSONSerialization.data(withJSONObject: before) {
            action.previousValue = String(data: data, encoding: .utf8)
        }
    }

    /// Puts each block back as it was, where the cache still shows the replan's change.
    private func revertReplan(_ action: QueuedAction) throws {
        guard let text = action.previousValue, let data = text.data(using: .utf8),
              let before = try JSONSerialization.jsonObject(with: data) as? [String: [String]],
              let moves = action.dataObject["moves"] as? [[String: Any]] else { return }
        for move in moves {
            guard let id = move["block_id"] as? String, let was = before[id], was.count == 3,
                  let row = try block(id) else { continue }
            switch move["choice"] as? String {
            case "now":
                if row.startAt == move["start_at"] as? String { row.startAt = was[0]; row.endAt = was[1] }
            case "later":
                if row.state == Block.stateNotNeeded { row.state = was[2] }
            default:
                break
            }
        }
    }

    /// Exposes the base values before sync so replay can record the right undo values even
    /// when the server omits an unchanged row.
    func rewindOrderedEdits() throws {
        for action in try pending().reversed()
            where QueuedAction.orderedTargets.contains(action.targetKind) && !action.createdTarget {
            try revertOptimistic(action)
        }
    }

    /// After fresh rows arrived from the server: puts the optimistic changes of everything still
    /// queued back on top, oldest first, so a queued tick does not flicker back to unticked.
    /// The caller saves.
    func reapplyOptimistic() throws {
        for action in try pending() {
            try applyOptimistic(action)
        }
    }

    // MARK: - Flush

    /// Sends the due actions, oldest first, 50 a request, until none are due.
    /// `force` ignores the backoff (used when the network comes back or the app is opened).
    /// Throws `APIError` when a request fails; the actions in it stay queued.
    func flush(force: Bool = false) async throws {
        if isFlushing { return }
        if let at = noticeAt, now().timeIntervalSince(at) > ActionQueue.noticeLasts { notice = nil; noticeAt = nil }
        isFlushing = true
        defer { isFlushing = false }

        var droppedLines: [String] = []
        // Each action goes out at most once a flush, so a kept one cannot loop.
        var tried = Set<String>()
        while true {
            let moment = now()
            var waitingRows = Set<String>()
            let due = try pending().filter { action in
                // A later untick must wait for a tick on the same task, including during backoff.
                if QueuedAction.orderedTargets.contains(action.targetKind), let id = action.targetId,
                   !waitingRows.insert(action.targetKind + "|" + id).inserted { return false }
                if tried.contains(action.id) { return false }
                if force { return true }
                guard let wait = action.nextTryAt else { return true }
                return wait <= moment
            }
            let batch = Array(due.prefix(ActionQueue.batchSize))
            if batch.isEmpty { break }

            for action in batch { tried.insert(action.id) }
            let payloads = batch.map { ActionPayload(id: $0.id, type: $0.type, at: $0.atISO, dataJSON: $0.dataJSON) }
            let results: [ActionResult]
            do {
                results = try await api.send(actions: payloads)
            } catch {
                // A 401 is not the action's fault: keep the queue as it is until the phone is paired again.
                if (error as? APIError) != .unauthorised {
                    for action in batch { postpone(action) }
                }
                try context.save()
                publish(droppedLines)
                throw error
            }

            var resultById: [String: ActionResult] = [:]
            for result in results { resultById[result.id] = result }
            for action in batch {
                let outcome = resultById[action.id]?.result ?? "error"
                switch outcome {
                case "applied", "duplicate":
                    if outcome == "applied", let result = resultById[action.id] {
                        onApplied?(action, result)
                    } else {
                        // The first answer was lost, and it may have been a refusal.
                        try askForEverything()
                    }
                    context.delete(action)
                case "dropped":
                    // The server never did it, so there is nothing of it to undo.
                    if let block = action.targetId { placings[block]?.removeAll { $0 == action.id } }
                    if QueuedAction.orderedTargets.contains(action.targetKind) {
                        try revertDroppedOrderedAction(action)
                    } else {
                        try revertOptimistic(action)
                    }
                    try askForEverything()
                    droppedLines.append(ActionQueue.noticeLine(for: action, reason: resultById[action.id]?.reason))
                    context.delete(action)
                default:
                    // `error`, or no result at all: try again later with the same id.
                    postpone(action)
                }
            }
            try context.save()
            pendingCount = try pending().count
        }
        publish(droppedLines)
    }

    private func revertDroppedOrderedAction(_ action: QueuedAction) throws {
        let later = try pending().filter {
            $0.targetKind == action.targetKind && $0.targetId == action.targetId && $0.order > action.order
        }
        for edit in later.reversed() { try revertOptimistic(edit) }
        try revertOptimistic(action)
        for edit in later { try applyOptimistic(edit) }
    }

    /// After a refusal the next sync that gets through is a full one. The change is undone here, but
    /// with a second change on the same row (move A, then move B) what is put back can be a guess,
    /// and the server sends no row it did not change. Kept in the store, so a failed sync or a
    /// relaunch does not lose it.
    private func askForEverything() throws {
        try SyncState.current(in: context).marker = 0
    }

    private func postpone(_ action: QueuedAction) {
        action.attempts += 1
        action.nextTryAt = now().addingTimeInterval(ActionQueue.backoff(attempts: action.attempts))
    }

    private func publish(_ lines: [String]) {
        guard let first = lines.first else { return }
        notice = lines.count == 1 ? first : first + " (and \(lines.count - 1) more)"
        noticeAt = now()
        onRefused?()
    }

    /// "A tick on 'Module A: read chapter 2' didn't count: block replaced"
    nonisolated static func noticeLine(type: String, title: String?, reason: String?) -> String {
        if type == "replan_blocks" {
            switch reason {
            case "unknown action", "unknown action type":
                return "Replan needs the server update, so nothing moved. Your choices are kept."
            case "overlap", "no room", "slot in the past":
                return "Your replan no longer fits the day, so nothing moved. Open Replan to check it again."
            default:
                return "Your day changed before the replan arrived, so nothing moved. Open Replan to check it again."
            }
        }
        if type == "set_day_times" {
            switch reason {
            case "unknown action", "unknown action type":
                return "Wake up and sleep times need the server update, so they stay as they were."
            case "day is past":
                return "That day is over, so its times stay as they were."
            case "sleep must be after wake and by 04:00":
                return "Sleep has to come after waking and by 04:00, so the times stay as they were."
            default:
                return "The new time didn't save, so it stays as it was. Try it again."
            }
        }
        if ["move_block", "place_task", "place_chunks", "missed_tomorrow"].contains(type) {
            let name = title.flatMap { $0.isEmpty ? nil : "'\($0)'" } ?? "The block"
            switch reason {
            case "overlap", "no room", "not on that day": return "\(name) didn't fit there any more, so it stays as it was."
            case "slot in the past": return "That time has passed, so \(name) stays as it was."
            case "day is past": return "That day is over, so \(name) stays as it was."
            // Also said when its block was taken off, or was on an earlier day.
            case "job already placed": return "\(name) has had a time before, so it wasn't added again. It's still on your to-do list."
            case "stale", "block replaced", "not planned": return "\(name) had changed meanwhile, so it stays as it is."
            default: break
            }
        }
        if type == "start_block", reason == "two cards already in progress" {
            return "Two other blocks are still started. End one of them, then start this one."
        }
        if type == "set_setting", title == "open_day" { return "The new day couldn't be opened, so this one stays." }
        let what: String
        switch type {
        case "tick_block", "tick_small_task", "tick_task", "tick_deadline": what = "A tick"
        case "tick_note_task": what = "A tick in a note"
        case "read_progress", "set_book_pct": what = "Book progress"
        case "untick_block", "untick_task", "untick_deadline": what = "An untick"
        case "not_needed_block": what = "A not needed mark"
        case "start_block": what = "A start"
        case "move_block", "missed_tomorrow": what = "A move"
        case "place_task", "place_chunks": what = "A new block"
        case "replan_from_now", "replan_blocks": what = "A replan"
        case "add_small_task": what = "A new small task"
        case "drop_small_task": what = "A dropped small task"
        case "add_task": what = "A new task"
        case "delete_task": what = "A deleted task"
        case "set_setting": what = "A setting change"
        case "start_timer", "extend_timer", "stop_timer": what = "A timer change"
        case "add_pick": what = "A pick"
        case "remove_pick": what = "A removed pick"
        case "send_inbox": what = "Sending the inbox"
        case "skip_plan": what = "Not tonight"
        case "add_capture": what = "A capture"
        case "undo_capture", "undo": what = "An undo"
        case "review_capture", "approve_draft", "resolve_review": what = "A review inbox choice"
        default: what = "A change"
        }
        var line = what
        if let title, !title.isEmpty {
            line += ["add_small_task", "add_task", "add_pick"].contains(type) ? " '\(title)'" : " on '\(title)'"
        }
        line += " didn't count"
        if let reason, !reason.isEmpty { line += ": " + reason }
        return line.replacingOccurrences(of: "\n", with: " ")
    }

    private static func noticeLine(for action: QueuedAction, reason: String?) -> String {
        noticeLine(type: action.type, title: action.targetTitle, reason: reason)
    }
}
