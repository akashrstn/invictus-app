import Foundation
import Observation
import SwiftData

/// The Sunday week screen's state (N9): the cached `week` object with this phone's decisions and
/// chunk picks laid on top until the server's answer catches up. Owned by AppModel; `perform` is
/// wired to the sync engine's queue, so every choice works with no signal.
@MainActor
@Observable
final class WeekStore {
    private(set) var payload: WeekPayload
    /// Task id -> (decision, day) chosen here and not yet in a server answer.
    private(set) var localDecisions: [String: WeekChoice] = [:]
    /// Chunk id -> (picked, day) chosen here and not yet in a server answer.
    private(set) var localChunks: [String: WeekChunkChoice] = [:]

    @ObservationIgnored var perform: ((ActionDraft) -> Void)?

    init(container: ModelContainer?) {
        let state = container.flatMap { try? SyncState.current(in: $0.mainContext) }
        self.payload = WeekPayload.fromCache(state?.weekJSON)
    }

    init(payload: WeekPayload) {
        self.payload = payload
    }

    /// A fresh object from a sync. A local choice the server now agrees with is dropped; one it
    /// does not know yet stays (its action is still queued).
    func serverUpdate(_ fresh: WeekPayload) {
        // Each map is assigned only when it changes: an equal one would still redraw the screen.
        if fresh.week != payload.week {
            if !localDecisions.isEmpty { localDecisions = [:] }
            if !localChunks.isEmpty { localChunks = [:] }
        }
        if payload != fresh { payload = fresh }
        let keptDecisions = localDecisions.filter { id, mine in
            guard let task = fresh.carried.first(where: { $0.id == id }) else { return false }
            return task.decision != mine.decision || task.day != mine.day
        }
        if keptDecisions != localDecisions { localDecisions = keptDecisions }
        let keptChunks = localChunks.filter { id, mine in
            guard let chunk = fresh.chunks.first(where: { $0.id == id }) else { return mine.picked }
            return chunk.picked != mine.picked || chunk.day != mine.day
        }
        if keptChunks != localChunks { localChunks = keptChunks }
    }

    // MARK: - What the screen shows

    var carried: [WeekTask] {
        payload.carried.map { task in
            guard let mine = localDecisions[task.id] else { return task }
            var shown = task
            shown.decision = mine.decision
            shown.day = mine.day
            return shown
        }
    }

    var undecided: Int { carried.filter { $0.decision == nil }.count }

    var chunks: [WeekChunk] {
        payload.chunks.map { chunk in
            guard let mine = localChunks[chunk.id] else { return chunk }
            var shown = chunk
            shown.picked = mine.picked
            shown.day = mine.picked ? mine.day : nil
            return shown
        }
    }

    // MARK: - Choosing

    /// Do (next Monday), schedule (a day of next week) or drop one carried task.
    func decide(_ task: WeekTask, decision: String, day: String? = nil) {
        guard !payload.week.isEmpty, ["do", "schedule", "drop"].contains(decision) else { return }
        let shownDay: String?
        switch decision {
        case "do": shownDay = payload.next.start
        case "schedule":
            guard let day, payload.nextDays.contains(day) else { return }
            shownDay = day
        default: shownDay = nil
        }
        localDecisions[task.id] = WeekChoice(decision: decision, day: shownDay)
        var data: [String: Any] = ["week": payload.week, "task_id": task.id, "decision": decision]
        if decision == "schedule", let day { data["day"] = day }
        perform?(ActionDraft(type: "week_decide", data: data))
    }

    /// Picks a chunk for next week (on the list, or on a day), or takes it off.
    func pick(_ chunk: WeekChunk, picked: Bool, day: String? = nil) {
        guard !payload.week.isEmpty else { return }
        if let day, !payload.nextDays.contains(day) { return }
        localChunks[chunk.id] = WeekChunkChoice(picked: picked, day: picked ? day : nil)
        var data: [String: Any] = ["week": payload.week, "chunk_id": chunk.id]
        if picked {
            if let day { data["day"] = day }
        } else {
            data["remove"] = true
        }
        perform?(ActionDraft(type: "week_pick_chunk", data: data))
    }

    /// The week screen is finished: every carried task has its decision.
    @discardableResult
    func finish() -> Bool {
        guard !payload.week.isEmpty, undecided == 0 else { return false }
        perform?(ActionDraft(type: "week_done", data: ["week": payload.week]))
        return true
    }

    /// "Later": the week screen is passed over with a typed reason (at least 3 characters).
    @discardableResult
    func later(reason: String) -> Bool {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.week.isEmpty, NotTonightRule.isValid(trimmed) else { return false }
        perform?(ActionDraft(type: "week_done", data: ["week": payload.week, "skip_reason": trimmed]))
        return true
    }
}

struct WeekChoice: Equatable {
    let decision: String
    let day: String?
}

struct WeekChunkChoice: Equatable {
    let picked: Bool
    let day: String?
}

/// Words for the week screen, kept apart so tests can check them.
enum WeekWords {
    /// "Mon 14 Dec" for a day key.
    static func day(_ key: String) -> String {
        guard let noon = DayKey.date(day: key, hour: 12, minute: 0) else { return key }
        return LondonFormat.weekdayAndDay.string(from: noon)
    }

    /// "Mon" for a day key.
    static func weekday(_ key: String) -> String {
        String(day(key).prefix(3))
    }

    /// "Sunday 6 December" for the header.
    static func header(_ key: String) -> String {
        guard let noon = DayKey.date(day: key, hour: 12, minute: 0) else { return key }
        return LondonFormat.longDay.string(from: noon)
    }

    static func carriedButton(_ undecided: Int) -> String {
        undecided == 1 ? "Decide 1 Carried Task" : "Decide \(undecided) Carried Tasks"
    }

    static func days(_ n: Int) -> String { n == 1 ? "1 Day" : "\(n) Days" }

    /// The decision as shown beside a carried task.
    static func decision(_ task: WeekTask) -> String? {
        switch task.decision {
        case "do": return "Monday"
        case "schedule": return task.day.map(day) ?? "Scheduled"
        case "drop": return "Dropped"
        default: return nil
        }
    }

    /// "4 of 6 nights planned"
    static func nights(_ n: WeekNights) -> String {
        "\(n.planned) of \(n.of) Nights Planned"
    }
}
