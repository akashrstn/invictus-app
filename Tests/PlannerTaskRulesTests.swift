import XCTest
@testable import Invictus

final class PlannerTaskRulesTests: XCTestCase {
    func testGroupsListsByRankAndFiltersAnchoredAndDeletedTasks() {
        let tasks = [
            PlannerTask(id: "later", list: "todo", title: "Read", sortRank: "j"),
            PlannerTask(id: "earlier", list: "todo", title: "Write", sortRank: "i"),
            PlannerTask(id: "job", list: "todo", title: "Laundry", anchor: "18:30"),
            PlannerTask(id: "done", list: "todo", title: "Print", doneAt: "2026-12-14T10:00:00Z", sortRank: "a"),
            PlannerTask(id: "gone", list: "todo", title: "Old", deletedAt: "2026-12-14T10:00:00Z"),
            PlannerTask(id: "milk", list: "shopping", title: "Oat milk"),
            PlannerTask(id: "email", list: "contact", title: "Email the module lead"),
        ]

        let lists = PlannerTaskRules.grouped(tasks)
        XCTAssertEqual(lists[.todo]?.map(\.id), ["earlier", "later", "done"])
        XCTAssertEqual(lists[.shopping]?.map(\.id), ["milk"])
        XCTAssertEqual(lists[.contact]?.map(\.id), ["email"])
        XCTAssertEqual(PlannerTaskRules.openTodoCount(tasks), 2)
    }
}
