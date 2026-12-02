import Foundation
import SwiftData

/// A row of the server's `small_tasks` table.
@Model
final class SmallTask {
    @Attribute(.unique) var id: String
    var title: String
    /// Faith | Education | Interests | Free time
    var area: String
    var module: String?
    var createdDay: String
    /// open | done | dropped
    var state: String
    var carriedDays: Int
    var source: String?
    var changedAt: String?

    init(id: String, title: String, area: String, module: String? = nil, createdDay: String = "",
         state: String = "open", carriedDays: Int = 0, source: String? = nil, changedAt: String? = nil) {
        self.id = id
        self.title = title
        self.area = area
        self.module = module
        self.createdDay = createdDay
        self.state = state
        self.carriedDays = carriedDays
        self.source = source
        self.changedAt = changedAt
    }
}

extension SmallTask {
    static let stateOpen = "open"
    static let stateDone = "done"
    static let stateDropped = "dropped"
}
