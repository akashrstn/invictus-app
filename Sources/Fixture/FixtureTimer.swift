import Foundation

/// The running or paused timer as the real server names it (its src/planner/phone-timer.js), from the
/// fixture server's own rows: a late start keeps the block's whole length, and pauses are given back.
enum FixtureTimer {
    /// The laptop's own timer in `-fixtureLaptopTimer`.
    static let laptopId = "fixture-laptop-timer"
    static let laptopBlock = "Module A: read chapter 2"
    /// What the laptop does there, in seconds after the first sync.
    static let laptopPlay: [(at: TimeInterval, type: String)] = [(6, "start_timer"), (25, "stop_timer"), (45, "tick_block")]

    static func shown(sessions: [[String: Any]], blocks: [[String: Any]]) -> [String: Any]? {
        if let open = sessions.last(where: { $0["ended_at"] == nil }) { return answer(open, sessions, blocks) }
        // Paused: the newest to end, on a block still under way.
        let paused = sessions.filter { session in
            blocks.contains { $0["id"] as? String == session["block_id"] as? String && $0["state"] as? String == "started" }
        }
        let newest = paused.max { (moment($0, "ended_at") ?? .distantPast) < (moment($1, "ended_at") ?? .distantPast) }
        return newest.flatMap { answer($0, sessions, blocks) }
    }

    private static func moment(_ row: [String: Any], _ key: String) -> Date? {
        (row[key] as? String).flatMap { ISOTime.parse($0) }
    }

    private static func answer(_ session: [String: Any], _ sessions: [[String: Any]], _ blocks: [[String: Any]]) -> [String: Any]? {
        guard let id = session["id"] as? String, let blockId = session["block_id"] as? String,
              let block = blocks.first(where: { $0["id"] as? String == blockId }),
              ["planned", "started"].contains(block["state"] as? String ?? ""),
              let from = moment(block, "start_at"), let to = moment(block, "end_at"),
              let last = moment(session, "started_at") else { return nil }
        let own = sessions.filter { $0["block_id"] as? String == blockId }
        let began = own.compactMap { moment($0, "started_at") }.min() ?? last
        var worked: TimeInterval = 0
        var added = 0
        for row in own {
            if let start = moment(row, "started_at"), let end = moment(row, "ended_at") { worked += end.timeIntervalSince(start) }
            added += row["extended_minutes"] as? Int ?? 0
        }
        let pausedAt = moment(session, "ended_at")
        let stood = max(0, (pausedAt ?? last).timeIntervalSince(began) - worked)
        let start = Date(timeIntervalSince1970: (began.timeIntervalSince1970 / 60).rounded(.down) * 60 + stood.rounded(.down))
        let end = start.addingTimeInterval(to.timeIntervalSince(from) + TimeInterval(added * 60))
        var out: [String: Any] = ["id": id, "block_id": blockId, "state": pausedAt == nil ? "running" : "paused",
                                  "counts_from": ISOTime.string(from: start), "ends_at": ISOTime.string(from: end)]
        if let pausedAt { out["paused_at"] = ISOTime.string(from: pausedAt) } else { out["paused_at"] = NSNull() }
        return out
    }
}
