import Foundation
import SwiftData

/// A deadline shown under "Due". The real server does not send these yet; the fixture server does.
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
