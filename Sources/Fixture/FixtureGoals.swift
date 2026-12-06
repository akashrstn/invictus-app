import Foundation

/// The fixture server's GET /app/v1/goals answer: invented minutes on the week of `today`, with a
/// hit target, a running timer, a goal fed by a block marked done without a timer, and one that has
/// not started.
enum FixtureGoals {
    static func payload(today: String) -> [String: Any] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        let base = f.date(from: today) ?? Date()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        // Monday of this week (Sunday belongs to the week before it).
        let weekday = cal.component(.weekday, from: base) // 1 = Sunday
        let back = (weekday + 5) % 7
        let monday = base.addingTimeInterval(-Double(back) * 86_400)
        let sunday = monday.addingTimeInterval(6 * 86_400)

        func goal(_ name: String, _ target: Int, _ done: Int, planned: Int = 0, running: Bool = false) -> [String: Any] {
            ["name": name, "target_minutes": target, "done_minutes": done,
             "timed_minutes": done - planned, "planned_minutes": planned, "running": running]
        }
        return [
            "note": "AI OS/6 Data/Goals.md",
            "note_found": true,
            "unread": [String](),
            "today": ["day": today, "goals": [
                goal("Study", 240, 157, running: true),
                goal("Routines", 15, 11),
                goal("Reading", 30, 0),
            ]],
            "week": ["start": f.string(from: monday), "end": f.string(from: sunday), "goals": [
                goal("Study", 1500, 1002, planned: 90),
                goal("MECH0026", 360, 375),
                goal("MECH0020", 360, 140),
                goal("Gym", 225, 70),
            ]],
            "updated_at": "2026-12-06T10:00:00.000Z",
        ]
    }
}
