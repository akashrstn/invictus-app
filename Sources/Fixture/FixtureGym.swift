import Foundation

/// The fixture server's gym (N10): invented splits and exercises in the server's JSON shape, and
/// the five gym actions applied in memory. Not thread-safe on its own: FixtureServer calls it
/// under its lock. Nothing here is real.
final class FixtureGym {
    private(set) var sessions: [[String: Any]] = []
    /// One row per set number of an exercise in a session, like the server.
    private(set) var sets: [[String: Any]] = []
    private(set) var choices: [String: String] = [:]
    private(set) var targets: [String: Double] = [:]
    /// Target reps accepted with a target (the server holds the accepted target as the suggestion).
    private var targetReps: [String: Int] = [:]
    /// Gym actions applied (not counting duplicates, which the server answers before this).
    private(set) var appliedCount = 0

    private struct Ex {
        let name: String
        let equipment: String
        let muscle: String
        let weight: Double?
        let step: Double
        var missing = false
    }

    private static let exercises: [Ex] = [
        Ex(name: "Barbell floor press", equipment: "Barbell", muscle: "Chest", weight: 60, step: 2.5),
        Ex(name: "Machine incline press", equipment: "Machine", muscle: "Chest", weight: 45, step: 2.5),
        Ex(name: "Dumbbell incline press", equipment: "Dumbbell", muscle: "Chest", weight: 22.5, step: 2),
        Ex(name: "Cable pushdown", equipment: "Cable", muscle: "Triceps", weight: 25, step: 2.5),
        Ex(name: "Cable row", equipment: "Cable", muscle: "Back", weight: 50, step: 2.5),
        Ex(name: "Weighted chin-up", equipment: "Bodyweight", muscle: "Back", weight: nil, step: 2.5),
        Ex(name: "Trap bar deadlift", equipment: "Barbell", muscle: "Legs", weight: nil, step: 2.5),
        Ex(name: "Machine leg press", equipment: "Machine", muscle: "Legs", weight: 100, step: 5),
        Ex(name: "Cable curl", equipment: "Cable", muscle: "Biceps", weight: 15, step: 2.5),
        Ex(name: "Hanging knee raise", equipment: "Bodyweight", muscle: "Core", weight: nil, step: 2.5),
    ]

    private static func slot(_ options: [String], _ sets: Int?, _ reps: Int?) -> [String: Any] {
        var row: [String: Any] = ["key": options.joined(separator: " or "), "options": options, "given": sets != nil]
        if let sets { row["sets"] = sets }
        if let reps {
            row["reps_high"] = reps
            row["reps_low"] = max(1, reps - 2)
        }
        return row
    }

    static let splits: [[String: Any]] = [
        ["id": "push", "name": "Push", "groups": [
            ["name": "Chest", "slots": [
                slot(["Barbell floor press"], 3, 5),
                slot(["Machine incline press", "Dumbbell incline press"], 3, 10),
            ]],
            ["name": "Triceps", "slots": [slot(["Cable pushdown"], 3, 10)]],
        ]],
        ["id": "pull", "name": "Pull", "groups": [
            ["name": "Back", "slots": [slot(["Cable row"], 3, 10), slot(["Weighted chin-up"], 3, 4)]],
            ["name": "Biceps", "slots": [slot(["Cable curl"], 2, 8)]],
        ]],
        ["id": "legs", "name": "Legs", "groups": [
            ["name": "Legs", "slots": [slot(["Trap bar deadlift"], nil, nil), slot(["Machine leg press"], 3, 12)]],
        ]],
        ["id": "arms-and-core", "name": "Arms and core", "groups": [
            // Done in turns: no rest between the two, 90 seconds after both.
            ["name": "Pair at the cable", "block": ["title": "Pair at the cable", "kind": "pair", "can_pair": false, "rest": 90, "half": true],
             "slots": [
                slot(["Cable curl"], 2, 8).merging(["warmup": true, "cues": ["Pulley at 2"]]) { $1 },
                slot(["Cable pushdown"], 2, 10).merging(["warmup": false, "cues": ["Pulley at 9"]]) { $1 },
             ]],
            ["name": "Core", "slots": [slot(["Hanging knee raise"], 3, 10)]],
        ]],
    ]

    /// Cable row has two past sessions at the top of its range, so its next target goes up.
    private static func history(today: String) -> [String: [[String: Any]]] {
        let day1 = DayKey.key(today, addingDays: -5)
        let day2 = DayKey.key(today, addingDays: -2)
        let topSets: [[String: Any]] = (1...3).map { ["set_no": $0, "reps": 10, "weight": 50] }
        return ["Cable row": [
            ["session_id": "fixture-gym-2", "day": day2, "sets": topSets],
            ["session_id": "fixture-gym-1", "day": day1, "sets": topSets],
        ]]
    }

    /// The split's reps for an exercise (the first slot that offers it), like the server's rule.
    private static func planReps(_ name: String) -> Int? {
        for split in splits {
            for group in split["groups"] as? [[String: Any]] ?? [] {
                for slot in group["slots"] as? [[String: Any]] ?? [] where (slot["options"] as? [String] ?? []).contains(name) {
                    return slot["reps_high"] as? Int
                }
            }
        }
        return nil
    }

    /// Sessions logged here that hold done sets of an exercise, newest first, in the history shape
    /// (the real server lists the session being logged too).
    private func logged(_ exercise: String) -> [[String: Any]] {
        sessions.reversed().compactMap { session -> [String: Any]? in
            let id = session["id"] as? String ?? ""
            let done = sets.filter { ($0["session_id"] as? String) == id && ($0["exercise"] as? String) == exercise }
                .sorted { ($0["set_no"] as? Int ?? 0) < ($1["set_no"] as? Int ?? 0) }
            guard !done.isEmpty else { return nil }
            let rows: [[String: Any]] = done.map { row in
                var out: [String: Any] = ["set_no": row["set_no"] ?? 0, "reps": row["reps"] ?? 0]
                out["weight"] = row["weight"] ?? NSNull()
                return out
            }
            return ["session_id": id, "day": session["day"] ?? "", "sets": rows]
        }
    }

    /// A session's best set: heaviest, then most reps (the server's rule).
    private static func best(_ session: [String: Any]) -> [String: Any]? {
        var best: (reps: Int, weight: Double?)?
        for set in session["sets"] as? [[String: Any]] ?? [] {
            let reps = set["reps"] as? Int ?? 0
            let weight = (set["weight"] as? Double) ?? (set["weight"] as? Int).map { Double($0) }
            let w = weight ?? -1
            let bw = best.map { $0.weight ?? -1 } ?? -Double.infinity
            if best == nil || w > bw || (w == bw && reps > best!.reps) { best = (reps, weight) }
        }
        guard let best else { return nil }
        var out: [String: Any] = ["reps": best.reps]
        if let w = best.weight { out["weight"] = w }
        return out
    }

    func payload(today: String) -> [String: Any] {
        let history = FixtureGym.history(today: today)
        var exercises: [String: Any] = [:]
        for ex in FixtureGym.exercises {
            let weight = targets[ex.name] ?? ex.weight
            // The last three sessions, newest first: what was logged here, then the invented past.
            let past = Array((logged(ex.name) + (history[ex.name] ?? [])).prefix(3))
            var row: [String: Any] = [
                "name": ex.name, "equipment": ex.equipment, "muscle": ex.muscle, "unit": "kg", "settings": "",
                "how": ex.name == "Cable row" ? "Sit tall and pull to the lowest rib. Let the arms go long before each pull." : "", "step": ex.step, "missing": ex.missing, "history": past,
            ]
            if let weight { row["weight"] = weight } else { row["weight"] = NSNull() }
            if !past.isEmpty {
                if let top = FixtureGym.best(past[0]) { row["best"] = top } else { row["best"] = NSNull() }
                row["trend"] = past.reversed().map { session -> [String: Any] in
                    var point: [String: Any] = ["day": session["day"] ?? ""]
                    if let top = FixtureGym.best(session) {
                        point["reps"] = top["reps"] ?? 0
                        if let w = top["weight"] as? Double {
                            point["top"] = w
                            point["e1rm"] = ((w * (1 + Double(top["reps"] as? Int ?? 0) / 30)) * 10).rounded() / 10
                        }
                    }
                    return point
                }
            } else {
                row["trend"] = [[String: Any]]()
            }
            if ex.name == "Cable row" && targets[ex.name] == nil {
                row["suggestion"] = ["weight": 52.5, "reps": 8, "change": "up",
                                     "reason": "10 reps on every set at 50 kg last time."]
            } else if targets.keys.contains(ex.name) {
                var suggestion: [String: Any] = ["change": "hold", "reason": "The target you set after the last session."]
                if let weight { suggestion["weight"] = weight }
                if let reps = targetReps[ex.name] { suggestion["reps"] = reps }
                row["suggestion"] = suggestion
            } else {
                // As the server's rule answers with nothing to go on: the split's reps, and the
                // note's weight only when the note has one.
                var suggestion: [String: Any] = [
                    "change": "none",
                    "reason": weight == nil ? "No sessions yet." : "No sessions yet, so start at the note's weight.",
                ]
                if let weight { suggestion["weight"] = weight }
                if let reps = FixtureGym.planReps(ex.name) { suggestion["reps"] = reps }
                row["suggestion"] = suggestion
            }
            // As the server works it out: 6 reps at about 60% on a 2.5 kg step.
            if let weight { row["warmup"] = ["weight": max(2.5, (weight * 0.6 / 2.5).rounded() * 2.5), "reps": 6] }
            exercises[ex.name] = row
        }
        let rows = history["Cable row"] ?? []
        let past: [[String: Any]] = rows.map { row in
            ["id": row["session_id"] ?? "", "day": row["day"] ?? "", "split": "Pull", "minutes": 42,
             "exercises": [["name": "Cable row", "sets": row["sets"] ?? []] as [String: Any]]]
        }
        let splits = FixtureGym.splits.map { split -> [String: Any] in
            guard split["name"] as? String == "Pull", let day = rows.first?["day"] else { return split }
            return split.merging(["last_day": day]) { $1 }
        }
        var body: [String: Any] = ["splits": splits, "exercises": exercises, "past": past,
                                   "today_split": "Push", "tomorrow_split": NSNull(), "next_split": "Legs"]
        if let open = sessions.last(where: { $0["ended_at"] == nil }) ?? sessions.last {
            var session = open
            let id = open["id"] as? String ?? ""
            session["sets"] = sets.filter { ($0["session_id"] as? String) == id && $0["reps"] != nil }
            var mine: [String: String] = [:]
            for (key, value) in choices where key.hasPrefix(id + "|") { mine[String(key.dropFirst(id.count + 1))] = value }
            session["choices"] = mine
            body["session"] = session
        } else {
            body["session"] = NSNull()
        }
        return body
    }

    /// nil: not a gym action. Otherwise .some(nil) when applied, or .some(reason) when dropped.
    func act(type: String, data: [String: Any], at: String) -> String?? {
        switch type {
        case "start_gym_session":
            guard let id = data["id"] as? String, let split = data["split"] as? String else { return .some("missing id") }
            if !sessions.contains(where: { ($0["id"] as? String) == id }) {
                for index in sessions.indices where sessions[index]["ended_at"] == nil { sessions[index]["ended_at"] = at }
                let day = ISOTime.parse(at).map { DayKey.key(for: $0) } ?? ""
                sessions.append(["id": id, "split": split, "day": day, "started_at": at])
            }
        case "log_set":
            guard let sessionId = data["session_id"] as? String,
                  sessions.contains(where: { ($0["id"] as? String) == sessionId }) else { return .some("no such session") }
            guard let exercise = data["exercise"] as? String, let setNo = data["set_no"] as? Int else { return .some("bad set") }
            sets.removeAll { ($0["session_id"] as? String) == sessionId && ($0["exercise"] as? String) == exercise
                && ($0["set_no"] as? Int) == setNo }
            if let reps = data["reps"] as? Int {
                var row: [String: Any] = ["id": data["id"] as? String ?? UUID().uuidString, "session_id": sessionId,
                                          "exercise": exercise, "set_no": setNo, "reps": reps, "at": at]
                if let weight = data["weight"] as? Double { row["weight"] = weight }
                sets.append(row)
            }
        case "swap_exercise":
            guard let sessionId = data["session_id"] as? String, let slot = data["slot"] as? String,
                  let exercise = data["exercise"] as? String else { return .some("bad swap") }
            choices["\(sessionId)|\(slot)"] = exercise
        case "end_gym_session":
            guard let sessionId = data["session_id"] as? String,
                  let index = sessions.firstIndex(where: { ($0["id"] as? String) == sessionId }) else { return .some("no such session") }
            if sessions[index]["ended_at"] == nil { sessions[index]["ended_at"] = at }
        case "set_next_target":
            guard let exercise = data["exercise"] as? String else { return .some("missing exercise") }
            targets[exercise] = data["weight"] as? Double
            targetReps[exercise] = data["reps"] as? Int
        default:
            return nil
        }
        appliedCount += 1
        return .some(nil)
    }

    /// Sets stored for an exercise (tests).
    func storedSets(exercise: String) -> [[String: Any]] {
        sets.filter { ($0["exercise"] as? String) == exercise }
    }
}
