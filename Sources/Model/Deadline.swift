import Foundation
import SwiftData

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
