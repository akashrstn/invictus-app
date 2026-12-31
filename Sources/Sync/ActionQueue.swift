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
    /// `shown` is where the phone expects that, to show it there at once; the server finds its own.
    /// `exact`: it goes on that day at that time. Only for a server that says it can (SyncEngine.can).
    static func missedTomorrow(_ id: String, newBlockId: String, shown: DayMoves.Span? = nil, exact: Bool = false) -> ActionDraft {
        var data: [String: Any] = ["block_id": id, "new_block_id": newBlockId]
        if let shown {
            data["shown_day"] = DayKey.key(for: shown.start)
            data["shown_start"] = ISOTime.string(from: shown.start)
            data["shown_end"] = ISOTime.string(from: shown.end)
            if exact {
                data["day"] = DayKey.key(for: shown.start)
                data["start_at"] = ISOTime.string(from: shown.start)
            }
        }
        return ActionDraft(type: "missed_tomorrow", data: data)
    }
    /// Takes a `missedTomorrow` back: the new block goes and the old one is planned again.
    static func undoMissedTomorrow(_ actionId: String, blockId: String, newBlockId: String) -> ActionDraft {
        ActionDraft(type: "undo", data: ["audit_id": actionId + "#undo", "block_id": blockId, "new_block_id": newBlockId])
    }
    /// An open to-do onto a day at a time.
    static func placeTask(_ taskId: String, blockId: String, day: String, start: Date, minutes: Int) -> ActionDraft {
        ActionDraft(type: "place_task", data: ["task_id": taskId, "block_id": blockId, "day": day,
                                               "start_at": ISOTime.string(from: start), "minutes": minutes])
    }
    /// A board chunk onto a day at a time. `title`, `kind` and `first` are only for showing it on
    /// the phone at once; the server reads its own.
    /// `startsCard`: only a start on it, so ticking the block does not finish a card with more to do.
    static func placeChunk(_ chunk: NightChunk, blockId: String, day: String, start: Date, minutes: Int,
                           startsCard: Bool = false) -> ActionDraft {
        var item: [String: Any] = ["chunk": chunk.id, "block_id": blockId, "start_at": ISOTime.string(from: start),
                                   "minutes": minutes, "title": chunk.title, "kind": chunk.kind, "first": chunk.first]
        if let board = chunk.boardId { item["board"] = board }
        if startsCard { item["start"] = true }
        return ActionDraft(type: "place_chunks", data: ["day": day, "items": [item]])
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

    /// With `dueDay` it is one of that day's to-dos (DayActions).
    static func addTask(id: String, list: PlannerTaskList, title: String,
                        area: String? = nil, module: String? = nil, dueDay: String? = nil) -> ActionDraft {
        var data: [String: Any] = ["id": id, "list": list.rawValue, "title": title]
        if let area { data["area"] = area }
        if let module { data["module"] = module }
        if let dueDay { data["due_day"] = dueDay }
        return ActionDraft(type: "add_task", data: data)
    }
    static func tickTask(_ id: String) -> ActionDraft { ActionDraft(type: "tick_task", data: ["id": id]) }
    static func untickTask(_ id: String) -> ActionDraft { ActionDraft(type: "untick_task", data: ["id": id]) }
    static func deleteTask(_ id: String) -> ActionDraft { ActionDraft(type: "delete_task", data: ["id": id]) }
    static func restoreTask(_ id: String) -> ActionDraft { ActionDraft(type: "restore_task", data: ["id": id]) }
    /// `changes` holds only what he changed; NSNull empties a field.
    static func editTask(_ id: String, _ changes: [String: Any]) -> ActionDraft { planner("edit_task", id, changes) }

    // MARK: Events, deadlines, cards and steps (src/planner/actions.js). `base_version` is added as they go out.

    static func planner(_ type: String, _ id: String, _ fields: [String: Any] = [:]) -> ActionDraft {
        ActionDraft(type: type, data: fields.merging(["id": id]) { _, id in id })
    }
    /// One day of a repeating event off, or back on.
    static func skipEventDay(_ id: String, day: String, skip: Bool = true) -> ActionDraft {
        planner("skip_event_day", id, ["day": day, "skip": skip])
    }
    /// One day of a repeating event made different: an event of its own, `newId`, takes that day.
    static func changeEventDay(_ id: String, day: String, newId: String, _ changes: [String: Any]) -> ActionDraft {
        planner("change_event_day", id, changes.merging(["day": day, "new_id": newId]) { _, own in own })
    }
    /// Takes `changeEventDay` back. The event's own row is the first the server wrote (#1); the rest is for the phone.
    static func undoEventDay(_ actionId: String, eventId: String, day: String, newId: String) -> ActionDraft {
        ActionDraft(type: "undo", data: ["audit_id": actionId + "#1", "event_id": eventId, "event_day": day, "new_id": newId])
    }
    /// A birthday's card swiped off Today, or put back.
    static func wishEvent(_ id: String, day: String, done: Bool = true) -> ActionDraft {
        planner("wish_event", id, ["day": day, "done": done])
    }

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
/// off: 2 s, 4 s, 8 s and so on, up to 5 minutes. An action that depends on one still waiting
/// (the same block, timer, gym session and so on) waits behind it, so they always arrive in order.
@MainActor
@Observable
final class ActionQueue {
    static let batchSize = 50
    /// After this many `error` answers an action no longer holds back others by type, only the ones
    /// on the same thing, and he is told once.
    static let stuckAfter = 10

    /// One line for the screen when the server dropped something. The screen clears it.
    var notice: String? = nil {
        // The same words again are not shown anew, so nothing would say they were seen: count from now.
        didSet { noticeSeenAt = notice == oldValue && noticeSeenAt != nil ? now() : nil }
    }
    /// A notice clears itself this long after it was first on screen: the change it names is long
    /// settled by then, and a stale line on Today read as a new fault (6 Dec 2026). One he has not
    /// seen stays.
    static let noticeLasts: TimeInterval = 10 * 60
    @ObservationIgnored private var noticeSeenAt: Date?

    /// The notice is in front of him.
    func noticeSeen() {
        if notice != nil, noticeSeenAt == nil { noticeSeenAt = now() }
    }
    /// How many actions are waiting. Kept in step with the store.
    private(set) var pendingCount = 0
    /// Review inbox choices the server took since the last sync, whose answer does not know them yet.
    private var choicesSent = ReviewChoices()
    /// Days whose plan the server took since the last sync, whose answer does not know them yet.
    private var plannedSent = Set<String>()

    /// The planner's events, deadlines and boards, with what waits here laid over them.
    let planner: PlannerStore

    private let context: ModelContext
    private let api: APIClient
    private let now: () -> Date
    /// Called for each action the server applied, with its answer: the undo toast hangs off an
    /// add_capture's route (N6). Of those whose first answer was lost, only the ones in `lateAnswers`.
    @ObservationIgnored var onApplied: (@MainActor (QueuedAction, ActionResult) -> Void)?
    /// Called when the cached blocks changed here, not through a sync: a tick, a move, a new block or a
    /// day's times were queued, or one was refused and undone. The notifications and the widget hang off it.
    @ObservationIgnored var onBlocksChanged: (@MainActor () -> Void)?
    /// Called for each action the server refused, with the later ones still queued on the same
    /// thing: the stores that lay their own changes over the server's take theirs off, and an Undo
    /// still on offer goes, because it is for a change that never counted.
    @ObservationIgnored var onRefused: (@MainActor (ActionDraft, [ActionDraft]) -> Void)?
    /// Blocks ticked or taken off on this phone, until Today has looked (takeEndedHere).
    @ObservationIgnored private var endedHere = Set<String>()
    @ObservationIgnored private var nextOrder = 0
    /// The `at` of the newest action on each thing (dependencyKeys), in milliseconds since 1970, sent
    /// ones too. Kept in SyncState.
    @ObservationIgnored private var newestAt: [String: Int64] = [:]
    @ObservationIgnored private var isFlushing = false
    /// To-dos put on a day since the app opened, by block id: the ids of the place_task and of
    /// every move after it, so `unplace` can take them back in order.
    @ObservationIgnored private var placings: [String: [String]] = [:]

    init(context: ModelContext, api: APIClient, now: @escaping () -> Date = { AppClock.now() }) {
        self.context = context
        self.api = api
        self.now = now
        let waiting = ((try? context.fetch(FetchDescriptor<QueuedAction>())) ?? []).sorted { $0.order < $1.order }
        self.nextOrder = (waiting.map { $0.order }.max() ?? 0) + 1
        self.pendingCount = waiting.count
        let state = (try? context.fetch(FetchDescriptor<SyncState>()))?.first
        self.planner = PlannerStore(cached: state?.plannerJSON, waiting: waiting)
        if let saved = state?.actionTimesJSON {
            self.newestAt = (try? JSONDecoder().decode([String: Int64].self, from: saved)) ?? [:]
        } else {
            for action in waiting {
                guard let at = ISOTime.parse(action.atISO).map(ActionQueue.milliseconds) else { continue }
                for key in ActionQueue.holdKeys(of: action) { newestAt[key] = max(at, newestAt[key] ?? at) }
            }
            // The first launch of this version with actions waiting: an older one may have noted its own
            // change as the value to go back to, so the next sync brings every row. Once: the times are
            // there from now on.
            if !waiting.isEmpty, let state {
                state.marker = 0
                state.actionTimesJSON = try? JSONEncoder().encode(newestAt)
                try? context.save()
            }
        }
    }

    nonisolated private static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    /// The time a new action carries: now, or a millisecond after the newest one on the same thing when
    /// that is not in the past, so a tick and its undo never tie and the later one wins. Anything else
    /// keeps the real time, also after the clock was put back. A time a day or more ahead (the phone's
    /// clock was wrong) is not followed: the server refuses such times.
    private func nextAt(_ moment: Date, after earlier: Set<String>, about keys: Set<String>) -> Int64 {
        let current = ActionQueue.milliseconds(moment)
        let day: Int64 = 24 * 60 * 60 * 1000
        let ahead = earlier.compactMap { newestAt[$0] }.filter { $0 >= current && $0 < current + day }.max()
        let at = ahead.map { $0 + 1 } ?? current
        // Older ones can only matter again if the clock goes back more than a day.
        newestAt = newestAt.filter { $0.value > current - day }
        for key in keys {
            // Sets logged side by side can carry a time below the newest: the session's end follows the newest.
            let known = newestAt[key].map { $0 < current + day ? $0 : at } ?? at
            newestAt[key] = max(known, at)
        }
        return at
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

    /// What their answer says still counts when it comes at the second try: the blocks a late wake sent on,
    /// and that the server has the timer.
    private static let lateAnswers: Set<String> = ["set_day_times", "start_timer"]

    private static let timerTypes: Set<String> = ["start_timer", "extend_timer", "stop_timer", "start_block", "tick_block",
                                                  "untick_block", "not_needed_block", "undo"]

    /// A change that says which timer runs is still on its way, so the server's answer is older than it.
    var timerWaits: Bool {
        ((try? pending()) ?? []).contains {
            ActionQueue.timerTypes.contains($0.type) && ($0.errorAnswers ?? 0) < ActionQueue.stuckAfter
        }
    }

    /// The rows that queued actions point at, so a sync does not delete what the phone just made.
    func queuedTargetIds(kind: String, createdOnly: Bool) throws -> Set<String> {
        var ids = Set<String>()
        for action in try pending() {
            // The copy a carry over shows on the next day.
            if kind == QueuedAction.targetNewBlock, action.type == "missed_tomorrow",
               let id = action.dataObject["new_block_id"] as? String { ids.insert(id) }
            guard action.targetKind == kind else { continue }
            if createdOnly && !action.createdTarget { continue }
            if let id = action.targetId { ids.insert(id) }
        }
        return ids
    }

    /// What he has dealt with in the review inbox that the last sync still lists: waiting to be sent,
    /// or sent just now. One the server refuses is no longer among them, so it shows again.
    var reviewChoices: ReviewChoices {
        // Read for the screens that show it: it changes with every action queued or answered.
        guard pendingCount > 0 else { return choicesSent }
        var choices = choicesSent
        for action in (try? pending()) ?? [] { choices.add(type: action.type, data: action.dataObject) }
        return choices
    }

    /// The days planned on this phone that the last sync does not know of: a board's chunk put on it, or
    /// the plan set. The other ways onto a day (a to-do, a block carried over) plan nothing on the server.
    var plannedDays: Set<String> {
        // Read for the screens that show it, as above.
        guard pendingCount > 0 else { return plannedSent }
        return ((try? pending()) ?? []).reduce(into: plannedSent) { days, action in
            if let day = ActionQueue.plannedDay(action) { days.insert(day) }
        }
    }

    private static func plannedDay(_ action: QueuedAction) -> String? {
        guard ["place_chunks", "send_inbox"].contains(action.type) else { return nil }
        return action.dataObject["day"] as? String
    }

    /// A sync brought the server's own list, and its word on which days are planned.
    func reviewListArrived() {
        if choicesSent != ReviewChoices() { choicesSent = ReviewChoices() }
        if !plannedSent.isEmpty { plannedSent = [] }
    }

    // MARK: - Enqueue

    /// Saves the action and applies its optimistic change to the cache. Nothing is sent here.
    @discardableResult
    func enqueue(_ draft: ActionDraft) throws -> QueuedAction {
        // What something else changed and has not saved is not this action's to roll back.
        if context.hasChanges { try context.save() }
        let moment = now()
        let json = try JSONSerialization.data(withJSONObject: draft.data)
        let at = nextAt(moment, after: ActionQueue.waitKeys(type: draft.type, data: draft.data),
                        about: ActionQueue.holdKeys(type: draft.type, data: draft.data))
        let action = QueuedAction(id: UUID().uuidString.lowercased(), type: draft.type,
                                  atISO: ISOTime.string(fromMilliseconds: at), dataJSON: json,
                                  createdAt: moment, order: nextOrder)
        nextOrder += 1
        describeTarget(of: action, data: draft.data)
        do {
            context.insert(action)
            try applyOptimistic(action)
            try SyncState.current(in: context).actionTimesJSON = try? JSONEncoder().encode(newestAt)
            try context.save()
        } catch {
            // Not left behind: the next save would keep it after all, beside the one he then tries again.
            context.rollback()
            throw error
        }
        if ["tick_block", "not_needed_block"].contains(action.type), let id = action.targetId { endedHere.insert(id) }
        pendingCount += 1
        trackPlacing(action)
        if ActionQueue.changesBlocks(action) { onBlocksChanged?() }
        if action.targetKind == QueuedAction.targetPlanner { planner.show(try pending()) }
        return action
    }

    /// Whether an action changes what the notifications and the widget show: a block, a day's times, the
    /// day that is open, or a night he has planned or will not plan.
    private static func changesBlocks(_ action: QueuedAction) -> Bool {
        if ["skip_plan", "send_inbox"].contains(action.type) || (action.type == "set_setting" && action.targetId == OpenDay.settingKey) {
            return true
        }
        return [QueuedAction.targetBlock, QueuedAction.targetBlockTime, QueuedAction.targetNewBlock,
         QueuedAction.targetReplan, QueuedAction.targetDayTimes].contains(action.targetKind)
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
        if PlannerRows.covers(type: action.type, data: data) {
            action.targetKind = QueuedAction.targetPlanner
            action.targetId = (data["id"] ?? data["event_id"]) as? String
            // As it is called now: he may be renaming it.
            action.targetTitle = action.targetId.flatMap { planner.rows.title(type: action.type, id: $0) } ?? data["title"] as? String
            return
        }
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
        case "add_task", "tick_task", "untick_task", "delete_task", "restore_task":
            action.targetKind = QueuedAction.targetPlannerTask
            action.targetId = data["id"] as? String
            action.targetTitle = data["title"] as? String
            action.createdTarget = action.type == "add_task"
            action.optimisticValue = ["untick_task", "restore_task"].contains(action.type) ? "" : action.atISO
        case "edit_task":
            action.targetKind = QueuedAction.targetTaskEdit
            action.targetId = data["id"] as? String
            // The fields are read from the data; this only marks that there is a change to show.
            action.optimisticValue = action.atISO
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
            // An undo with a new block is a carry over taken back; any other takes its block off the day.
            let isCarryUndo = action.type == "undo" && data["new_block_id"] != nil
            action.optimisticValue = isCarryUndo ? Block.statePlanned : Block.stateNotNeeded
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
            action.targetTitle = "your day" // in a sentence
            action.optimisticValue = "moved"
        case "start_timer":
            // Changes no row here; only so that a refusal can name its block.
            action.targetKind = QueuedAction.targetNone
            action.targetTitle = (data["block_id"] as? String).flatMap { id in (try? block(id))?.title }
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

    /// The fields of a to-do he can empty, by the name the server gives them.
    private static let taskFields: [(String, ReferenceWritableKeyPath<PlannerTask, String?>)] = [
        ("area", \.area), ("due_day", \.dueDay), ("anchor", \.anchor),
    ]

    /// Makes the cache show the action as done, remembering what was there before.
    /// Does nothing when the row is not in the cache (for example after the plan was replaced).
    /// `replaying` when it is put back after a rewind, with the setting keys a sync just brought.
    private func applyOptimistic(_ action: QueuedAction, replaying: Bool = false,
                                 settingsFromServer: Set<String> = []) throws {
        guard let id = action.targetId, let value = action.optimisticValue else { return }
        switch action.targetKind {
        case QueuedAction.targetBlock:
            guard let row = try block(id) else { return }
            action.targetTitle = row.title
            action.previousValue = row.state
            row.state = value
            try showCarried(action, from: row)
        case QueuedAction.targetBlockTime:
            guard let row = try block(id), let end = action.dataObject["end_at"] as? String else { return }
            action.targetTitle = row.title
            action.previousValue = row.startAt + "|" + row.endAt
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
                                           module: data["module"] as? String, dueDay: data["due_day"] as? String,
                                           changedAt: action.atISO))
            } else if let row = try plannerTask(id) {
                action.targetTitle = row.title
                if ["delete_task", "restore_task"].contains(action.type) {
                    action.previousValue = row.deletedAt
                    row.deletedAt = value.isEmpty ? nil : value
                } else {
                    action.previousValue = row.doneAt
                    row.doneAt = value.isEmpty ? nil : value
                }
            }
        case QueuedAction.targetTaskEdit:
            guard let row = try plannerTask(id) else { return }
            action.targetTitle = row.title
            let data = action.dataObject
            var before: [String: String] = [:]
            for (name, path) in ActionQueue.taskFields where data[name] != nil {
                before[name] = row[keyPath: path] ?? ""
                row[keyPath: path] = data[name] as? String
            }
            if let title = data["title"] as? String {
                before["title"] = row.title
                row.title = title
            }
            action.previousValue = (try? JSONEncoder().encode(before)).flatMap { String(data: $0, encoding: .utf8) }
        case QueuedAction.targetDeadline:
            guard let row = try deadline(id) else { return }
            action.targetTitle = row.title
            action.previousValue = row.ticked ? "true" : "false"
            row.ticked = (value == "true")
        case QueuedAction.targetSetting:
            if let row = try setting(id) {
                // Still the row this action made, unless the server now has the key as well.
                let ownRow = replaying && action.previousValue == nil && !settingsFromServer.contains(id)
                if !ownRow { action.previousValue = row.value }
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
    /// `refused`: for good, so a block the phone made for it goes too. While a sync writes, it stays.
    private func revertOptimistic(_ action: QueuedAction, refused: Bool) throws {
        guard let id = action.targetId, let value = action.optimisticValue else { return }
        switch action.targetKind {
        case QueuedAction.targetBlock:
            try hideCarried(action, refused: refused)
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
            } else if ["delete_task", "restore_task"].contains(action.type) {
                if (row.deletedAt ?? "") == value { row.deletedAt = action.previousValue }
            } else if (row.doneAt ?? "") == value {
                row.doneAt = action.previousValue
            }
        case QueuedAction.targetTaskEdit:
            guard let row = try plannerTask(id), let saved = action.previousValue?.data(using: .utf8),
                  let before = try? JSONDecoder().decode([String: String].self, from: saved) else { return }
            let data = action.dataObject
            for (name, path) in ActionQueue.taskFields {
                guard let was = before[name], row[keyPath: path] == data[name] as? String else { continue }
                row[keyPath: path] = was.isEmpty ? nil : was
            }
            if let was = before["title"], row.title == data["title"] as? String { row.title = was }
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
            // Later changes to the day are undone first (rewind), so this is what it was. The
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
                         chunkId: item["chunk"] as? String, firstStep: first.isEmpty ? nil : first,
                         board: item["board"] as? String)
        }
        context.insert(made)
    }

    /// Carried over: a copy shows on the next day at once, and the server's row replaces it. Its undo
    /// takes that block off again.
    private func showCarried(_ action: QueuedAction, from row: Block) throws {
        let data = action.dataObject
        guard let newId = data["new_block_id"] as? String else { return }
        let made = try block(newId)
        if action.type == "undo" {
            made?.state = Block.stateNotNeeded
            return
        }
        guard made == nil, let day = data["shown_day"] as? String, let start = data["shown_start"] as? String,
              let end = data["shown_end"] as? String else { return }
        context.insert(Block(id: newId, day: day, startAt: start, endAt: end, title: row.title, kind: row.kind,
                             chunkId: row.chunkId, linkType: row.linkType, link: row.link, firstStep: row.firstStep,
                             board: row.board, lane: row.lane))
    }

    private func hideCarried(_ action: QueuedAction, refused: Bool) throws {
        guard let newId = action.dataObject["new_block_id"] as? String, let made = try block(newId) else { return }
        if action.type == "undo" {
            if made.state == Block.stateNotNeeded { made.state = Block.statePlanned }
        } else if refused, made.changedAt == nil {
            // Never on the server: only its own rows carry a time.
            context.delete(made)
        }
    }

    /// A replan's moves on the cache: Now blocks take their new times, Later blocks are not
    /// needed. What each block was before is kept so a dropped replan can be undone.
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
        if let data = try? JSONSerialization.data(withJSONObject: before) {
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

    /// Takes every queued change off the cache, newest first, so it holds the server's values while
    /// a sync writes to it. `reapplyOptimistic` then records the right undo values, even for a row
    /// the server left out because it had not changed.
    func rewindOptimistic() throws {
        try rewind(try pending())
    }

    /// Rows the phone made itself stay: the server has no value to go back to.
    private func rewind(_ actions: [QueuedAction]) throws {
        for action in actions.reversed() where !action.createdTarget {
            if action.targetKind == QueuedAction.targetSetting && action.previousValue == nil { continue }
            try revertOptimistic(action, refused: false)
        }
    }

    /// After fresh rows arrived from the server: puts the optimistic changes of everything still
    /// queued back on top, oldest first, so a queued tick does not flicker back to unticked.
    /// `settingsFromServer` are the setting keys that came with them. The caller saves.
    func reapplyOptimistic(settingsFromServer: Set<String> = []) throws {
        for action in try pending() {
            try applyOptimistic(action, replaying: true, settingsFromServer: settingsFromServer)
        }
    }

    // MARK: - Order

    /// What an action is about: two actions that share a key must reach the server in order.
    /// Ids are unique across kinds, so a new timer's `id` and a later `timer_id` match.
    nonisolated static func dependencyKeys(type: String, data: [String: Any]) -> Set<String> {
        var keys = Set<String>()
        for name in ["id", "session_id", "timer_id", "block_id", "new_block_id", "pick_id", "task_id", "capture_id",
                     "item_id", "chunk_id", "deadline_key", "path", "new_id", "event_id"] {
            if let value = data[name] as? String { keys.insert(value) }
        }
        // A replan's moves, and the chunks placed.
        for name in ["moves", "items"] {
            for part in data[name] as? [[String: Any]] ?? [] {
                if let id = part["block_id"] as? String { keys.insert(id) }
            }
        }
        if type == "set_setting", let key = data["key"] as? String { keys.insert("setting|" + key) }
        if type == "set_day_times" || type == "replan_blocks", let day = data["day"] as? String {
            keys.insert("day|" + day)
        }
        if type == "tick_routine_step", let routine = data["routine"] as? String,
           let day = data["day"] as? String, let step = data["step"] as? Int {
            keys.insert("\(routine)|\(day)|\(step)")
        }
        if type == "set_next_target", let exercise = data["exercise"] as? String {
            keys.insert("target|" + exercise)
        }
        if let session = data["session_id"] as? String {
            if type == "log_set", let exercise = data["exercise"] as? String, let set = data["set_no"] as? Int {
                keys.insert("set|\(session)|\(exercise)|\(set)")
            }
            if type == "swap_exercise", let slot = data["slot"] as? String { keys.insert("slot|\(session)|\(slot)") }
        }
        return keys
    }

    /// Changes inside a gym session: each needs the session to have started, not the ones beside it.
    nonisolated private static let inSession: Set<String> = ["log_set", "swap_exercise"]

    /// What an action waits for: an older one still here that holds one of these.
    nonisolated static func waitKeys(type: String, data: [String: Any]) -> Set<String> {
        var keys = dependencyKeys(type: type, data: data)
        // The end of a session comes after all its sets.
        if type == "end_gym_session", let session = data["session_id"] as? String { keys.insert("in|" + session) }
        return keys
    }

    /// What later actions wait for while this one is here.
    nonisolated static func holdKeys(type: String, data: [String: Any]) -> Set<String> {
        var keys = dependencyKeys(type: type, data: data)
        if inSession.contains(type), let session = data["session_id"] as? String {
            keys.remove(session)
            keys.insert("in|" + session)
        }
        return keys
    }

    /// Actions the server works out from everything before them of these types: sending the inbox
    /// needs the picks, finishing the week its decisions, and a replan the other blocks' states.
    nonisolated private static func mustFollow(_ type: String) -> Set<String> {
        switch type {
        case "send_inbox": return ["add_pick", "remove_pick"]
        case "week_done": return ["week_decide", "week_pick_chunk"]
        case "replan_blocks", "replan_from_now":
            return ["tick_block", "untick_block", "not_needed_block", "start_block", "replan_blocks", "replan_from_now"]
        default: return []
        }
    }

    /// Actions that take or shift time on a day: the server refuses one that lands on a block which
    /// has not moved out of the way yet, so they keep their order also across blocks.
    nonisolated private static let needsRoom: Set<String> = [
        "move_block", "place_task", "place_chunks", "missed_tomorrow", "undo", "set_day_times", "send_inbox",
        "replan_blocks", "replan_from_now",
    ]
    /// Those, and the ones that free time or take it back.
    nonisolated private static let changesRoom: Set<String> = needsRoom.union(["tick_block", "untick_block", "not_needed_block"])

    private static func waitKeys(of action: QueuedAction) -> Set<String> {
        waitKeys(type: action.type, data: action.dataObject)
    }
    private static func holdKeys(of action: QueuedAction) -> Set<String> {
        holdKeys(type: action.type, data: action.dataObject)
    }

    /// Only the newest reading position of a chapter is sent, with the furthest he got (the server keeps
    /// the furthest too). Not while a request is out: called before each batch is picked.
    private func dropOlderReadProgress() throws {
        var newest: [String: QueuedAction] = [:]
        var dropped = false
        for action in try pending().reversed() where action.type == "read_progress" {
            let data = action.dataObject
            guard let path = data["path"] as? String else { continue }
            guard let kept = newest[path] else {
                newest[path] = action
                continue
            }
            var keptData = kept.dataObject
            if let far = data["fraction"] as? Double, far > (keptData["fraction"] as? Double ?? 0) {
                keptData["fraction"] = far
                kept.dataJSON = try JSONSerialization.data(withJSONObject: keptData)
            }
            context.delete(action)
            dropped = true
        }
        if !dropped { return }
        try context.save()
        pendingCount = try pending().count
    }

    /// The next actions to send, oldest first, at most a batch. An action waits while an older one it
    /// depends on is still here, even one due now: in the same request the server could answer
    /// `error` for the older and still take the newer. One that needs room on a day waits only for
    /// older ones left out of this batch, so pushing ten blocks along is still one request. What the
    /// server keeps answering `error` to, and what waits on that, holds back only its own thing.
    private func nextBatch(force: Bool, tried: Set<String>, moment: Date) throws -> [QueuedAction] {
        var batch: [QueuedAction] = []
        var heldKeys = Set<String>()
        var heldTypes = Set<String>()
        var roomWaits = false
        var stuckKeys = Set<String>()
        for action in try pending() {
            let waits = ActionQueue.waitKeys(of: action), holds = ActionQueue.holdKeys(of: action)
            // The Undo of Not Needed: the server takes a timer on a block that is off the day only when the
            // block's own start is in the same request.
            let isLed = action.type == "start_block" && batch.last?.type == "start_timer"
                && batch.last?.dataObject["block_id"] as? String == action.dataObject["block_id"] as? String
            let mustWait = (!isLed && !heldKeys.isDisjoint(with: waits))
                || !heldTypes.isDisjoint(with: ActionQueue.mustFollow(action.type))
                || (roomWaits && ActionQueue.needsRoom.contains(action.type))
            let isStuck = (action.errorAnswers ?? 0) >= ActionQueue.stuckAfter || !stuckKeys.isDisjoint(with: waits)
            heldKeys.formUnion(holds)
            if isStuck { stuckKeys.formUnion(holds) } else { heldTypes.insert(action.type) }
            let isDue = force || (action.nextTryAt.map { $0 <= moment } ?? true)
            if mustWait || tried.contains(action.id) || !isDue {
                if !isStuck && ActionQueue.changesRoom.contains(action.type) { roomWaits = true }
                continue
            }
            batch.append(action)
            if batch.count == ActionQueue.batchSize { break }
        }
        return batch
    }

    // MARK: - Flush

    /// Sends the due actions, oldest first, 50 a request, until none are due.
    /// `force` ignores the backoff (used when the network comes back or the app is opened).
    /// Throws `APIError` when a request fails; the actions in it stay queued.
    func flush(force: Bool = false) async throws {
        if isFlushing { return }
        if let at = noticeSeenAt, now().timeIntervalSince(at) > ActionQueue.noticeLasts { notice = nil }
        isFlushing = true
        defer { isFlushing = false }

        var droppedLines: [String] = []
        var stuckLines: [String] = []
        // Each action goes out at most once a flush, so a kept one cannot loop.
        var tried = Set<String>()
        while true {
            try dropOlderReadProgress()
            let batch = try nextBatch(force: force, tried: tried, moment: now())
            if batch.isEmpty { break }

            for action in batch { tried.insert(action.id) }
            let payloads = try batch.map { ActionPayload(id: $0.id, type: $0.type, at: $0.atISO, dataJSON: try wireData($0)) }
            let results: [ActionResult]
            do {
                results = try await api.send(actions: payloads)
            } catch {
                // A 401 is not the action's fault: keep the queue as it is until the phone is paired again.
                if (error as? APIError) != .unauthorised {
                    for action in batch { postpone(action) }
                }
                try context.save()
                publish(droppedLines + stuckLines)
                throw error
            }

            var resultById: [String: ActionResult] = [:]
            for result in results { resultById[result.id] = result }
            var blocksChanged = false
            var plannerServer = planner.server
            var plannerTouched = false
            do {
                for action in batch {
                    var outcome = resultById[action.id]?.result ?? "error"
                    // The first answer was lost: `first` says what it was. An older server leaves that out,
                    // but only a refusal carries a reason.
                    let first = resultById[action.id]?.first
                    if outcome == "duplicate", first == "dropped" || (first == nil && resultById[action.id]?.reason != nil) {
                        outcome = "dropped"
                    }
                    switch outcome {
                    case "applied", "duplicate":
                        let isLate = first == "applied" && ActionQueue.lateAnswers.contains(action.type)
                        if outcome == "applied" || isLate, let result = resultById[action.id] {
                            onApplied?(action, result)
                        } else if first != "applied" {
                            // The first answer was lost, and it may have been a refusal.
                            try askForEverything()
                        }
                        // That day may have had it already: then the server made no block, and the copy shown
                        // there must go.
                        if action.type == "missed_tomorrow", action.dataObject["shown_day"] != nil { try askForEverything() }
                        let answer = resultById[action.id]
                        if action.targetKind == QueuedAction.targetPlanner {
                            plannerServer.settle(type: action.type, data: action.dataObject, at: action.atISO,
                                                 version: answer?.version, newVersion: answer?.newVersion)
                            plannerTouched = true
                        } else if let version = answer?.version, let id = action.targetId,
                                  [QueuedAction.targetPlannerTask, QueuedAction.targetTaskEdit].contains(action.targetKind) {
                            // The next change to this to-do has to name it.
                            try plannerTask(id)?.version = version
                        }
                        choicesSent.add(type: action.type, data: action.dataObject)
                        if let day = ActionQueue.plannedDay(action) { plannedSent.insert(day) }
                        context.delete(action)
                    case "dropped":
                        if action.targetKind == QueuedAction.targetPlanner { plannerTouched = true }
                        // The server never did it, so there is nothing of it to undo.
                        if let block = action.targetId { placings[block]?.removeAll { $0 == action.id } }
                        try undoRefused(action)
                        try askForEverything()
                        if ActionQueue.changesBlocks(action) { blocksChanged = true }
                        let reason = resultById[action.id]?.reason
                        if !ActionQueue.alreadyOver(type: action.type, title: action.targetTitle, reason: reason) {
                            droppedLines.append(ActionQueue.noticeLine(for: action, reason: reason))
                        }
                        context.delete(action)
                    default:
                        // `error`, or no result at all: try again later with the same id.
                        postpone(action)
                        let answers = (action.errorAnswers ?? 0) + 1
                        action.errorAnswers = answers
                        if answers == ActionQueue.stuckAfter {
                            stuckLines.append(ActionQueue.stuckLine(type: action.type, title: action.targetTitle))
                        }
                    }
                }
                if plannerTouched, planner.isLoaded, plannerServer != planner.server {
                    try SyncState.current(in: context).plannerJSON = PlannerStore.cacheData(plannerServer)
                }
                try context.save()
            } catch {
                // Not half of it: with a change left undone the cache would show the wrong thing. The actions
                // are still here, and the server answers them the same way again.
                context.rollback()
                throw error
            }
            pendingCount = try pending().count
            if plannerTouched { planner.take(planner.isLoaded ? plannerServer : nil, waiting: try pending()) }
            if blocksChanged { onBlocksChanged?() }
        }
        publish(droppedLines + stuckLines)
    }

    /// An action's data as it goes out. A change to a planner row names the version it was made on: the one
    /// the phone knows now, which an earlier change of his own may have moved on since he made it.
    private func wireData(_ action: QueuedAction) throws -> Data {
        guard let id = action.targetId else { return action.dataJSON }
        let version: Int?
        if action.targetKind == QueuedAction.targetTaskEdit {
            version = try plannerTask(id)?.version
        } else if action.targetKind == QueuedAction.targetPlanner, PlannerRows.needsVersion(action.type) {
            version = planner.server.version(type: action.type, id: id)
        } else {
            return action.dataJSON
        }
        guard let version else { return action.dataJSON }
        var data = action.dataObject
        data["base_version"] = version
        return try JSONSerialization.data(withJSONObject: data)
    }

    /// Undoes a refused action underneath the later ones: they come off, it is undone, and they go
    /// back on with undo values that no longer hold the refused change.
    private func undoRefused(_ action: QueuedAction) throws {
        let later = try pending().filter { $0.order > action.order }
        try rewind(later)
        try revertOptimistic(action, refused: true)
        // A setting row taken away here can be made again by a later edit with the same unique key:
        // the removal is saved first.
        if action.targetKind == QueuedAction.targetSetting { try context.save() }
        for edit in later { try applyOptimistic(edit, replaying: true) }

        guard let onRefused else { return }
        let keys = ActionQueue.holdKeys(of: action)
        let related = later.filter { !ActionQueue.waitKeys(of: $0).isDisjoint(with: keys) }
        onRefused(ActionDraft(type: action.type, data: action.dataObject),
                  related.map { ActionDraft(type: $0.type, data: $0.dataObject) })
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
        notice = lines.count == 1 ? first : first + " (and \(lines.count - 1) more)" // in a sentence
    }

    /// A stop for a timer or gym session that has already ended, which the app also sends by itself
    /// to tidy up a forgotten one: the outcome is what was wanted, so there is nothing to tell him.
    /// The same for a day opened offline that is over by the time it is sent: a later one is open.
    nonisolated static func alreadyOver(type: String, title: String? = nil, reason: String?) -> Bool {
        if type == "set_setting", title == OpenDay.settingKey { return reason == "day is past" }
        // Its undo has nothing to take back when the change itself was refused, which he has been told.
        if type == "undo" { return reason == "no such change" }
        // More time for a timer whose start was refused, which he has been told.
        if type == "extend_timer" { return reason == "no such timer" }
        guard type == "stop_timer" || type == "end_gym_session" else { return false }
        return ["older than current state", "no such timer", "no such session"].contains(reason ?? "") // not a label
    }

    /// "A tick on 'Module A: read chapter 2' didn't count: block replaced"
    nonisolated static func noticeLine(type: String, title: String?, reason: String?) -> String {
        if type == "replan_blocks" {
            switch reason {
            case "unknown action", "unknown action type":
                return "Replan needs the server update, so nothing moved."
            case "overlap", "no room", "slot in the past":
                return "Those times are taken now, so nothing moved. Today shows new ones."
            default:
                return "Your day changed before the new times arrived, so nothing moved. Today shows new ones."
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
            let name = title.flatMap { $0.isEmpty ? nil : "'\($0)'" } ?? "The block" // in a sentence
            switch reason {
            // The server found no gap, and it keeps work out of the evening.
            case "no room": return "That day has no room left for \(name), so it stays as it was."
            case "overlap", "not on that day": return "\(name) didn't fit there any more, so it stays as it was."
            case "slot in the past": return "That time has passed, so \(name) stays as it was."
            case "day is past": return "That day is over, so \(name) stays as it was."
            // Also said when its block was taken off, or was on an earlier day.
            case "job already placed": return "\(name) has had a time before, so it wasn't added again. It's still on your to-do list."
            case "stale", "block replaced", "not planned": return "\(name) had changed meanwhile, so it stays as it is."
            default: break
            }
        }
        if type == "start_timer", reason == "not open" { // not a label
            let name = title.flatMap { $0.isEmpty ? nil : "'\($0)'" } ?? "That block" // in a sentence
            return "\(name) was already ended somewhere else, so no timer is running on it."
        }
        if type == "extend_timer", reason == "timer not running" { // not a label
            return "That timer had already stopped somewhere else, so no time was added."
        }
        if ["tick_task", "untick_task", "tick_step", "untick_step"].contains(type), reason == "older than current state" { // not a label
            let name = title.flatMap { $0.isEmpty ? nil : "'\($0)'" } ?? "That" // in a sentence
            return type.hasPrefix("tick_") ? "\(name) was opened again somewhere else after you ticked it, so it's still open."
                : "\(name) was ticked somewhere else after you opened it again, so it's done."
        }
        if type == "edit_task" || PlannerRows.covers(type: type, data: [:]) {
            let name = title.flatMap { $0.isEmpty ? nil : "'\($0)'" } ?? "That" // in a sentence
            if reason == "stale" { return "\(name) had just been changed somewhere else, so it stays as it is there. Try yours again." }
            if reason?.hasPrefix("no such") == true { return "\(name) isn't in the planner any more, so nothing changed." }
        }
        if ["tick_block", "untick_block", "not_needed_block", "start_block"].contains(type), reason == "older than current state" { // not a label
            let name = title.flatMap { $0.isEmpty ? nil : "'\($0)'" } ?? "That block" // in a sentence
            return "\(name) was changed somewhere else after that, so it stays as it is there."
        }
        if type == "untick_block", reason == "overlap" {
            return "Something else has that time now, so \(title.map { "'\($0)'" } ?? "the block") stays as it was." // in a sentence
        }
        if type == "start_block", reason == "two cards already in progress" {
            return "Two other blocks are still started. End one of them, then start this one."
        }
        if type == "set_setting", title == "open_day" { return "The new day couldn't be opened, so this one stays." }
        var line = subject(type: type, title: title) + " didn't count" // in a sentence
        if let reason, !reason.isEmpty { line += ": " + reason }
        return line.replacingOccurrences(of: "\n", with: " ")
    }

    /// "A tick on 'Module A: read chapter 2' hasn't been saved yet: ..."
    nonisolated static func stuckLine(type: String, title: String?) -> String {
        let line = subject(type: type, title: title)
            + " hasn't been saved yet: the server has a problem with it. The phone keeps trying."
        return line.replacingOccurrences(of: "\n", with: " ")
    }

    // labels off: the first words of a sentence
    /// "A tick on 'Module A: read chapter 2'"
    nonisolated private static func subject(type: String, title: String?) -> String {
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
        case "add_event": what = "A new event"
        case "add_deadline": what = "A new deadline"
        case "add_chunk": what = "A new card"
        case "add_step": what = "A new step"
        case "finish_chunk", "tick_step", "done_deadline": what = "A tick"
        case "reopen_chunk", "untick_step", "reopen_deadline": what = "An untick"
        case "delete_event", "delete_deadline", "delete_chunk", "delete_step": what = "A delete"
        case "restore_task", "restore_event", "restore_deadline", "restore_chunk", "restore_step", "restore_lane":
            what = "Bringing it back"
        case "set_setting": what = "A setting change"
        case "set_day_times": what = "A new wake up or sleep time"
        case "start_timer", "extend_timer", "stop_timer": what = "A timer change"
        case "add_pick": what = "A pick"
        case "remove_pick": what = "A removed pick"
        case "send_inbox": what = "Sending the inbox"
        case "skip_plan": what = "Not tonight"
        case "add_capture": what = "A capture"
        case "undo_capture", "undo": what = "An undo"
        case "review_capture", "approve_draft", "resolve_review": what = "A choice in Ideas to sort"
        default: what = "A change"
        }
        guard let title, !title.isEmpty else { return what }
        return what + ((type.hasPrefix("add_") && type != "add_capture") ? " '\(title)'" : " on '\(title)'")
    }
    // labels on

    private static func noticeLine(for action: QueuedAction, reason: String?) -> String {
        noticeLine(type: action.type, title: action.targetTitle, reason: reason)
    }
}
