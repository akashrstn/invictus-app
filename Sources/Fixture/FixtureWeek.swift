import Foundation

/// The fixture server's Sunday week (N9), invented data only: three boards, two carried small
/// tasks and next week's chunks, with the week actions (week_decide, week_pick_chunk, week_done)
/// applied as the real server does. Held by FixtureServer behind its lock.
struct FixtureWeek {
    /// Task id -> (decision, day).
    private(set) var decisions: [String: (decision: String, day: String?)] = [:]
    /// Chunk id -> day (nil: on the list, no day).
    private(set) var picked: [String: String?] = [:]
    /// done | skipped once week_done arrives.
    private(set) var state = "open"
    private(set) var dropped = Set<String>()

    private static let boards: [(code: String, name: String, kind: String, done: Int, open: Int)] = [
        ("cd1", "DEMO0101", "study", 4, 5),
        ("cd2", "DEMO0202", "study", 2, 4),
        ("crd", "Reading", "life", 2, 3),
    ]
    private static let tasks: [(id: String, title: String, area: String, created: Int)] = [
        ("wt-1", "Return the library book", "Free time", 6),
        ("wt-2", "Email the demo tutor", "Education", 2),
    ]
    private static let chunks: [(id: String, board: String, code: String, title: String, min: Int, kind: String)] = [
        ("cd1-06", "DEMO0101", "cd1", "Write the results section", 50, "study"),
        ("cd1-07", "DEMO0101", "cd1", "Draw the method diagram", 50, "study"),
        ("cd2-05", "DEMO0202", "cd2", "Past paper, first half", 50, "study"),
        ("crd-08", "Reading", "crd", "Next chapter", 50, "life"),
    ]

    /// The Monday of the week a day key falls in.
    static func monday(of day: String) -> String {
        guard let noon = DayKey.date(day: day, hour: 12, minute: 0) else { return day }
        let weekday = DayKey.calendar.component(.weekday, from: noon) // 1 = Sunday
        return DayKey.key(day, addingDays: -((weekday + 5) % 7))
    }

    func payload(today: String) -> [String: Any] {
        let monday = FixtureWeek.monday(of: today)
        let nextMonday = DayKey.key(monday, addingDays: 7)
        let boards: [[String: Any]] = FixtureWeek.boards.map {
            ["code": $0.code, "name": $0.name, "kind": $0.kind, "done": $0.done, "open": $0.open,
             "in_progress": 0, "stalled": 0, "finished": []]
        }
        let carried: [[String: Any]] = FixtureWeek.tasks.map { task in
            var row: [String: Any] = ["id": task.id, "title": task.title, "area": task.area, "days": task.created,
                                      "flagged": task.created >= 5]
            if let choice = decisions[task.id] {
                row["decision"] = choice.decision
                if let day = choice.day { row["day"] = day }
            }
            return row
        }
        let chunks: [[String: Any]] = FixtureWeek.chunks.map { chunk in
            var row: [String: Any] = ["id": chunk.id, "board": chunk.board, "code": chunk.code, "title": chunk.title,
                                      "min": chunk.min, "kind": chunk.kind, "picked": picked[chunk.id] != nil]
            if let day = picked[chunk.id] ?? nil { row["day"] = day }
            return row
        }
        return [
            "week": monday, "end": DayKey.key(monday, addingDays: 6),
            "next": ["start": nextMonday, "end": DayKey.key(nextMonday, addingDays: 6)],
            "state": state,
            "boards": boards,
            "nights": ["planned": 4, "skipped": 1, "of": 6],
            "blocks": ["done": 23, "not_needed": 3, "left": 4],
            "carried": carried,
            "undecided": carried.filter { $0["decision"] == nil }.count,
            "chunks": chunks,
        ]
    }

    /// Applies a week action; returns nil when applied, or the reason it was dropped.
    mutating func apply(type: String, data: [String: Any], today: String) -> String? {
        let monday = FixtureWeek.monday(of: today)
        guard (data["week"] as? String) == monday else { return "bad week" }
        let nextDays = (7...13).map { DayKey.key(monday, addingDays: $0) }
        switch type {
        case "week_decide":
            guard let id = data["task_id"] as? String, FixtureWeek.tasks.contains(where: { $0.id == id }) else { return "no such task" }
            guard let decision = data["decision"] as? String else { return "bad decision" }
            if dropped.contains(id) { return decision == "drop" ? nil : "task dropped" }
            switch decision {
            case "do": decisions[id] = ("do", nextDays[0])
            case "schedule":
                guard let day = data["day"] as? String, nextDays.contains(day) else { return "bad day" }
                decisions[id] = ("schedule", day)
            case "drop":
                decisions[id] = ("drop", nil)
                dropped.insert(id)
            default: return "bad decision"
            }
            return nil
        case "week_pick_chunk":
            guard let id = data["chunk_id"] as? String else { return "missing chunk_id" }
            if (data["remove"] as? Bool) == true {
                picked[id] = nil
                return nil
            }
            let day = data["day"] as? String
            if let day, !nextDays.contains(day) { return "bad day" }
            picked[id] = .some(day)
            return nil
        case "week_done":
            if state != "open" { return nil }
            if let reason = data["skip_reason"] as? String {
                guard reason.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else { return "reason too short" }
                state = "skipped"
                return nil
            }
            let undecided = FixtureWeek.tasks.filter { decisions[$0.id] == nil }.count
            if undecided > 0 { return "carried tasks need a decision" }
            state = "done"
            return nil
        default:
            return "unknown action type"
        }
    }
}
