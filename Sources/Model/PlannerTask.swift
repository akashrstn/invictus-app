import Foundation
import SwiftData

enum PlannerTaskList: String, CaseIterable {
    case todo, shopping, contact

    var title: String {
        switch self {
        case .todo: return "To-do"
        case .shopping: return "Shopping"
        case .contact: return "Calls & emails"
        }
    }
}

/// A row from the planner's tasks feed. The list's wire value is stored as text.
@Model
final class PlannerTask {
    @Attribute(.unique) var id: String
    var list: String
    var title: String
    var area: String?
    var module: String?
    var dueDay: String?
    var doneAt: String?
    var anchor: String?
    var sortRank: String?
    var version: Int?
    var changedAt: String?
    var deletedAt: String?

    init(id: String, list: String, title: String, area: String? = nil, module: String? = nil,
         dueDay: String? = nil, doneAt: String? = nil, anchor: String? = nil, sortRank: String? = nil,
         version: Int? = nil, changedAt: String? = nil, deletedAt: String? = nil) {
        self.id = id
        self.list = list
        self.title = title
        self.area = area
        self.module = module
        self.dueDay = dueDay
        self.doneAt = doneAt
        self.anchor = anchor
        self.sortRank = sortRank
        self.version = version
        self.changedAt = changedAt
        self.deletedAt = deletedAt
    }
}
