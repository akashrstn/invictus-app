import Foundation

/// N16: the fixture server's search index and Stuck list. Invented data only. Kept apart from
/// FixtureServer.swift so the nights editing that file do not collide; FixtureServer calls in
/// here for GET /app/v1/search, GET /app/v1/stuck and the clear_stuck action. Each FixtureServer
/// owns one (it is only touched under that server's lock).
final class FixtureSearch {
    private var stuckRows: [[String: Any]] = FixtureSearch.seedStuck
    /// Task boxes ticked from the reader, by "path:line" (tick_note_task).
    private var noteTicks: [String: Bool] = [:]

    /// Invented captures and notes. A month-old capture is found by a word in its summary.
    static let captures: [[String: String]] = [
        ["id": "cap-fixture-old", "title": "An article on heat pumps", "day": "2026-11-06",
         "text": "The article explains the coefficient of performance of a heat pump in winter."],
        ["id": "cap-fixture-new", "title": "Mohr circles", "day": "2026-12-03",
         "text": "Ask the tutor about Mohr circles before the quiz."],
    ]

    static let notes: [[String: String]] = [
        ["path": "02 - Knowledge/Demo/Thermodynamics.md", "title": "Thermodynamics", "day": "2026-11-20",
         "text": "Entropy as surprisal; the heat pump cycle and its coefficient of performance."],
        ["path": "03 - Projects/Demo/Reading plan.md", "title": "Reading plan", "day": "2026-11-28",
         "text": "Read the first dialogue, then the second."],
    ]

    static let seedStuck: [[String: Any]] = [
        ["id": "stuck-fixture-1", "what": "Plan file would not parse",
         "where_path": "AI OS/6 Data/Plan/2026-12-05 plan.md", "since": "2026-12-04T22:41:00.000Z",
         "last_error": "line 3: a block needs an end time"],
        ["id": "stuck-fixture-2", "what": "Board would not parse",
         "where_path": "AI OS/6 Data/Boards/DEMO0001 board.md", "since": "2026-12-03T08:05:00.000Z",
         "last_error": "no To do heading"],
    ]

    /// Every word of q must start a word of the title or text (as the server's prefix match does).
    static func matches(_ q: String, _ row: [String: String]) -> Bool {
        let words = q.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard !words.isEmpty else { return false }
        let hay = ((row["title"] ?? "") + " " + (row["text"] ?? "")).lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return words.allSatisfy { word in hay.contains { $0.hasPrefix(word) } }
    }

    /// The text with the first matched word marked [like this].
    static func snippet(_ q: String, _ text: String) -> String {
        guard let first = q.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first else { return text }
        var out: [String] = []
        var marked = false
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            if !marked && word.lowercased().hasPrefix(first) {
                out.append("[\(word)]")
                marked = true
            } else {
                out.append(String(word))
            }
        }
        return out.joined(separator: " ")
    }

    /// GET /app/v1/search: (status, body without server_time).
    func search(_ q: String) -> (Int, [String: Any]) {
        let words = q.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard !words.isEmpty else { return (400, ["error": "q needs a word"]) }
        let captures = FixtureSearch.captures.filter { FixtureSearch.matches(q, $0) }.map { row -> [String: Any] in
            ["id": row["id"] ?? "", "title": row["title"] ?? "", "day": row["day"] ?? "",
             "snippet": FixtureSearch.snippet(q, row["text"] ?? "")]
        }
        let notes = FixtureSearch.notes.filter { FixtureSearch.matches(q, $0) }.map { row -> [String: Any] in
            let path = row["path"] ?? ""
            let file = path.replacingOccurrences(of: ".md", with: "")
                .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            return ["path": path, "title": row["title"] ?? "", "day": row["day"] ?? "",
                    "snippet": FixtureSearch.snippet(q, row["text"] ?? ""),
                    "link": "obsidian://open?vault=Demo&file=\(file)"]
        }
        return (200, ["q": q, "captures": captures, "notes": notes])
    }

    /// GET /app/v1/note (the reader): a fixture note as server-style blocks, by path or by link name.
    func note(path: String?, link: String?) -> (Int, [String: Any]) {
        let row = FixtureSearch.notes.first { row in
            if let path { return row["path"] == path }
            if let link { return (row["title"] ?? "").lowercased() == link.lowercased() }
            return false
        }
        guard let row, let notePath = row["path"] else { return (404, ["error": "no such note"]) }
        let file = notePath.replacingOccurrences(of: ".md", with: "")
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let other = row["title"] == "Thermodynamics" ? "Reading plan" : "Thermodynamics"
        let blocks: [[String: Any]] = [
            ["type": "heading", "level": 1, "text": row["title"] ?? ""],
            ["type": "paragraph", "text": (row["text"] ?? "") + " See [\(other)](invictus-note:\(other.replacingOccurrences(of: " ", with: "%20")))."],
            ["type": "list", "ordered": false, "items": [
                ["indent": 0, "text": "A first point", "checked": NSNull()],
                ["indent": 0, "text": "A task left", "checked": noteTicks["\(notePath):3"] ?? false, "line": 3],
                ["indent": 0, "text": "A task done", "checked": noteTicks["\(notePath):4"] ?? true, "line": 4],
            ]],
            ["type": "query", "lang": "dataview", "text": "TABLE file.name FROM \"Demo\""],
        ]
        let folder = notePath.contains("/") ? String(notePath[..<notePath.lastIndex(of: "/")!]) : ""
        return (200, ["path": notePath, "title": row["title"] ?? "", "folder": folder,
                      "modified": "2026-12-06T09:00:00.000Z", "link": "obsidian://open?vault=Demo&file=\(file)",
                      "properties": [["tags", "demo"]], "blocks": blocks])
    }

    /// GET /app/v1/shelves: a Reading now shelf and one library shelf over the fixture notes.
    func shelves() -> [String: Any] {
        let notes = FixtureSearch.notes
        let items = notes.compactMap { row -> [String: Any]? in
            guard let path = row["path"], let title = row["title"] else { return nil }
            return ["path": path, "title": title, "pct": NSNull(), "subtitle": NSNull()]
        }
        var reading = items.prefix(1).map { $0 }
        if !reading.isEmpty { reading[0]["pct"] = 40 }
        return ["shelves": [["title": "Reading now", "items": reading], ["title": "Library", "items": items]]]
    }

    /// tick_note_task on a fixture note: nil when applied, else the server's drop reason.
    func tickNoteTask(_ data: [String: Any]) -> String? {
        guard let path = data["path"] as? String, let line = data["line"] as? Int, let checked = data["checked"] as? Bool
        else { return "malformed action: needs path, line, text, checked" }
        guard FixtureSearch.notes.contains(where: { $0["path"] == path }) else { return "note not readable" }
        guard line == 3 || line == 4 else { return "note changed" }
        noteTicks["\(path):\(line)"] = checked
        return nil
    }

    /// GET /app/v1/stuck.
    /// Oldest first, then by id, as the server's `ORDER BY since, id`.
    func stuck() -> [String: Any] {
        let key = { (row: [String: Any]) in "\(row["since"] as? String ?? "")|\(row["id"] as? String ?? "")" }
        return ["stuck": stuckRows.sorted { key($0) < key($1) }]
    }

    /// The clear_stuck action: nil when applied, else the reason it was dropped.
    func clear(_ data: [String: Any]) -> String? {
        guard let id = data["stuck_id"] as? String, !id.isEmpty else { return "missing stuck_id" }
        guard stuckRows.contains(where: { ($0["id"] as? String) == id }) else { return "no such stuck item" }
        stuckRows.removeAll { ($0["id"] as? String) == id }
        return nil
    }

    var openCount: Int { stuckRows.count }
}
