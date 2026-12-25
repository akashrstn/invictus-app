import Foundation

/// The pure rules of the Small tasks screen: how long a task has waited, the "5 days" flag,
/// the order of the list, and when Add is allowed.
enum SmallTaskRules {
    /// The four areas a small task can belong to, in the order the picker shows them.
    static let areas = ["Faith", "Education", "Interests", "Free time"] // not a label

    /// The colour family of an area name; anything unknown is neutral.
    static func colour(of area: String) -> BlockArea {
        switch area {
        case "Faith": return .faith
        case "Education": return .education
        case "Interests": return .interests
        case "Free time": return .free
        default: return .neutral
        }
    }

    /// A task waiting this many days or more shows the "5 days" chip.
    static let flagDays = 5

    /// Whole days from one day key to another; nil when either is not a day key.
    static func days(from start: String, to end: String) -> Int? {
        guard let first = DayKey.date(day: start, hour: 12, minute: 0),
              let last = DayKey.date(day: end, hour: 12, minute: 0) else { return nil }
        return DayKey.calendar.dateComponents([.day], from: first, to: last).day
    }

    /// How many days the task has waited: the server's carried days, or, while those are 0,
    /// the days since it was made. Never below 0.
    static func age(carriedDays: Int, createdDay: String, today: String) -> Int {
        if carriedDays > 0 { return carriedDays }
        return max(0, days(from: createdDay, to: today) ?? 0)
    }

    static func age(_ task: SmallTask, today: String) -> Int {
        age(carriedDays: task.carriedDays, createdDay: task.createdDay, today: today)
    }

    /// Carried 5 days or more (or made 5 or more days ago when nothing is carried yet).
    static func isFlagged(_ task: SmallTask, today: String) -> Bool {
        age(task, today: today) >= flagDays
    }

    /// Flagged tasks first, then the oldest; the same age falls back to the title, then the id.
    static func sorted(_ tasks: [SmallTask], today: String) -> [SmallTask] {
        tasks.sorted { lhs, rhs in
            let leftFlag = isFlagged(lhs, today: today)
            let rightFlag = isFlagged(rhs, today: today)
            if leftFlag != rightFlag { return leftFlag }
            let leftAge = age(lhs, today: today)
            let rightAge = age(rhs, today: today)
            if leftAge != rightAge { return leftAge > rightAge }
            if lhs.title != rhs.title { return lhs.title < rhs.title }
            return lhs.id < rhs.id
        }
    }

    /// The title as it is sent: no space at either end.
    static func cleanTitle(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The longest title the server takes, in the units it counts (UTF-16).
    static let titleLimit = 200

    /// The title cut to what the server takes, never through the middle of a character.
    static func limited(_ title: String) -> String {
        if title.utf16.count <= titleLimit { return title }
        var kept = String(title.prefix(titleLimit))
        while kept.utf16.count > titleLimit { kept.removeLast() }
        return kept
    }

    /// Add needs a title and one of the four areas.
    static func canAdd(title: String, area: String?) -> Bool {
        guard let area, areas.contains(area) else { return false }
        return !cleanTitle(title).isEmpty
    }
}
