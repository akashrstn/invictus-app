import XCTest
import SwiftData
@testable import Invictus

/// The pure rules of the Small tasks screen: the "5 days" flag, the order, and when Add is allowed.
/// The tasks live in an in-memory store, so SwiftData has a container for them.
@MainActor
final class SmallTaskRulesTests: XCTestCase {
    private let today = "2027-01-12"
    private var container: ModelContainer?

    private func task(_ id: String, created: String, carried: Int = 0, title: String? = nil) -> SmallTask {
        if container == nil { container = try? makeContainer(inMemory: true) }
        let made = SmallTask(id: id, title: title ?? id, area: "Education", createdDay: created, carriedDays: carried)
        container?.mainContext.insert(made)
        return made
    }

    // MARK: - Flag

    func testCarriedFiveDaysIsFlagged() {
        XCTAssertTrue(SmallTaskRules.isFlagged(task("a", created: today, carried: 5), today: today))
        XCTAssertTrue(SmallTaskRules.isFlagged(task("b", created: today, carried: 9), today: today))
    }

    func testCarriedFourDaysIsNotFlagged() {
        XCTAssertFalse(SmallTaskRules.isFlagged(task("a", created: "2027-01-01", carried: 4), today: today))
    }

    func testNoCarriedDaysFallsBackToTheCreatedDay() {
        XCTAssertTrue(SmallTaskRules.isFlagged(task("a", created: "2027-01-07"), today: today))
        XCTAssertTrue(SmallTaskRules.isFlagged(task("b", created: "2026-12-30"), today: today))
        XCTAssertFalse(SmallTaskRules.isFlagged(task("c", created: "2027-01-08"), today: today))
        XCTAssertFalse(SmallTaskRules.isFlagged(task("d", created: today), today: today))
    }

    func testAnUnknownCreatedDayIsNotFlagged() {
        XCTAssertFalse(SmallTaskRules.isFlagged(task("a", created: ""), today: today))
        XCTAssertEqual(SmallTaskRules.age(task("a", created: "not a day"), today: today), 0)
    }

    func testAgeAcrossAMonthAndAYear() {
        XCTAssertEqual(SmallTaskRules.age(task("a", created: "2026-12-28"), today: today), 15)
        XCTAssertEqual(SmallTaskRules.age(task("b", created: today, carried: 3), today: today), 3)
    }

    // MARK: - Order

    func testFlaggedFirstThenOldest() {
        let fresh = task("fresh", created: today)
        let older = task("older", created: "2027-01-10", carried: 2)
        let flaggedNewer = task("flagged-newer", created: "2027-01-07", carried: 5)
        let flaggedOlder = task("flagged-older", created: "2027-01-01")
        let sorted = SmallTaskRules.sorted([fresh, older, flaggedNewer, flaggedOlder], today: today)
        XCTAssertEqual(sorted.map(\.id), ["flagged-older", "flagged-newer", "older", "fresh"])
    }

    func testSameAgeFallsBackToTheTitle() {
        let b = task("1", created: today, title: "Buy stamps")
        let a = task("2", created: today, title: "Answer the letter")
        XCTAssertEqual(SmallTaskRules.sorted([b, a], today: today).map(\.title), ["Answer the letter", "Buy stamps"])
    }

    // MARK: - Add

    func testAddNeedsATitleAndAnArea() {
        XCTAssertFalse(SmallTaskRules.canAdd(title: "", area: nil))
        XCTAssertFalse(SmallTaskRules.canAdd(title: "Buy stamps", area: nil))
        XCTAssertFalse(SmallTaskRules.canAdd(title: "   ", area: "Education"))
        XCTAssertFalse(SmallTaskRules.canAdd(title: "Buy stamps", area: "Work"))
        XCTAssertTrue(SmallTaskRules.canAdd(title: "Buy stamps", area: "Education"))
        XCTAssertTrue(SmallTaskRules.canAdd(title: "Buy stamps", area: "Free time"))
    }

    func testTheFourAreas() {
        XCTAssertEqual(SmallTaskRules.areas, ["Faith", "Education", "Interests", "Free time"])
        XCTAssertEqual(SmallTaskRules.areas.map { SmallTaskRules.colour(of: $0) }, [.faith, .education, .interests, .free])
        XCTAssertEqual(SmallTaskRules.colour(of: "Work"), .neutral)
    }
}

/// Add, tick and drop each queue exactly one action of the right type and data, with the
/// optimistic change in the cache. Nothing is sent: the queue is never flushed.
@MainActor
final class SmallTaskActionsTests: XCTestCase {
    private let taskId = "5d1f7c3e-8a2b-4c6d-9e0f-000000000101"

    private struct Bench {
        let container: ModelContainer
        let queue: ActionQueue
        let actions: SmallTaskActions
        let counter: Counter

        @MainActor var context: ModelContext { container.mainContext }
    }

    private final class Counter {
        var value = 0
    }

    private func makeBench() throws -> Bench {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        container.mainContext.insert(SmallTask(id: taskId, title: "Return the library book", area: "Education",
                                               createdDay: "2027-01-10", carriedDays: 2))
        try container.mainContext.save()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let queue = ActionQueue(context: container.mainContext, api: api)
        let counter = Counter()
        let actions = SmallTaskActions(queue: queue, afterQueue: { counter.value += 1 })
        return Bench(container: container, queue: queue, actions: actions, counter: counter)
    }

    private func onlyQueued(_ bench: Bench, file: StaticString = #filePath, line: UInt = #line) throws -> (String, [String: Any]) {
        let pending = try bench.queue.pending()
        XCTAssertEqual(pending.count, 1, "exactly one action", file: file, line: line)
        let action = try XCTUnwrap(pending.first, file: file, line: line)
        return (action.type, action.dataObject)
    }

    private func task(_ bench: Bench, _ id: String) throws -> SmallTask? {
        try bench.context.fetch(FetchDescriptor<SmallTask>()).first { $0.id == id }
    }

    func testAddQueuesAddSmallTaskAndInsertsTheTask() throws {
        let bench = try makeBench()
        let id = try XCTUnwrap(bench.actions.add(title: "  Buy stamps ", area: "Education"))
        XCTAssertEqual(id, id.lowercased())
        XCTAssertNotNil(UUID(uuidString: id))
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "add_small_task")
        XCTAssertEqual(data as NSDictionary, ["id": id, "title": "Buy stamps", "area": "Education"] as NSDictionary)
        let added = try XCTUnwrap(try task(bench, id))
        XCTAssertEqual(added.title, "Buy stamps")
        XCTAssertEqual(added.area, "Education")
        XCTAssertEqual(added.state, "open")
        XCTAssertEqual(bench.counter.value, 1)
    }

    func testAddWithoutAnAreaOrTitleQueuesNothing() throws {
        let bench = try makeBench()
        XCTAssertNil(bench.actions.add(title: "Buy stamps", area: nil))
        XCTAssertNil(bench.actions.add(title: " ", area: "Faith"))
        XCTAssertEqual(try bench.queue.pending().count, 0)
        XCTAssertEqual(bench.counter.value, 0)
    }

    func testTickQueuesTickSmallTask() throws {
        let bench = try makeBench()
        bench.actions.tick(taskId)
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "tick_small_task")
        XCTAssertEqual(data as NSDictionary, ["task_id": taskId] as NSDictionary)
        XCTAssertEqual(try task(bench, taskId)?.state, "done")
        XCTAssertEqual(bench.counter.value, 1)
    }

    func testDropQueuesDropSmallTask() throws {
        let bench = try makeBench()
        bench.actions.drop(taskId)
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "drop_small_task")
        XCTAssertEqual(data as NSDictionary, ["task_id": taskId] as NSDictionary)
        XCTAssertEqual(try task(bench, taskId)?.state, "dropped")
    }

    func testIntentsMapToDrafts() {
        XCTAssertEqual(SmallTaskIntent.tick("t").draft.type, "tick_small_task")
        XCTAssertEqual(SmallTaskIntent.drop("t").draft.type, "drop_small_task")
        let add = SmallTaskIntent.add(id: "n", title: "Buy stamps", area: "Faith").draft
        XCTAssertEqual(add.type, "add_small_task")
        XCTAssertEqual(add.data["area"] as? String, "Faith")
    }

    /// R9: the server refuses a title over 200 characters, so the field stops there.
    func testATitleStopsAtWhatTheServerTakes() {
        XCTAssertEqual(SmallTaskRules.limited("Post a parcel"), "Post a parcel")
        XCTAssertEqual(SmallTaskRules.limited(String(repeating: "a", count: 240)).count, 200)
        let withEmoji = String(repeating: "a", count: 199) + "👍👍"
        XCTAssertEqual(SmallTaskRules.limited(withEmoji), String(repeating: "a", count: 199))
    }
}
