import XCTest
@testable import Invictus

final class PlannerTaskRulesTests: XCTestCase {
    func testGroupsListsByRankAndFiltersAnchoredAndDeletedTasks() {
        let tasks = [
            PlannerTask(id: "later", list: "todo", title: "Read", sortRank: "j"),
            PlannerTask(id: "earlier", list: "todo", title: "Write", sortRank: "i"),
            PlannerTask(id: "job", list: "todo", title: "Laundry", dueDay: "2026-12-14", anchor: "18:30"),
            PlannerTask(id: "done", list: "todo", title: "Print", doneAt: "2026-12-14T10:00:00Z", sortRank: "a"),
            PlannerTask(id: "gone", list: "todo", title: "Old", deletedAt: "2026-12-14T10:00:00Z"),
            PlannerTask(id: "milk", list: "shopping", title: "Oat milk"),
            PlannerTask(id: "email", list: "contact", title: "Email the module lead"),
        ]

        let held = PlannerTaskRules.Held([block("b", "Laundry", day: "2026-12-14")], today: "2026-12-14")
        let lists = PlannerTaskRules.grouped(tasks, held: held)
        XCTAssertEqual(lists[.todo]?.map(\.id), ["earlier", "later", "done"])
        XCTAssertEqual(lists[.shopping]?.map(\.id), ["milk"])
        XCTAssertEqual(lists[.contact]?.map(\.id), ["email"])
        XCTAssertEqual(PlannerTaskRules.openTodoCount(tasks, held: held), 2)
    }

    /// The sheet for a free slot stopped at 12 to-dos, with no word that there were more.
    @MainActor
    func testAFreeSlotCanShowEveryToDo() {
        let tasks = (1...15).map { PlannerTask(id: "t\($0)", list: "todo", title: "To-do \($0)") }
        XCTAssertEqual(FillSlotSheet.listed(tasks, all: false).map(\.id), tasks.prefix(12).map(\.id))
        XCTAssertEqual(FillSlotSheet.listed(tasks, all: true).count, 15)
    }

    /// The server leaves the time on a to-do that was missed or taken off, so it was on no list at all.
    func testAToDoThatWasMissedOrTakenOffIsListedAgain() {
        let parcel = PlannerTask(id: "parcel", list: "todo", title: "Post the parcel", dueDay: "2026-12-23", anchor: "13:00", sortRank: "z")
        let railcard = PlannerTask(id: "railcard", list: "todo", title: "Renew the railcard", dueDay: "2026-12-24", anchor: "15:00", sortRank: "y")
        let plain = PlannerTask(id: "plain", list: "todo", title: "Read", sortRank: "a")
        let tasks = [parcel, railcard, plain]
        let blocks = [block("b1", "Post the parcel", day: "2026-12-23"), block("b2", "Renew the railcard", day: "2026-12-24")]
        func listed(_ today: String) -> [String] {
            let held = PlannerTaskRules.Held(blocks, today: today)
            return PlannerTaskRules.grouped(tasks, held: held)[.todo]?.map(\.id) ?? []
        }
        XCTAssertEqual(listed("2026-12-23"), ["plain"], "both have their time")
        XCTAssertEqual(listed("2026-12-24"), ["parcel", "plain"], "missed: overdue, so first")
        blocks[1].state = Block.stateNotNeeded
        XCTAssertEqual(listed("2026-12-23"), ["plain", "railcard"], "taken off")
        XCTAssertEqual(PlannerTaskRules.openTodoCount(tasks, held: PlannerTaskRules.Held(blocks, today: "2026-12-24")), 3)
    }

    /// Another block of the same name on a later day (a routine, say) kept a missed to-do off every list.
    func testAnotherBlockOfTheSameNameDoesNotHoldAMissedToDo() {
        let water = PlannerTask(id: "w", list: "todo", title: "Water", dueDay: "2026-12-23", anchor: "13:00")
        let fromServer = Block(id: "r", day: "2026-12-25", startAt: "2026-12-25T08:00:00Z", endAt: "2026-12-25T08:10:00Z",
                               title: "Water", kind: "health", linkType: "routine", link: "Water", changedAt: "2026-12-24T00:00:00Z")
        XCTAssertTrue(PlannerTaskRules.isListed(water, held: PlannerTaskRules.Held([fromServer], today: "2026-12-24")))
        fromServer.changedAt = nil
        XCTAssertFalse(PlannerTaskRules.isListed(water, held: PlannerTaskRules.Held([fromServer], today: "2026-12-24")),
                       "carried over on this phone, not yet sent")
    }

    func testADoneToDoWithATimeShowsOnItsBlockOnly() {
        let held = PlannerTaskRules.Held([], today: "2026-12-24")
        func done(at time: String) -> PlannerTask {
            PlannerTask(id: "a", list: "todo", title: "Post the parcel", dueDay: "2026-12-23", doneAt: time, anchor: "13:00")
        }
        XCTAssertFalse(PlannerTaskRules.isListed(done(at: "2026-12-23T13:10:00Z"), held: held))
        XCTAssertFalse(PlannerTaskRules.isListed(done(at: "2026-12-24T01:00:00Z"), held: held), "still that day")
        XCTAssertTrue(PlannerTaskRules.isListed(done(at: "2026-12-24T10:00:00Z"), held: held), "ticked on the list the day after")
    }

    /// Today's line has only the to-dos: the count finds their blocks by itself.
    @MainActor
    func testTheCountReadsTheBlocksFromTheStore() throws {
        let container = try makeContainer(inMemory: true)
        let now = try XCTUnwrap(ISOTime.parse("2026-12-24T12:00:00Z"))
        let task = PlannerTask(id: "railcard", list: "todo", title: "Renew the railcard", dueDay: "2026-12-24", anchor: "15:00")
        let placed = block("b2", "Renew the railcard", day: "2026-12-24")
        container.mainContext.insert(task)
        container.mainContext.insert(placed)
        try container.mainContext.save()
        XCTAssertEqual(PlannerTaskRules.openTodoCount([task], now: now), 0)
        placed.state = Block.stateNotNeeded
        XCTAssertEqual(PlannerTaskRules.openTodoCount([task], now: now), 1)
    }

    private func block(_ id: String, _ title: String, day: String) -> Block {
        Block(id: id, day: day, startAt: day + "T13:00:00Z", endAt: day + "T13:30:00Z", title: title, kind: "health",
              linkType: "routine", link: title)
    }
}
