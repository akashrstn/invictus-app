import Foundation
import SwiftData

/// A line under "Due" on Today.
protocol DueRow {
    var key: String { get }
    var title: String { get }
    var due: String { get }
    var ticked: Bool { get }
}

extension Deadline: DueRow {}

/// The same from the planner's own deadlines, which he can also change and delete.
struct PlannerDue: DueRow {
    let deadline: PlannerRows.Deadline
    let due: String

    var key: String { deadline.id }
    var title: String { deadline.title }
    var ticked: Bool { deadline.doneAt != nil }

    /// Nil: it has no day yet.
    init?(_ deadline: PlannerRows.Deadline) {
        guard deadline.deletedAt == nil, let due = deadline.dueDay else { return nil }
        self.deadline = deadline
        self.due = due
    }
}

/// A deadline shown under "Due", from the planner's deadlines table (the sync's `due` list).
@Model
final class Deadline {
    @Attribute(.unique) var key: String
    var title: String
    /// Day key, "YYYY-MM-DD".
    var due: String
    var ticked: Bool

    init(key: String, title: String, due: String, ticked: Bool = false) {
        self.key = key
        self.title = title
        self.due = due
        self.ticked = ticked
    }
}
