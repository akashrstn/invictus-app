import Foundation
import Observation
import SwiftData

/// What a routine block opens to: the cached routines object, with the steps ticked on this phone
/// laid on top until the server's answer catches up. Owned by AppModel; `perform` is wired to the
/// sync engine's queue (tick_routine_step), so a tick works with no signal.
@MainActor
@Observable
final class RoutinesStore {
    private(set) var payload: RoutinesPayload
    /// "<routine>|<day>|<step>" -> ticked, for ticks made here and not yet in a server answer.
    private(set) var localTicks: [String: Bool] = [:]

    @ObservationIgnored var perform: ((ActionDraft) -> Void)?

    init(container: ModelContainer?) {
        let state = container.flatMap { try? SyncState.current(in: $0.mainContext) }
        self.payload = RoutinesPayload.fromCache(state?.routinesJSON)
    }

    init(payload: RoutinesPayload) {
        self.payload = payload
    }

    /// A fresh object from a sync. A local tick the server now agrees with is dropped; one it does
    /// not know yet stays (its action is still queued).
    func serverUpdate(_ fresh: RoutinesPayload) {
        if payload != fresh { payload = fresh }
        let ticks = localTicks.filter { key, value in
            let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, let step = Int(parts[2]) else { return false }
            let server = fresh.run(routine: parts[0], day: parts[1])?.steps.first { $0.step == step }?.done ?? false
            return server != value
        }
        // Assigned only when a tick was settled: an equal map would still redraw the routine.
        if ticks != localTicks { localTicks = ticks }
    }

    /// The server refused a tick: it comes off, so the step shows what the server has. A later tick
    /// of the same step still queued keeps its place.
    func refused(_ draft: ActionDraft, later: [ActionDraft]) {
        guard let key = RoutinesStore.key(of: draft) else { return }
        if later.contains(where: { RoutinesStore.key(of: $0) == key }) { return }
        localTicks[key] = nil
    }

    private static func key(of draft: ActionDraft) -> String? {
        guard draft.type == "tick_routine_step", let routine = draft.data["routine"] as? String,
              let day = draft.data["day"] as? String, let step = draft.data["step"] as? Int else { return nil }
        return key(routine, day, step)
    }

    private static func key(_ routine: String, _ day: String, _ step: Int) -> String { "\(routine)|\(day)|\(step)" }

    /// Step `step` (1-based) ticked today?
    func isTicked(routine: String, day: String, step: Int) -> Bool {
        if let mine = localTicks[RoutinesStore.key(routine, day, step)] { return mine }
        return payload.run(routine: routine, day: day)?.steps.first { $0.step == step }?.done ?? false
    }

    func tickedCount(_ routine: RoutineInfo, day: String) -> Int {
        (0..<routine.steps.count).filter { isTicked(routine: routine.name, day: day, step: $0 + 1) }.count
    }

    /// Flips a step and queues it for the server.
    func toggle(routine: RoutineInfo, day: String, step: Int) {
        let next = !isTicked(routine: routine.name, day: day, step: step)
        localTicks[RoutinesStore.key(routine.name, day, step)] = next
        var data: [String: Any] = ["routine": routine.name, "day": day, "step": step, "done": next]
        if step - 1 < routine.steps.count { data["text"] = routine.steps[step - 1] }
        perform?(ActionDraft(type: "tick_routine_step", data: data))
    }

    /// The line under the routines list: offered only when every active routine holds.
    static func addLine(_ payload: RoutinesPayload) -> String {
        if payload.active.isEmpty { return "No routines yet. Start one from the Routine template in Obsidian." }
        if payload.canAdd { return "Every routine is holding at 80% over 14 days. You can add a new one from the Routine template in Obsidian." }
        let names = payload.short.map { "\($0.name) (\($0.reason))" }.joined(separator: ", ")
        return "Add a new routine once these hold at 80% over 14 days: \(names)."
    }
}
