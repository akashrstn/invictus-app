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

/// What the phone keeps about the gym between launches: the session showing, and today's other
/// sessions (a second split the same day must not make the first one's sets vanish).
struct LocalGymState: Codable, Equatable {
    var current: LocalGymSession?
    var earlier: [LocalGymSession]
    /// Optional for a state saved before choices could wait.
    var waiting: [WaitingGymChoice]? = nil
}

/// A name picked for a pick-one exercise on a split with no session yet. Looking at a day starts
/// nothing: the server hears of the choice once the first set is logged there.
struct WaitingGymChoice: Codable, Equatable {
    var split: String
    var slot: String
    var exercise: String
    var day: String
}

/// A set still to do: where it is logged, and what to load.
struct GymNextSet: Codable, Equatable {
    var split: String
    var slot: String
    var exercise: String
    var setNo: Int
    /// "50 kg × 10 Reps"
    var load: String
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
    /// Today's sessions that another one replaced (he logged a second split), oldest first. Their
    /// sets still show on their own split until the day ends.
    private(set) var earlier: [LocalGymSession] = []
    /// Choices made with no session on their split, at most one a slot.
    private var waiting: [WaitingGymChoice] = []
    private var openDaySetting: String?
    private var wakeTimes: [String: String] = [:]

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
        var current: LocalGymSession?
        var past: [LocalGymSession] = []
        var choices: [WaitingGymChoice] = []
        if let data = state?.gymLocalJSON {
            if let saved = try? JSONDecoder().decode(LocalGymState.self, from: data) {
                current = saved.current
                past = saved.earlier
                choices = saved.waiting ?? []
            } else {
                // Saved before earlier sessions were kept: the one session alone.
                current = try? JSONDecoder().decode(LocalGymSession.self, from: data)
            }
        }
        self.local = current
        self.earlier = past
        self.waiting = choices
        readOpenDay()
    }

    // MARK: - From the server

    /// A fresh payload from a sync. A local session the server has seen ended is cleared.
    func serverUpdate(_ fresh: GymPayload) {
        if payload != fresh { payload = fresh }
        readOpenDay()
        let today = self.today
        if earlier.contains(where: { $0.day != today }) || waiting.contains(where: { $0.day != today }) {
            earlier.removeAll { $0.day != today }
            waiting.removeAll { $0.day != today }
            save()
        }
        endLeftRunning()
        if let mine = local, mine.endedAt != nil {
            let serverEnded = fresh.session?.id == mine.id && fresh.session?.endedAt != nil
            if serverEnded && !hasQueuedChange(to: mine.id) { setLocal(nil) }
        }
    }

    // MARK: - Reading

    /// The session to show: this phone's, else the one the server knows about. One he finished on
    /// an earlier day, or walked away from, is over: its sets must not mix with today's.
    var session: LocalGymSession? {
        if let local, isCurrent(local) { return local }
        guard let server = payload.session else { return nil }
        let theirs = LocalGymSession(
            id: server.id, split: server.split, day: server.day,
            startedAt: ISOTime.parse(server.startedAt) ?? now(),
            endedAt: server.endedAt.flatMap { ISOTime.parse($0) },
            sets: server.sets.map {
                LocalGymSet(id: $0.id, exercise: $0.exercise, setNo: $0.setNo, reps: $0.reps, weight: $0.weight,
                            at: $0.at.flatMap { ISOTime.parse($0) } ?? now())
            },
            choices: server.choices)
        return isCurrent(theirs) ? theirs : nil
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

    /// The sessions whose sets show: today's earlier ones, then the one showing, oldest first.
    private var shownSessions: [LocalGymSession] {
        let current = session
        let today = self.today
        return earlier.filter { $0.day == today && $0.id != current?.id } + (current.map { [$0] } ?? [])
    }

    /// The exercise done in a slot: the newest choice made for it today, else the first option.
    func chosen(_ slot: GymSlot) -> String {
        chosen(slot, in: shownSessions)
    }

    /// Sets logged today for an exercise on `split`, in the session showing or an earlier one on
    /// that split (so logging Pull after Push leaves Push as it was). The newest session wins a set.
    func loggedSets(_ exercise: String, split: String) -> [LocalGymSet] {
        loggedSets(exercise, split: split, in: shownSessions)
    }

    func isDone(_ slot: GymSlot, split: String) -> Bool {
        isDone(slot, split: split, in: shownSessions)
    }

    func doneCount(_ split: GymSplit) -> Int {
        let sessions = shownSessions
        return split.slots.filter { isDone($0, split: split.name, in: sessions) }.count
    }

    /// The first slot not done, in note order.
    func nextSlot(_ split: GymSplit) -> (group: GymGroup, slot: GymSlot)? {
        let sessions = shownSessions
        for group in split.groups {
            for slot in group.slots where !isDone(slot, split: split.name, in: sessions) { return (group, slot) }
        }
        return nil
    }

    // The same answers from sessions already worked out. `shownSessions` builds the session
    // showing each time it is read, so a count over a split's slots reads it once, not twice a slot.

    private func chosen(_ slot: GymSlot, in sessions: [LocalGymSession]) -> String {
        // Newer than any session's: a choice sent to a session takes the waiting one away.
        if let pick = waiting.first(where: { $0.slot == slot.key }), pick.day == today, slot.options.contains(pick.exercise) {
            return pick.exercise
        }
        for past in sessions.reversed() {
            if let pick = past.choices[slot.key], slot.options.contains(pick) { return pick }
        }
        return slot.options.first ?? slot.key
    }

    private func loggedSets(_ exercise: String, split: String, in sessions: [LocalGymSession]) -> [LocalGymSet] {
        var bySetNo: [Int: LocalGymSet] = [:]
        for past in sessions where past.split == split {
            for set in past.sets(of: exercise) { bySetNo[set.setNo] = set }
        }
        return bySetNo.values.sorted { $0.setNo < $1.setNo }
    }

    private func isDone(_ slot: GymSlot, split: String, in sessions: [LocalGymSession]) -> Bool {
        loggedSets(chosen(slot, in: sessions), split: split, in: sessions).count >= slot.plannedSets
    }

    /// His sets the last time he did an exercise. The server's history holds the session being logged
    /// too, so today's are passed over.
    func lastTime(_ exercise: String) -> GymHistorySession? {
        let shown = Set(shownSessions.map(\.id))
        return self.exercise(exercise).history.first { !shown.contains($0.sessionId) && !$0.sets.isEmpty }
    }

    /// The sessions of the week he is in, Monday first, with a set logged. Two splits on one day count
    /// once, as in his gym log.
    var sessionsThisWeek: Int {
        let today = self.today
        let monday = GymFormat.monday(of: today)
        var days = Set(shownSessions.filter { !$0.sets.isEmpty }.map(\.day))
        for exercise in payload.exercises.values {
            for point in exercise.trend.reversed() {
                if point.day < monday { break }
                days.insert(point.day)
            }
        }
        return days.filter { $0 >= monday && $0 <= today }.count
    }

    /// What follows a saved set, in words: this exercise's first set not done, else the next
    /// exercise; nil when the split is done.
    func whatIsNext(after slot: GymSlot, in split: GymSplit) -> String? {
        guard let next = nextSet(after: slot, in: split) else { return nil }
        let name = next.exercise
        return name == chosen(slot) ? "Set \(next.setNo) of \(name)" : name
    }

    /// The set that follows a saved one, with what to load for it: this exercise's first not done,
    /// else the next exercise's.
    func nextSet(after slot: GymSlot, in split: GymSplit) -> GymNextSet? {
        func open(_ slot: GymSlot) -> GymNextSet? {
            let name = chosen(slot)
            let sets = loggedSets(name, split: split.name)
            guard let setNo = (1...slot.plannedSets).first(where: { n in !sets.contains { $0.setNo == n } }) else { return nil }
            let first = GymLogSetScreen.firstValues(logged: sets, setNo: setNo, target: target(for: slot, exercise: name))
            let load = [GymFormat.weight(first.weight, unit: exercise(name).unit), GymFormat.reps(first.reps)].compactMap { $0 }
            return GymNextSet(split: split.name, slot: slot.key, exercise: name, setNo: setNo, load: load.joined(separator: " × "))
        }
        return open(slot) ?? nextSlot(split).flatMap { open($0.slot) }
    }

    /// `split` is the one being trained: a set filled in after Finish, or on another split, has no rest.
    func isTraining(_ split: GymSplit) -> Bool {
        session.map { $0.isRunning && $0.split == split.name } ?? false
    }

    /// The target for a set: the accepted or suggested weight and reps.
    func target(for slot: GymSlot, exercise name: String) -> GymSet {
        let ex = exercise(name)
        return GymSet(reps: ex.workingReps(in: slot) ?? 8, weight: ex.weight)
    }

    // MARK: - Doing

    /// Starts a session on `split`, ending any other running one. Returns its id.
    @discardableResult
    func start(split: String) -> String {
        readOpenDay()
        endLeftRunning()
        if let running = session, running.isRunning {
            if running.split == split { return running.id }
            end()
        }
        // The session this one replaces keeps showing on its own split for the rest of the day.
        if let previous = session {
            earlier.removeAll { $0.id == previous.id }
            earlier.append(previous)
        }
        let id = newId()
        let moment = now()
        setLocal(LocalGymSession(id: id, split: split, day: today, startedAt: moment,
                                 endedAt: nil, sets: [], choices: [:]))
        perform?(.startGymSession(id: id, split: split))
        return id
    }

    /// Logs (or corrects) set `setNo` of an exercise: in today's session on `split`, also after
    /// Finish, else in a new one.
    func log(exercise: String, setNo: Int, reps: Int, weight: Double?, split: String, target: GymSet? = nil) {
        var current = sessionToWrite(split: split)
        let moment = now()
        let row = LocalGymSet(id: newId(), exercise: exercise, setNo: setNo, reps: reps, weight: weight, at: moment)
        current.sets.removeAll { $0.exercise == exercise && $0.setNo == setNo }
        current.sets.append(row)
        keep(current)
        perform?(.logSet(id: row.id, sessionId: current.id, exercise: exercise, setNo: setNo, reps: reps,
                         weight: weight, targetReps: target?.reps, targetWeight: target?.weight))
        // What he picked on this split before there was a session to tell.
        for pick in waiting where pick.split == split && pick.day == today {
            choose(pick.exercise, slot: pick.slot, in: current.id, split: split)
        }
    }

    /// Clears the tick on a set, in whichever of today's sessions on `split` holds it.
    func clear(exercise: String, setNo: Int, split: String) {
        for var owner in shownSessions where owner.split == split {
            guard owner.sets.contains(where: { $0.exercise == exercise && $0.setNo == setNo }) else { continue }
            owner.sets.removeAll { $0.exercise == exercise && $0.setNo == setNo }
            keep(owner)
            perform?(.logSet(id: newId(), sessionId: owner.id, exercise: exercise, setNo: setNo, reps: nil,
                             weight: nil, targetReps: nil, targetWeight: nil))
        }
    }

    /// Picks the exercise for a pick-one slot. Only a choice: it never starts a session, nor ends the
    /// one running on another split.
    func swap(slot: GymSlot, to exercise: String, split: String) {
        guard slot.options.contains(exercise), chosen(slot) != exercise else { return }
        if let current = sessionToday(on: split) {
            choose(exercise, slot: slot.key, in: current.id, split: split)
        } else {
            readOpenDay()
            waiting.removeAll { $0.slot == slot.key }
            waiting.append(WaitingGymChoice(split: split, slot: slot.key, exercise: exercise, day: today))
            save()
        }
    }

    private func choose(_ exercise: String, slot: String, in sessionId: String, split: String) {
        guard var current = shownSessions.first(where: { $0.id == sessionId }) else { return }
        waiting.removeAll { $0.slot == slot }
        current.choices[slot] = exercise
        keep(current)
        perform?(.swapExercise(sessionId: sessionId, slot: slot, exercise: exercise))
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
                                          reason: "Target set to \(GymFormat.weight(weight, unit: ex.unit) ?? "bodyweight").") // in a sentence
            payload.exercises[name] = ex
            saveCache()
        }
        perform?(.setNextTarget(exercise: name, weight: weight, reps: reps))
    }

    // MARK: - Storage

    /// Today's session on `split`: the one running, else the last one finished (a set corrected
    /// after Finish belongs to it, not to a second session), else a new one.
    private func sessionToWrite(split: String) -> LocalGymSession {
        if let found = sessionToday(on: split) { return found }
        start(split: split)
        return local!
    }

    private func sessionToday(on split: String) -> LocalGymSession? {
        let mine = shownSessions.filter { $0.split == split }
        return mine.last(where: { $0.isRunning }) ?? mine.last
    }

    /// Saves a changed session where it is held: the one showing, or one of today's earlier ones.
    private func keep(_ changed: LocalGymSession) {
        if let index = earlier.firstIndex(where: { $0.id == changed.id }), changed.id != session?.id {
            earlier[index] = changed
            save()
        } else {
            setLocal(changed)
        }
    }

    /// Lets go of a session from an earlier day, so today's sets start a new one. One he never
    /// finished is ended on the server too.
    private func endLeftRunning() {
        guard let left = local, !isCurrent(left) else { return }
        setLocal(nil)
        if left.isRunning { perform?(.endGymSession(sessionId: left.id)) }
    }

    // MARK: - Which day it is

    /// The day he has open, which the server files a session under: not the clock's day once he
    /// pressed Start new day, or while yesterday stays open until his wake time.
    var today: String {
        let moment = now()
        return OpenDay.shown(setting: openDaySetting, wake: wakeTimes[DayKey.key(for: moment)], now: moment)
    }

    /// The server's rule (src/gym/close.js). A finished session belongs to its day. A running one
    /// goes on past the day's end, until nothing was logged in it for 3 hours.
    private func isCurrent(_ one: LocalGymSession) -> Bool {
        let today = self.today
        if one.day == today { return true }
        guard one.isRunning else { return false }
        let moment = now()
        if one.day >= min(today, DayKey.key(for: moment)) { return true }
        let lastWork = one.sets.map(\.at).max() ?? one.startedAt
        return moment.timeIntervalSince(max(lastWork, one.startedAt)) <= 3 * 3600
    }

    /// Read when it can have changed (a sync, a new session), not on every look at a session.
    private func readOpenDay() {
        guard let context else { return }
        let setting = (try? context.fetch(FetchDescriptor<Setting>()))?.first { $0.key == OpenDay.settingKey }?.value
        if openDaySetting != setting { openDaySetting = setting }
        var wakes: [String: String] = [:]
        for row in (try? context.fetch(FetchDescriptor<DaySetting>())) ?? [] { wakes[row.day] = row.wakeTime }
        if wakeTimes != wakes { wakeTimes = wakes }
    }

    /// A set or swap of this session still waits to be sent, so the server's copy is behind.
    private func hasQueuedChange(to sessionId: String) -> Bool {
        guard let context, let queued = try? context.fetch(FetchDescriptor<QueuedAction>()) else { return false }
        return queued.contains {
            ["log_set", "swap_exercise"].contains($0.type) && $0.dataObject["session_id"] as? String == sessionId
        }
    }

    private func setLocal(_ value: LocalGymSession?) {
        local = value
        save()
    }

    private func save() {
        guard let context, let state = try? SyncState.current(in: context) else { return }
        if local == nil && earlier.isEmpty && waiting.isEmpty {
            state.gymLocalJSON = nil
        } else {
            state.gymLocalJSON = try? JSONEncoder().encode(LocalGymState(current: local, earlier: earlier, waiting: waiting))
        }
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

extension GymFormat {
    /// "1 rep", "8 reps"
    static func reps(_ count: Int) -> String { count == 1 ? "1 Rep" : "\(count) Reps" }

    /// The Monday of a day's week.
    static func monday(of day: String) -> String {
        guard let noon = DayKey.date(day: day, hour: 12, minute: 0) else { return day }
        return DayKey.key(day, addingDays: -((DayKey.calendar.component(.weekday, from: noon) + 5) % 7))
    }

    /// "Finish Push with 2 exercises still to do?"
    static func finishQuestion(_ split: String, left: Int) -> String {
        "Finish \(split) with \(left == 1 ? "1 Exercise" : "\(left) Exercises") Still to Do?"
    }

    /// "2 sessions this week"
    static func week(_ sessions: Int) -> String {
        switch sessions {
        case 0: return "No Sessions Yet This Week"
        case 1: return "1 Session This Week"
        default: return "\(sessions) Sessions This Week"
        }
    }

    /// "8, 8, 7 at 28 kg" or "8 at 30 kg, 6 at 27.5 kg" or "4, 3 reps".
    static func setsLine(_ sets: [GymHistorySet], unit: String) -> String {
        let weights = Set(sets.map { $0.weight })
        if weights.count == 1, let only = weights.first {
            let list = sets.map { String($0.reps) }.joined(separator: ", ")
            guard let w = only else { return sets.count == 1 ? reps(sets[0].reps) : "\(list) Reps" }
            return "\(list) at \(number(w)) \(unit)"
        }
        return sets.map { set in
            set.weight.map { "\(set.reps) at \(number($0)) \(unit)" } ?? "\(set.reps)"
        }.joined(separator: ", ")
    }

    /// "Last time 8, 8, 7 at 28 kg", or nil when he has not done it before.
    static func lastTime(_ past: GymHistorySession?, unit: String) -> String? {
        past.map { "Last Time " + setsLine($0.sets, unit: unit) }
    }

    /// The same set last time: "Last time 8 at 28 kg", or nil when there was no such set.
    static func lastTime(_ past: GymHistorySession?, setNo: Int, unit: String) -> String? {
        guard let set = past?.sets.first(where: { $0.setNo == setNo }) else { return nil }
        return "Last Time " + setsLine([set], unit: unit)
    }

    /// "Sat 19 Dec"
    static func day(_ key: String) -> String {
        DayKey.date(day: key, hour: 12, minute: 0).map { LondonFormat.weekdayAndDay.string(from: $0) } ?? key
    }

    /// A done exercise as it was lifted: "3 × 6" when every set had the same reps, else "3 sets",
    /// with the heaviest weight used (nil when none was given).
    static func lifted(_ sets: [LocalGymSet]) -> (setsReps: String, weight: Double?)? {
        guard let first = sets.first else { return nil }
        let same = sets.allSatisfy { $0.reps == first.reps }
        return (same ? "\(sets.count) × \(first.reps)" : "\(sets.count) Sets", sets.compactMap(\.weight).max())
    }
}
