import Foundation
import Observation
import SwiftData

/// The session being logged on this phone. It is the truth on the phone while it runs, so the Gym
/// tab works in a basement with no signal: every change is saved here at once and queued as an
/// action for the server, which applies each action id once.
struct LocalGymSession: Codable, Equatable {
    var id: String
    var split: String
    var day: String
    var startedAt: Date
    var endedAt: Date?
    var sets: [LocalGymSet]
    /// Slot key -> the exercise picked for a pick-one group.
    var choices: [String: String]

    var isRunning: Bool { endedAt == nil }

    func sets(of exercise: String) -> [LocalGymSet] {
        sets.filter { $0.exercise == exercise }.sorted { $0.setNo < $1.setNo }
    }
}

struct LocalGymSet: Codable, Equatable, Identifiable {
    var id: String
    var exercise: String
    var setNo: Int
    var reps: Int
    var weight: Double?
    var at: Date
}

/// What the Gym tab reads and does: the cached gym payload, the session being logged, and the
/// actions that change them. Owned by AppModel; `perform` is wired to the sync engine's queue.
@MainActor
@Observable
final class GymStore {
    private(set) var payload: GymPayload
    private(set) var local: LocalGymSession?

    /// Queues an action (the sync engine's `perform`). Nil until paired.
    @ObservationIgnored var perform: ((ActionDraft) -> Void)?
    @ObservationIgnored private let context: ModelContext?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let newId: () -> String

    init(container: ModelContainer?, now: @escaping () -> Date = { AppClock.now() },
         newId: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        self.context = container?.mainContext
        self.now = now
        self.newId = newId
        let state = container.flatMap { try? SyncState.current(in: $0.mainContext) }
        self.payload = GymPayload.fromCache(state?.gymJSON)
        self.local = state?.gymLocalJSON.flatMap { try? JSONDecoder().decode(LocalGymSession.self, from: $0) }
    }

    // MARK: - From the server

    /// A fresh payload from a sync. A local session the server has seen ended is cleared.
    func serverUpdate(_ fresh: GymPayload) {
        payload = fresh
        if let mine = local, mine.endedAt != nil {
            let today = DayKey.key(for: now())
            let serverEnded = fresh.session?.id == mine.id && fresh.session?.endedAt != nil
            if serverEnded || mine.day != today { setLocal(nil) }
        }
    }

    // MARK: - Reading

    /// The session to show: this phone's, else the one the server knows about.
    var session: LocalGymSession? {
        if let local { return local }
        guard let server = payload.session else { return nil }
        let today = DayKey.key(for: now())
        guard server.endedAt == nil || server.day == today else { return nil }
        return LocalGymSession(
            id: server.id, split: server.split, day: server.day,
            startedAt: ISOTime.parse(server.startedAt) ?? now(),
            endedAt: server.endedAt.flatMap { ISOTime.parse($0) },
            sets: server.sets.map {
                LocalGymSet(id: $0.id, exercise: $0.exercise, setNo: $0.setNo, reps: $0.reps, weight: $0.weight,
                            at: $0.at.flatMap { ISOTime.parse($0) } ?? now())
            },
            choices: server.choices)
    }

    /// A session is running on this phone (counts for the 22:00 lock, D57).
    var isRunning: Bool { session?.isRunning ?? false }

    /// The split to show first: the running session's, then today's, tomorrow's, then the first.
    var defaultSplit: String? {
        if let running = session, running.isRunning { return running.split }
        return payload.todaySplit ?? payload.tomorrowSplit ?? payload.splits.first?.name
    }

    func exercise(_ name: String) -> GymExercise {
        payload.exercises[name] ?? GymExercise(name: name, missing: true)
    }

    /// The exercise done in a slot: the session's choice, else the first option.
    func chosen(_ slot: GymSlot) -> String {
        if let pick = session?.choices[slot.key], slot.options.contains(pick) { return pick }
        return slot.options.first ?? slot.key
    }

    /// Sets logged for an exercise in the session on `split` (none when another split runs).
    func loggedSets(_ exercise: String, split: String) -> [LocalGymSet] {
        guard let session, session.split == split else { return [] }
        return session.sets(of: exercise)
    }

    func isDone(_ slot: GymSlot, split: String) -> Bool {
        loggedSets(chosen(slot), split: split).count >= slot.plannedSets
    }

    func doneCount(_ split: GymSplit) -> Int {
        split.slots.filter { isDone($0, split: split.name) }.count
    }

    /// The first slot not done, in note order.
    func nextSlot(_ split: GymSplit) -> (group: GymGroup, slot: GymSlot)? {
        for group in split.groups {
            for slot in group.slots where !isDone(slot, split: split.name) { return (group, slot) }
        }
        return nil
    }

    /// The target for a set: the accepted or suggested weight and reps.
    func target(for slot: GymSlot, exercise name: String) -> GymSet {
        let ex = exercise(name)
        let reps = ex.suggestion?.reps ?? slot.repsHigh ?? 8
        return GymSet(reps: reps, weight: ex.weight)
    }

    // MARK: - Doing

    /// Starts a session on `split`, ending any other running one. Returns its id.
    @discardableResult
    func start(split: String) -> String {
        if let running = session, running.isRunning {
            if running.split == split { return running.id }
            end()
        }
        let id = newId()
        let moment = now()
        setLocal(LocalGymSession(id: id, split: split, day: DayKey.key(for: moment), startedAt: moment,
                                 endedAt: nil, sets: [], choices: [:]))
        perform?(.startGymSession(id: id, split: split))
        return id
    }

    /// Logs (or corrects) set `setNo` of an exercise. Starts a session on `split` if none runs.
    func log(exercise: String, setNo: Int, reps: Int, weight: Double?, split: String, target: GymSet? = nil) {
        var current = ensureSession(split: split)
        let moment = now()
        let row = LocalGymSet(id: newId(), exercise: exercise, setNo: setNo, reps: reps, weight: weight, at: moment)
        current.sets.removeAll { $0.exercise == exercise && $0.setNo == setNo }
        current.sets.append(row)
        setLocal(current)
        perform?(.logSet(id: row.id, sessionId: current.id, exercise: exercise, setNo: setNo, reps: reps,
                         weight: weight, targetReps: target?.reps, targetWeight: target?.weight))
    }

    /// Clears the tick on a set.
    func clear(exercise: String, setNo: Int, split: String) {
        guard var current = session, current.split == split else { return }
        current.sets.removeAll { $0.exercise == exercise && $0.setNo == setNo }
        setLocal(current)
        perform?(.logSet(id: newId(), sessionId: current.id, exercise: exercise, setNo: setNo, reps: nil,
                         weight: nil, targetReps: nil, targetWeight: nil))
    }

    /// Picks the exercise for a pick-one slot.
    func swap(slot: GymSlot, to exercise: String, split: String) {
        guard slot.options.contains(exercise) else { return }
        var current = ensureSession(split: split)
        current.choices[slot.key] = exercise
        setLocal(current)
        perform?(.swapExercise(sessionId: current.id, slot: slot.key, exercise: exercise))
    }

    /// Ends the running session.
    func end() {
        guard var current = session, current.isRunning else { return }
        current.endedAt = now()
        setLocal(current)
        perform?(.endGymSession(sessionId: current.id))
    }

    /// He accepts a new target: the server writes it into the exercise note (D67). The cached
    /// weight moves at once so the next set uses it, online or not.
    func acceptTarget(exercise name: String, weight: Double?, reps: Int?) {
        if var ex = payload.exercises[name] {
            ex.weight = weight
            ex.suggestion = GymSuggestion(weight: weight, reps: reps, change: "hold",
                                          reason: "Target set to \(GymFormat.weight(weight, unit: ex.unit) ?? "bodyweight").")
            payload.exercises[name] = ex
            saveCache()
        }
        perform?(.setNextTarget(exercise: name, weight: weight, reps: reps))
    }

    // MARK: - Storage

    private func ensureSession(split: String) -> LocalGymSession {
        if let current = session, current.isRunning, current.split == split {
            if local == nil { setLocal(current) }
            return current
        }
        start(split: split)
        return local!
    }

    private func setLocal(_ value: LocalGymSession?) {
        local = value
        guard let context, let state = try? SyncState.current(in: context) else { return }
        state.gymLocalJSON = value.flatMap { try? JSONEncoder().encode($0) }
        try? context.save()
    }

    private func saveCache() {
        guard let context, let state = try? SyncState.current(in: context) else { return }
        state.gymJSON = payload.cacheData()
        try? context.save()
    }
}

extension ActionDraft {
    static func startGymSession(id: String, split: String) -> ActionDraft {
        ActionDraft(type: "start_gym_session", data: ["id": id, "split": split])
    }

    /// `reps` nil clears the tick.
    static func logSet(id: String, sessionId: String, exercise: String, setNo: Int, reps: Int?, weight: Double?,
                       targetReps: Int?, targetWeight: Double?) -> ActionDraft {
        var data: [String: Any] = ["id": id, "session_id": sessionId, "exercise": exercise, "set_no": setNo]
        data["reps"] = reps.map { $0 as Any } ?? NSNull()
        if let weight { data["weight"] = weight }
        if let targetReps { data["target_reps"] = targetReps }
        if let targetWeight { data["target_weight"] = targetWeight }
        return ActionDraft(type: "log_set", data: data)
    }

    static func swapExercise(sessionId: String, slot: String, exercise: String) -> ActionDraft {
        ActionDraft(type: "swap_exercise", data: ["session_id": sessionId, "slot": slot, "exercise": exercise])
    }

    static func endGymSession(sessionId: String) -> ActionDraft {
        ActionDraft(type: "end_gym_session", data: ["session_id": sessionId])
    }

    static func setNextTarget(exercise: String, weight: Double?, reps: Int?) -> ActionDraft {
        var data: [String: Any] = ["exercise": exercise]
        data["weight"] = weight.map { $0 as Any } ?? NSNull()
        if let reps { data["reps"] = reps }
        return ActionDraft(type: "set_next_target", data: data)
    }
}
