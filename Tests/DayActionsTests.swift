import SwiftData
import XCTest
@testable import Invictus

/// The open day's to-dos with no time on Today: which show, in what order, the field's words, and what
/// reaches the server.
@MainActor
final class DayActionsTests: XCTestCase {
    private func task(_ id: String, _ title: String? = nil, due: String?, rank: String? = "i", list: String = "todo",
                      done: String? = nil, anchor: String? = nil, deleted: String? = nil, changed: String? = nil) -> PlannerTask {
        PlannerTask(id: id, list: list, title: title ?? id, dueDay: due, doneAt: done, anchor: anchor, sortRank: rank,
                    changedAt: changed, deletedAt: deleted)
    }

    private func ids(_ tasks: [PlannerTask], day: String, held: Set<String> = []) -> [String] {
        DayActions.rows(tasks, day: day, held: held).map(\.id)
    }

    // MARK: - Which rows

    func testOnlyOpenToDosOfTheDayWithNoTime() {
        let day = "2026-12-30"
        let tasks = [
            task("mine", due: day), task("later", due: "2026-12-31"), task("someday", due: nil),
            task("shop", due: day, list: "shopping"), task("block", due: day, anchor: "18:30"),
            task("done", due: day, done: "2026-12-30T10:00:00Z"), task("gone", due: day, deleted: "2026-12-30T10:00:00Z"),
        ]
        XCTAssertEqual(ids(tasks, day: day), ["mine"])
        XCTAssertEqual(ids([], day: day), [])
    }

    func testOwnFirstThenTheLatestDayBefore() {
        let tasks = [
            task("old", due: "2026-12-28", rank: "a"), task("yesterday-b", due: "2026-12-29", rank: "c"),
            task("yesterday-a", due: "2026-12-29", rank: "b"), task("own-b", due: "2026-12-30", rank: "z"),
            task("own-a", due: "2026-12-30", rank: "y"),
        ]
        XCTAssertEqual(ids(tasks, day: "2026-12-30"), ["own-a", "own-b", "yesterday-a", "yesterday-b", "old"])
    }

    func testRowsWaitingToSyncComeLastAsHeMadeThem() {
        let day = "2026-12-30"
        let tasks = [
            task("a", due: day, rank: nil, changed: "2026-12-30T10:00:02.000Z"),
            task("b", due: day, rank: nil, changed: "2026-12-30T10:00:01.000Z"),
            task("c", due: day, rank: "zz"),
        ]
        XCTAssertEqual(ids(tasks, day: day), ["c", "b", "a"])
    }

    func testLeftoversSayTheirDayAlsoOverTheYear() {
        let tasks = [task("own", due: "2027-01-01"), task("left", due: "2026-12-31")]
        let rows = DayActions.rows(tasks, day: "2027-01-01")
        XCTAssertEqual(rows.map(\.id), ["own", "left"])
        XCTAssertEqual(rows.map(\.from), [nil, "From 31 Dec"])
    }

    /// Past midnight and before he wakes, the old day is still open: its rows are its own, not left over.
    func testAfterMidnightBeforeWakingTheOldDayIsOpen() throws {
        let now = try XCTUnwrap(DayKey.date(day: "2027-01-01", hour: 6, minute: 0))
        let open = OpenDay.shown(setting: nil, wake: "08:00", now: now)
        XCTAssertEqual(open, "2026-12-31")
        let tasks = [task("tonight", due: "2026-12-31"), task("new", due: "2027-01-01")]
        XCTAssertEqual(DayActions.rows(tasks, day: open),
                       [DayActionRow(id: "tonight", title: "tonight", isDone: false, from: nil)])
        let awake = OpenDay.shown(setting: nil, wake: "08:00", now: now.addingTimeInterval(3 * 3600))
        XCTAssertEqual(DayActions.rows(tasks, day: awake).map(\.from), [nil, "From 31 Dec"])
    }

    func testATickedRowKeepsItsPlaceWhileHeld() {
        let day = "2026-12-30"
        let tasks = [task("a", due: day, rank: "a", done: "2026-12-30T10:00:00Z"), task("b", due: day, rank: "b")]
        XCTAssertEqual(ids(tasks, day: day, held: ["a"]), ["a", "b"])
        XCTAssertEqual(DayActions.rows(tasks, day: day, held: ["a"]).map(\.isDone), [true, false])
        XCTAssertEqual(ids(tasks, day: day), ["b"])
    }

    /// A sheet makes the messages wait: the ticked rows wait with their Undo, and then go together.
    func testTickedRowsStayAsLongAsTheirUndo() {
        let center = UndoCenter(lasts: .seconds(60))
        func still(isBusy: Bool = false) -> Set<String> {
            DayActions.stillHeld(["a", "b"], isBusy: isBusy) { center.toast(about: $0) != nil }
        }
        center.show("'a' is done.", about: "a") {}
        center.cover("today", true)
        XCTAssertEqual(still(), ["a", "b"])
        center.clear()
        XCTAssertEqual(still(isBusy: true), ["a", "b"], "he may be ticking the next")
        center.show("Gym moved", about: "gym") {}
        XCTAssertEqual(still(), [], "another thing's Undo holds nothing")
    }

    func testTwoOfTheSameNameAreTwoRows() {
        let day = "2026-12-30"
        let rows = DayActions.rows([task("a", "Call Sam", due: day), task("b", "Call Sam", due: day)], day: day)
        XCTAssertEqual(rows.map(\.id), ["a", "b"])
        XCTAssertEqual(rows.map(\.title), ["Call Sam", "Call Sam"])
    }

    func testTwoShowThenTheRest() {
        let day = "2026-12-30"
        let rows = DayActions.rows(["a", "b", "c", "d"].map { task($0, due: day, rank: $0) }, day: day)
        XCTAssertEqual(DayActions.shown(rows, expanded: false).map(\.id), ["a", "b"])
        XCTAssertEqual(DayActions.shown(rows, expanded: true).map(\.id), ["a", "b", "c", "d"])
        XCTAssertEqual(DayActions.shown(rows, expanded: false, keeping: ["d"]).map(\.id), ["a", "b", "d"], "one just added shows")
        XCTAssertEqual(DayActions.shown([], expanded: false), [])
    }

    // MARK: - The field

    func testASecondReturnAddsNothingAndCloses() {
        var draft = DayActionDraft()
        draft.isOpen = true
        draft.words = "  Call Sam "
        XCTAssertEqual(draft.submit(), "Call Sam")
        XCTAssertTrue(draft.isOpen, "open for the next one")
        XCTAssertNil(draft.submit())
        XCTAssertFalse(draft.isOpen)
    }

    func testWordsComeBackWhenTheyCouldNotBeQueued() {
        var draft = DayActionDraft(saved: "Call Sam")
        XCTAssertTrue(draft.isOpen, "words left in the field open it again")
        XCTAssertNotNil(draft.submit())
        draft.putBack("Call Sam")
        XCTAssertEqual(draft.words, "Call Sam")
        XCTAssertTrue(draft.isOpen)
        XCTAssertEqual(draft.problem, DayActionDraft.notSaved)
        XCTAssertFalse(DayActionDraft(saved: "  ").isOpen)
    }

    // MARK: - Sync

    @MainActor
    private struct Rig {
        let server: FixtureServer
        let container: ModelContainer
        let engine: SyncEngine
        var queue: ActionQueue { engine.queue }
        var today: String { server.todayKey }

        func task(_ id: String) throws -> PlannerTask? {
            try container.mainContext.fetch(FetchDescriptor<PlannerTask>()).first { $0.id == id }
        }
    }

    private func rig(server: FixtureServer = FixtureServer(supportsPlan: true), container: ModelContainer? = nil) async throws -> Rig {
        let token = server.issueToken()
        let store = try container ?? AppSchema.makeContainer(inMemory: true)
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let rig = Rig(server: server, container: store, engine: SyncEngine(container: store, api: api))
        await rig.engine.syncNow()
        return rig
    }

    func testAnAddCarriesItsDay() async throws {
        let rig = try await rig()
        let add = try rig.queue.enqueue(.addTask(id: "call", list: .todo, title: "Call Sam", dueDay: rig.today))
        XCTAssertEqual(add.dataObject["due_day"] as? String, rig.today)
        XCTAssertEqual(try rig.task("call")?.dueDay, rig.today, "on Today before it is sent")
        await rig.engine.syncNow()
        XCTAssertEqual(rig.server.planRow("tasks", "call")?["due_day"] as? String, rig.today)
        XCTAssertEqual(try rig.task("call")?.dueDay, rig.today)
        XCTAssertEqual(try rig.task("call")?.version, 1)
        let plain = try rig.queue.enqueue(.addTask(id: "plain", list: .todo, title: "Someday"))
        XCTAssertNil(plain.dataObject["due_day"])
    }

    func testTickUntickAndEditReachTheServer() async throws {
        let rig = try await rig()
        try rig.queue.enqueue(.addTask(id: "call", list: .todo, title: "Call Sam", dueDay: rig.today))
        try rig.queue.enqueue(.tickTask("call"))
        await rig.engine.syncNow()
        XCTAssertNotNil(rig.server.planRow("tasks", "call")?["done_at"] as? String)
        try rig.queue.enqueue(.untickTask("call"))
        try rig.queue.enqueue(.editTask("call", ["title": "Call Alex"]))
        await rig.engine.syncNow()
        XCTAssertNil(rig.server.planRow("tasks", "call")?["done_at"] as? String)
        XCTAssertEqual(rig.server.planRow("tasks", "call")?["title"] as? String, "Call Alex", "the edit named the newest version")
        XCTAssertEqual(try rig.task("call")?.title, "Call Alex")
        XCTAssertEqual(rig.queue.pendingCount, 0)
        XCTAssertNil(rig.queue.notice)
    }

    func testDeleteAndRestoreShowAtOnceAndLand() async throws {
        let rig = try await rig()
        rig.server.goOffline()
        try rig.queue.enqueue(.deleteTask("planner-book"))
        XCTAssertNotNil(try rig.task("planner-book")?.deletedAt)
        try rig.queue.enqueue(.restoreTask("planner-book"))
        XCTAssertNil(try rig.task("planner-book")?.deletedAt, "Undo shows with no signal")
        rig.server.goOnline()
        await rig.engine.syncNow(force: true)
        XCTAssertNil(rig.server.planRow("tasks", "planner-book")?["deleted_at"] as? String)
        XCTAssertNil(try rig.task("planner-book")?.deletedAt)
        XCTAssertEqual(rig.queue.pendingCount, 0)
    }

    func testARefusedRestoreIsTakenBack() async throws {
        // Without the plan the fixture knows no restore.
        let rig = try await rig(server: FixtureServer())
        let gone = PlannerTask(id: "gone", list: "todo", title: "Old", dueDay: rig.today, version: 1, deletedAt: "2026-12-30T10:00:00Z")
        rig.container.mainContext.insert(gone)
        try rig.queue.enqueue(.restoreTask("gone"))
        XCTAssertNil(gone.deletedAt)
        try await rig.queue.flush()
        XCTAssertEqual(gone.deletedAt, "2026-12-30T10:00:00Z")
        XCTAssertNotNil(rig.queue.notice)
    }

    /// Ticked here with no signal, opened again on the laptop later: that stands, and he is told in words.
    func testATickOlderThanTheLaptopsIsPutRight() async throws {
        let rig = try await rig()
        rig.server.changeElsewhere("tasks", "planner-book", ["ticked_last": "2099-01-01T00:00:00.000Z"])
        try rig.queue.enqueue(.tickTask("planner-book"))
        XCTAssertNotNil(try rig.task("planner-book")?.doneAt)
        await rig.engine.syncNow()
        XCTAssertNil(try rig.task("planner-book")?.doneAt)
        XCTAssertEqual(try rig.task("planner-book")?.version, 2, "the server's own row came with it")
        XCTAssertEqual(rig.queue.pendingCount, 0)
        XCTAssertEqual(rig.queue.notice,
                       "'Return the library book' was opened again somewhere else after you ticked it, so it's still open.")
        XCTAssertEqual(ActionQueue.noticeLine(type: "untick_task", title: nil, reason: "older than current state"),
                       "That was ticked somewhere else after you opened it again, so it's done.")
    }

    /// Added, ticked and renamed with no signal, then the app is closed: a full sync before they are sent
    /// drops nothing, and each lands once.
    func testOfflineChangesOutliveARelaunchAndAFullSync() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("day-actions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("cache.store")
        let server = FixtureServer(supportsPlan: true)
        do {
            let first = try await rig(server: server, container: try AppSchema.makeContainer(url: url))
            server.goOffline()
            try first.queue.enqueue(.addTask(id: "one", list: .todo, title: "Call Sam", dueDay: first.today))
            try first.queue.enqueue(.addTask(id: "two", list: .todo, title: "Call Sam", dueDay: first.today))
            try first.queue.enqueue(.tickTask("two"))
            try first.queue.enqueue(.editTask("one", ["title": "Call Alex"]))
            await first.engine.syncNow()
            XCTAssertEqual(first.queue.pendingCount, 4)
        }

        // Still offline: `rig` syncs as the app does when it opens.
        let second = try await rig(server: server, container: try AppSchema.makeContainer(url: url))
        XCTAssertEqual(second.queue.pendingCount, 4)
        XCTAssertEqual(try second.task("one")?.title, "Call Alex")
        XCTAssertEqual(try second.task("one")?.dueDay, second.today)
        XCTAssertNotNil(try second.task("two")?.doneAt)

        // The server answers but takes nothing yet, and sends its whole list.
        server.goOnline()
        server.setFailActions(true)
        await second.engine.syncNow(force: true, full: true)
        XCTAssertEqual(second.queue.pendingCount, 4)
        XCTAssertEqual(try second.task("one")?.title, "Call Alex")
        XCTAssertNotNil(try second.task("two")?.doneAt)

        server.setFailActions(false)
        await second.engine.syncNow(force: true)
        XCTAssertEqual(second.queue.pendingCount, 0)
        XCTAssertEqual(server.planRow("tasks", "one")?["title"] as? String, "Call Alex")
        XCTAssertEqual(server.planRow("tasks", "one")?["due_day"] as? String, second.today)
        XCTAssertNotNil(server.planRow("tasks", "two")?["done_at"] as? String)
        XCTAssertNil(second.queue.notice)
    }

    /// He frees the day: blocks come off it, and these have none.
    func testFreeingTheDayKnowsNothingOfThem() {
        XCTAssertEqual(RestOfDay.hobbies([task("a", "Call Sam", due: "2026-12-30")]), [])
    }
}
