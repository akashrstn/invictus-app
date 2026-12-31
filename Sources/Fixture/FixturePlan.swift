import Foundation

/// The planner's boards, cards, steps, events and deadlines on the fixture server: invented rows, and
/// what the server does to them (cap `plan1`, `-fixturePlan`).
enum FixturePlan {
    static let tables = ["boards", "lanes", "chunks", "steps", "events", "deadlines"]

    enum Outcome {
        case applied([String: Any], new: [String: Any]?)
        case refused(String)
    }

    /// The table an action changes; nil for one that is not the planner's. To-dos: only what the older
    /// fixture does not know.
    static func table(of type: String) -> String? {
        switch type {
        case "edit_task", "restore_task": return "tasks"
        case "skip_event_day", "change_event_day", "wish_event": return "events"
        default: break
        }
        let verbs: Set<String> = ["add", "edit", "move", "finish", "reopen", "delete", "restore", "tick", "untick", "done"]
        let parts = type.split(separator: "_").map(String.init)
        guard parts.count == 2, verbs.contains(parts[0]) else { return nil }
        return ["chunk": "chunks", "step": "steps", "event": "events", "deadline": "deadlines"][parts[1]]
            .flatMap { type.hasPrefix("tick_deadline") || type.hasPrefix("untick_deadline") ? nil : $0 }
    }

    /// The names a few fields have in an action, and the columns they go to.
    private static let columns = ["board": "board_id", "lane": "lane_id", "rank": "sort_rank"]
    private static let checked: Set<String> = ["edit_chunk", "move_chunk", "edit_step", "edit_event", "edit_deadline", "edit_task",
                                               "skip_event_day", "change_event_day"]
    /// Said about the change, not part of the row.
    private static let about: Set<String> = ["base_version", "to_day", "new_id", "skip"]

    private static func fill(_ row: inout [String: Any], _ data: [String: Any]) {
        for (key, value) in data where !about.contains(key) {
            let column = columns[key] ?? key
            if value is NSNull {
                row[column] = nil
            } else if let list = value as? [String] {
                row[column] = list.isEmpty ? nil : list.joined(separator: " ")
            } else {
                row[column] = value
            }
        }
    }

    static func apply(_ type: String, _ data: [String: Any], to before: [String: Any]?, at: String) -> Outcome {
        if type.hasPrefix("add_") {
            guard let title = data["title"] as? String, !title.isEmpty else { return .refused("bad title") }
            if let before { return .applied(before, new: nil) }
            var row: [String: Any] = ["version": 1]
            if type == "add_event" { row["kind"] = "event" }
            if type == "add_chunk" { row["col"] = "todo" }
            if type == "add_chunk" || type == "add_step" { row["sort_rank"] = "z" + at.filter(\.isNumber) }
            fill(&row, data)
            return .applied(row, new: nil)
        }
        guard var row = before else { return .refused("no such row") }
        let version = row["version"] as? Int ?? 1
        if checked.contains(type) {
            guard let base = data["base_version"] as? Int else { return .refused("missing base_version") }
            if base != version { return .refused("stale") }
        }
        // As the server does: a later tick or untick elsewhere (`ticked_last`) stands.
        if ["tick_step", "untick_step"].contains(type), (row["done_at"] is String) != (type == "tick_step"),
           let last = row["ticked_last"] as? String, at < last { return .refused("older than current state") }
        var new: [String: Any]?
        switch type {
        case "wish_event":
            row["wished_day"] = data["done"] as? Bool ?? true ? data["day"] : nil
            return .applied(row, new: nil)
        case "skip_event_day", "change_event_day":
            guard let day = data["day"] as? String else { return .refused("bad day") }
            var days = (row["skip_days"] as? String ?? "").split(separator: " ").map(String.init).filter { $0 != day }
            if type == "change_event_day" {
                guard let newId = data["new_id"] as? String else { return .refused("missing new_id") }
                var once = row
                for key in ["recur", "until_day", "skip_days"] { once[key] = nil }
                fill(&once, data)
                once["id"] = newId
                once["day"] = data["to_day"] as? String ?? day
                once["version"] = 1
                new = once
            }
            if data["skip"] as? Bool ?? true { days.append(day) }
            row["skip_days"] = days.isEmpty ? nil : days.sorted().joined(separator: " ")
        case "edit_chunk", "move_chunk", "edit_step", "edit_event", "edit_deadline", "edit_task":
            fill(&row, data)
            if type == "move_chunk" { row["done_at"] = row["col"] as? String == "done" ? row["done_at"] ?? at : nil }
            if type == "edit_event", data["recur"] is NSNull {
                row["until_day"] = nil
                row["skip_days"] = nil
            }
        case "finish_chunk":
            row["col"] = "done"
            row["done_at"] = at
        case "reopen_chunk":
            row["col"] = "todo"
            row["done_at"] = nil
        case "tick_step", "done_deadline": row["done_at"] = at
        case "untick_step", "reopen_deadline": row["done_at"] = nil
        default: row["deleted_at"] = type.hasPrefix("delete_") ? at : nil
        }
        row["version"] = version + 1
        return .applied(row, new: new)
    }

    /// What he deleted, newest first, each with the action that brings it back.
    static func deleted(in rows: [String: [[String: Any]]]) -> [[String: Any]] {
        let kinds = ["tasks": "task", "chunks": "chunk", "steps": "step", "events": "event", "deadlines": "deadline"]
        return kinds.flatMap { table, kind in
            (rows[table] ?? []).compactMap { row -> [String: Any]? in
                guard let at = row["deleted_at"] as? String, let id = row["id"] as? String else { return nil }
                return ["table": table, "id": id, "title": row["title"] ?? "", "deleted_at": at,
                        "detail": row["day"] ?? row["due_day"] ?? "",
                        "restore": ["type": "restore_" + kind, "data": ["id": id]] as [String: Any]]
            }
        }.sorted { ($0["deleted_at"] as? String ?? "") > ($1["deleted_at"] as? String ?? "") }
    }

    // MARK: - Invented rows

    static func seed(today: String) -> [(table: String, fields: [String: Any])] {
        func day(_ days: Int) -> String { DayKey.key(today, addingDays: days) }
        /// A yearly day whose year is not known, a number of days from today.
        func yearly(_ days: Int) -> String { "2000" + day(days).dropFirst(4) }
        func event(_ id: String, _ title: String, _ day: String, _ more: [String: Any] = [:]) -> (table: String, fields: [String: Any]) {
            ("events", ["id": id, "kind": "event", "title": title, "day": day, "version": 1].merging(more) { _, new in new })
        }
        func birthday(_ id: String, _ name: String, _ days: Int) -> (table: String, fields: [String: Any]) {
            event(id, name + "'s Birthday", yearly(days), ["kind": "special", "recur": "yearly"])
        }
        func card(_ id: String, _ title: String, _ lane: String?, _ col: String, _ rank: String, _ minutes: Int?) -> (table: String, fields: [String: Any]) {
            var row: [String: Any] = ["id": id, "board_id": lane == nil ? "interests" : "education", "title": title, "col": col,
                                      "sort_rank": rank, "version": 1]
            row["lane_id"] = lane
            row["minutes"] = minutes
            if col == "done" { row["done_at"] = day(-1) + "T10:00:00Z" }
            return ("chunks", row)
        }
        return [
            ("boards", ["id": "education", "title": "Education", "sort_rank": "a", "version": 1]),
            ("boards", ["id": "interests", "title": "Interests", "sort_rank": "b", "version": 1]),
            ("lanes", ["id": "lane-a", "board_id": "education", "title": "Module A", "sort_rank": "a", "version": 1]),
            ("lanes", ["id": "lane-b", "board_id": "education", "title": "Module B", "sort_rank": "b", "version": 1]),
            card("card-read", "Read Chapter 3", "lane-a", "doing", "i", 60),
            card("card-notes", "Write Up the Lab Notes", "lane-a", "todo", "k", 90),
            card("card-quiz", "Try the Practice Quiz", "lane-a", "todo", "m", nil),
            card("card-plan", "Pick a Project Topic", "lane-a", "done", "c", 30),
            card("card-b", "Watch Lecture 5", "lane-b", "todo", "i", 45),
            card("card-guitar", "Learn a New Song", nil, "todo", "i", 30),
            ("steps", ["id": "step-1", "chunk_id": "card-read", "title": "Skim the headings", "sort_rank": "a", "version": 1,
                       "done_at": day(0) + "T08:00:00Z"]),
            ("steps", ["id": "step-2", "chunk_id": "card-read", "title": "Work through the examples", "sort_rank": "b", "version": 1]),
            event("event-dentist", "Dentist", day(0), ["start_time": "16:30", "end_time": "17:00", "place": "Example Street", "remind": "min:60"]),
            event("event-band", "Band Practice", day(-7), ["start_time": "19:00", "end_time": "21:00", "recur": "weekly"]),
            birthday("event-maya", "Maya Hill", 0),
            birthday("event-leo", "Leo Marsh", 8),
            birthday("event-priya", "Priya Nair", 11),
            birthday("event-sam", "Sam Okoro", 95),
            birthday("event-ada", "Ada Finch", 200),
            event("event-anniversary", "Moving In Day", yearly(290), ["kind": "special", "recur": "yearly"]),
            ("deadlines", ["id": "due-cw1", "title": "Coursework 1", "due_day": day(2), "due_time": "16:00", "lane_id": "lane-a", "version": 1]),
            ("deadlines", ["id": "due-quiz", "title": "Online Quiz", "due_day": day(9), "lane_id": "lane-b", "version": 1]),
            ("deadlines", ["id": "due-form", "title": "Return the Consent Form", "version": 1]),
        ]
    }
}
