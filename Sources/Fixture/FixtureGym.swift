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

    func payload(today: String) -> [String: Any] {
        let history = FixtureGym.history(today: today)
        var exercises: [String: Any] = [:]
        for ex in FixtureGym.exercises {
            let weight = targets[ex.name] ?? ex.weight
            let past = history[ex.name] ?? []
            var row: [String: Any] = [
                "name": ex.name, "equipment": ex.equipment, "muscle": ex.muscle, "unit": "kg", "settings": "",
                "how": "", "step": ex.step, "missing": ex.missing, "history": past,
            ]
            if let weight { row["weight"] = weight } else { row["weight"] = NSNull() }
            if !past.isEmpty {
                row["best"] = ["reps": 10, "weight": 50]
                row["trend"] = past.reversed().map { ["day": $0["day"] ?? "", "top": 50, "reps": 10, "e1rm": 66.5] }
            } else {
                row["trend"] = [[String: Any]]()
            }
            if ex.name == "Cable row" && targets[ex.name] == nil {
                row["suggestion"] = ["weight": 52.5, "reps": 8, "change": "up",
                                     "reason": "10 reps on every set at 50 kg, twice in a row."]
            } else if targets.keys.contains(ex.name) {
                var suggestion: [String: Any] = ["change": "hold", "reason": "The target you set after the last session."]
                if let weight { suggestion["weight"] = weight }
                if let reps = targetReps[ex.name] { suggestion["reps"] = reps }
                row["suggestion"] = suggestion
            } else {
                var suggestion: [String: Any] = ["change": "none", "reason": "No sessions yet, so start at the note's weight."]
                if let weight { suggestion["weight"] = weight }
                row["suggestion"] = suggestion
            }
            exercises[ex.name] = row
        }
        var body: [String: Any] = ["splits": FixtureGym.splits, "exercises": exercises,
                                   "today_split": "Push", "tomorrow_split": NSNull()]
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
