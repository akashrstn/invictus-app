import XCTest
import SwiftData
@testable import Invictus

// The offline tests.
// These are the tests the night's Built-when list names: the action queue and the sync engine
// against the in-process fixture server. No test here touches the real network.
//   1. offline: queue then flush
//   2. a duplicate action
//   3. a plan replaced while ticks are queued
//   4. a relaunch with 3 actions queued
// and with them: batches of 50, the backoff sequence, `error` results, and the API client's errors.

private final class TestClock {
    var now: Date
    init(_ now: Date = Date()) { self.now = now }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
private struct Rig {
    let server: FixtureServer
    let container: ModelContainer
    let api: APIClient
    let engine: SyncEngine
    let clock: TestClock

    var queue: ActionQueue { engine.queue }
    var context: ModelContext { container.mainContext }

    init(server: FixtureServer = FixtureServer(), container: ModelContainer? = nil) throws {
        let clock = TestClock()
        let token = server.issueToken()
        let store = try container ?? makeContainer(inMemory: true)
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        self.server = server
        self.container = store
        self.api = api
        self.clock = clock
        self.engine = SyncEngine(container: store, api: api, now: { clock.now })
    }

    func blocks() throws -> [Block] {
        try context.fetch(FetchDescriptor<Block>()).sorted { $0.startAt < $1.startAt }
    }

    func block(_ id: String) throws -> Block? {
        try blocks().first { $0.id == id }
    }

    func block(titled title: String) throws -> Block? {
        try blocks().first { $0.title == title }
    }

    func queued() throws -> [QueuedAction] {
        try queue.pending()
    }

    func plannerTask(_ id: String) throws -> PlannerTask? {
        try context.fetch(FetchDescriptor<PlannerTask>()).first { $0.id == id }
    }

    func send(_ draft: ActionDraft) async throws {
        let payload = ActionPayload(id: UUID().uuidString.lowercased(), type: draft.type,
                                    at: ISOTime.string(from: clock.now),
                                    dataJSON: try JSONSerialization.data(withJSONObject: draft.data))
        let results = try await api.send(actions: [payload])
        XCTAssertEqual(results.first?.result, "applied")
    }
}

@MainActor
final class SyncTests: XCTestCase {
    private let tickTitles = ["Module A: read chapter 2", "Rice and beans", "Gym: upper body"]

    func testPlannerTaskSyncAppliesFieldsAndUpdatesExistingRows() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let book = try XCTUnwrap(try rig.plannerTask("planner-book"))
        XCTAssertEqual(book.list, "todo")
        XCTAssertEqual(book.title, "Return the library book")
        XCTAssertEqual(book.area, "Education")
        XCTAssertEqual(book.module, "Module A")
        XCTAssertEqual(book.dueDay, rig.server.todayKey)
        XCTAssertEqual(book.sortRank, "i")
        XCTAssertEqual(book.version, 1)
        XCTAssertNotNil(book.changedAt)
        XCTAssertNil(book.doneAt)
        XCTAssertEqual(try rig.plannerTask("planner-job")?.anchor, "18:30")
        XCTAssertEqual(try SyncState.current(in: rig.context).plannerTasksEnabled, true)

        try await rig.send(.tickTask(book.id))
        await rig.engine.syncNow()
        XCTAssertEqual(book.doneAt, ISOTime.string(from: rig.clock.now))
        XCTAssertEqual(book.version, 2)

        await rig.engine.syncNow()
        XCTAssertEqual(try SyncState.current(in: rig.context).plannerTasksEnabled, true)
    }

    func testPlannerTaskFeedBootstrapsWithAnExistingMarkerAndNoDelta() async throws {
        let rig = try Rig()
        let state = try SyncState.current(in: rig.context)
        state.marker = rig.server.marker
        try rig.context.save()

        await rig.engine.syncNow()

        XCTAssertEqual(state.plannerTasksEnabled, true)
        XCTAssertNotNil(try rig.plannerTask("planner-book"))
    }

    func testSyncWithoutPlannerTaskKeyKeepsLegacyMode() async throws {
        let rig = try Rig(server: FixtureServer(supportsPlannerTasks: false))
        await rig.engine.syncNow()

        XCTAssertNil(try SyncState.current(in: rig.context).plannerTasksEnabled)
        XCTAssertNil(try rig.plannerTask("planner-book"))
        XCTAssertEqual(try rig.context.fetchCount(FetchDescriptor<SmallTask>()), 2)
    }

    func testEmptyPlannerTasksKeyEnablesPlannerMode() throws {
        let rig = try Rig()
        let payload = Data(#"{"marker":1,"full":true,"changed":{"tasks":[]}}"#.utf8)
        try rig.engine.apply(JSONDecoder().decode(SyncResponse.self, from: payload))
        XCTAssertEqual(try SyncState.current(in: rig.context).plannerTasksEnabled, true)
    }

    func testFullSyncDropsStalePlannerTasksAndKeepsQueuedAdds() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        rig.context.insert(PlannerTask(id: "stale-task", list: "todo", title: "Old"))
        let id = UUID().uuidString.lowercased()
        try rig.queue.enqueue(.addTask(id: id, list: .shopping, title: "Pears"))
        rig.server.setFailActions(true)

        await rig.engine.syncNow()
        XCTAssertNotNil(try rig.plannerTask("stale-task"))

        await rig.engine.syncNow(full: true)
        XCTAssertNil(try rig.plannerTask("stale-task"))
        XCTAssertNotNil(try rig.plannerTask("planner-book"))
        XCTAssertEqual(try rig.plannerTask(id)?.title, "Pears")
        XCTAssertEqual(try rig.queued().count, 1)
    }

    func testDeltaRemovesGonePlannerTasks() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        XCTAssertNotNil(try rig.plannerTask("planner-email"))
        try await rig.send(.deleteTask("planner-email"))
        await rig.engine.syncNow()

        XCTAssertNil(try rig.plannerTask("planner-email"))
        XCTAssertNotNil(try rig.plannerTask("planner-milk"))
    }

    func testPlannerTaskActionsAreOptimisticAndSyncToFixture() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = UUID().uuidString.lowercased()

        let add = try rig.queue.enqueue(.addTask(id: id, list: .shopping, title: "Pears",
                                                area: "Free time", module: "Module A"))
        let task = try XCTUnwrap(try rig.plannerTask(id))
        XCTAssertEqual(add.dataObject["list"] as? String, "shopping")
        XCTAssertEqual(add.dataObject["id"] as? String, id)
        XCTAssertEqual(task.title, "Pears")
        XCTAssertEqual(task.list, "shopping")
        XCTAssertEqual(task.area, "Free time")
        XCTAssertEqual(task.module, "Module A")
        XCTAssertNil(task.doneAt)
        XCTAssertNil(task.version)
        await rig.engine.syncNow()
        XCTAssertEqual(task.version, 1)

        let tick = try rig.queue.enqueue(.tickTask(id))
        XCTAssertEqual(tick.dataObject["id"] as? String, id)
        XCTAssertEqual(task.doneAt, tick.atISO)
        await rig.engine.syncNow()
        XCTAssertEqual(task.doneAt, tick.atISO)
        XCTAssertEqual(task.version, 2)

        let untick = try rig.queue.enqueue(.untickTask(id))
        XCTAssertEqual(untick.dataObject["id"] as? String, id)
        XCTAssertNil(task.doneAt)
        await rig.engine.syncNow()
        XCTAssertNil(task.doneAt)
        XCTAssertEqual(task.version, 3)

        let delete = try rig.queue.enqueue(.deleteTask(id))
        XCTAssertEqual(delete.dataObject["id"] as? String, id)
        XCTAssertEqual(task.deletedAt, delete.atISO)
        XCTAssertFalse(PlannerTaskRules.isListed(task, held: PlannerTaskRules.Held([], today: DayKey.key(for: Date()))))
        await rig.engine.syncNow()
        XCTAssertNil(try rig.plannerTask(id))
        XCTAssertTrue(try rig.queued().isEmpty)
    }

    func testDroppedPlannerTaskActionsRestoreOptimisticChanges() async throws {
        let rig = try Rig(server: FixtureServer(supportsPlannerTasks: false))
        let id = UUID().uuidString.lowercased()
        try rig.queue.enqueue(.addTask(id: id, list: .shopping, title: "Pears"))
        XCTAssertNotNil(try rig.plannerTask(id))
        try await rig.queue.flush()
        XCTAssertNil(try rig.plannerTask(id))
        XCTAssertEqual(rig.queue.notice, "A new task 'Pears' didn't count: unknown action")

        let task = PlannerTask(id: id, list: "shopping", title: "Pears", version: 1)
        rig.context.insert(task)
        try rig.queue.enqueue(.tickTask(id))
        XCTAssertNotNil(task.doneAt)
        try await rig.queue.flush()
        XCTAssertNil(task.doneAt)
        XCTAssertEqual(rig.queue.notice, "A tick on 'Pears' didn't count: unknown action")

        let doneAt = ISOTime.string(from: rig.clock.now.addingTimeInterval(-60))
        task.doneAt = doneAt
        try rig.queue.enqueue(.untickTask(id))
        XCTAssertNil(task.doneAt)
        try await rig.queue.flush()
        XCTAssertEqual(task.doneAt, doneAt)
        XCTAssertEqual(rig.queue.notice, "An untick on 'Pears' didn't count: unknown action")

        try rig.queue.enqueue(.deleteTask(id))
        XCTAssertNotNil(task.deletedAt)
        try await rig.queue.flush()
        XCTAssertNil(task.deletedAt)
        XCTAssertEqual(task.doneAt, doneAt)
        XCTAssertEqual(rig.queue.notice, "A deleted task on 'Pears' didn't count: unknown action")
    }

    func testDroppedPlannerTickRebasesLaterUntick() async throws {
        let rig = try Rig(server: FixtureServer(supportsPlannerTasks: false))
        let task = PlannerTask(id: "pear-task", list: "shopping", title: "Pears", version: 1)
        rig.context.insert(task)
        try rig.queue.enqueue(.tickTask(task.id))
        try rig.queue.enqueue(.untickTask(task.id))
        XCTAssertNil(task.doneAt)

        try await rig.queue.flush()

        XCTAssertTrue(try rig.queued().isEmpty)
        XCTAssertNil(task.doneAt)
    }

    private func temporaryStoreURL() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("sync-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("cache.store")
    }

    private func blockIds(titled titles: [String], in rig: Rig) throws -> [String] {
        try titles.map { title in
            try XCTUnwrap(try rig.block(titled: title)?.id, "no block titled \(title)")
        }
    }

    // MARK: - First sync

    func testFirstSyncFillsTheCache() async throws {
        let rig = try Rig()
        XCTAssertNil(rig.engine.lastSyncedAt)
        await rig.engine.syncNow()

        XCTAssertFalse(rig.engine.isOffline)
        XCTAssertNotNil(rig.engine.lastSyncedAt)
        let blocks = try rig.blocks()
        XCTAssertEqual(blocks.map(\.id), rig.server.todayBlockIds)
        XCTAssertEqual(blocks.count, 7)
        XCTAssertEqual(blocks.first?.title, "Porridge")
        XCTAssertEqual(blocks.first?.state, "done")
        XCTAssertEqual(blocks.first?.area, .free)
        XCTAssertEqual(blocks.first?.minutes, 30)
        XCTAssertEqual(blocks.first?.day, rig.server.todayKey)
        XCTAssertEqual(try rig.block(titled: "Module A: read chapter 2")?.area, .education)
        XCTAssertEqual(try rig.block(titled: "Module A: read chapter 2")?.minutes, 90)

        XCTAssertEqual(try rig.context.fetch(FetchDescriptor<SmallTask>()).count, 2)
        let deadlines = try rig.context.fetch(FetchDescriptor<Deadline>())
        XCTAssertEqual(Set(deadlines.map(\.key)), ["module-a-cw1", "module-b-quiz"])

        let state = try SyncState.current(in: rig.context)
        XCTAssertEqual(state.marker, rig.server.marker)
        XCTAssertGreaterThan(state.marker, 0)
    }

    func testSecondSyncAsksOnlyForChanges() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = try XCTUnwrap(rig.server.blockId(titled: "Free evening"))
        // Something else changes a block on the server.
        let other = APIClient(baseURL: rig.server.baseURL, session: rig.server.makeSession(),
                              token: { [server = rig.server] in server.issueToken() })
        let payload = ActionPayload(id: UUID().uuidString.lowercased(), type: "not_needed_block",
                                    at: ISOTime.string(from: Date()),
                                    dataJSON: try JSONSerialization.data(withJSONObject: ["block_id": id]))
        let results = try await other.send(actions: [payload])
        XCTAssertEqual(results.first?.result, "applied")

        await rig.engine.syncNow()
        XCTAssertEqual(try rig.block(id)?.state, "not_needed")
        XCTAssertEqual(try rig.blocks().count, 7)
        XCTAssertEqual(try SyncState.current(in: rig.context).marker, rig.server.marker)
    }

    func testFullSyncDropsBlocksTheServerNoLongerSends() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        // A block left behind by an older server that never said it was gone.
        let stray = Block(id: "stray-1", planId: "old-plan", day: rig.server.todayKey,
                          startAt: "2027-01-12T09:00:00.000Z", endAt: "2027-01-12T09:50:00.000Z",
                          title: "Old copy", kind: "study")
        rig.context.insert(stray)
        try rig.context.save()

        await rig.engine.syncNow()
        XCTAssertNotNil(try rig.block("stray-1"), "an ordinary sync only asks for changes")

        await rig.engine.syncNow(force: true, full: true)
        XCTAssertNil(try rig.block("stray-1"))
        XCTAssertEqual(try rig.blocks().map(\.id), rig.server.todayBlockIds)
    }

    @MainActor
    func testScheduleSignatureChangesOnlyWithWhatNotificationsUse() {
        let now = ISOTime.parse("2027-01-12T10:00:00Z")!
        let a = Block(id: "b1", day: "2027-01-12", startAt: "2027-01-12T11:00:00.000Z",
                      endAt: "2027-01-12T11:50:00.000Z", title: "Read", kind: "study")
        let base = AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now)
        XCTAssertEqual(base, AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now.addingTimeInterval(60)))
        a.state = "done"
        XCTAssertNotEqual(base, AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now))
        a.state = "planned"
        XCTAssertEqual(base, AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now))
        XCTAssertNotEqual(base, AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now.addingTimeInterval(86_400)))
        XCTAssertNotEqual(base, AppModel.scheduleSignature(blocks: [a], specialDates: [SpecialDate(date: "2027-01-13", title: "A day")], now: now))
        // The timer's times too: the laptop can pause it under the same id.
        var timer = FocusTimerState(id: "t", blockId: "b1", title: "Read", firstStep: nil, area: "education", areaHex: "#E3175B",
                                    startedAt: now, plannedMinutes: 50, extendedMinutes: 0)
        let running = AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now, timer: timer)
        timer.pausedAt = now
        let paused = AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now, timer: timer)
        timer.startedAt = now.addingTimeInterval(-60)
        XCTAssertEqual(Set([base, running, paused, AppModel.scheduleSignature(blocks: [a], specialDates: [], now: now, timer: timer)]).count, 4)
    }

    // MARK: - 1. Offline: queue, then flush

    func testOfflineQueueThenFlush() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let ids = try blockIds(titled: tickTitles, in: rig)

        rig.server.goOffline()
        for id in ids { try rig.queue.enqueue(.tickBlock(id)) }

        // The cache shows the ticks at once; nothing has reached the server.
        for id in ids {
            XCTAssertEqual(try rig.block(id)?.state, "done")
            XCTAssertEqual(rig.server.blockState(id: id), "planned")
        }
        XCTAssertEqual(try rig.queued().count, 3)
        XCTAssertEqual(rig.queue.pendingCount, 3)

        // A sync while offline keeps everything and notes the failure.
        await rig.engine.syncNow()
        XCTAssertTrue(rig.engine.isOffline)
        XCTAssertEqual(try rig.queued().count, 3)
        XCTAssertEqual(try rig.queued().map(\.attempts), [1, 1, 1])
        for id in ids { XCTAssertEqual(try rig.block(id)?.state, "done") }

        // Back online, after the 2 s backoff: the queue empties and the server has the ticks.
        rig.server.goOnline()
        rig.clock.advance(3)
        await rig.engine.syncNow()
        XCTAssertFalse(rig.engine.isOffline)
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertEqual(rig.queue.pendingCount, 0)
        for id in ids {
            XCTAssertEqual(rig.server.blockState(id: id), "done")
            XCTAssertEqual(try rig.block(id)?.state, "done")
        }
        XCTAssertNil(rig.engine.notice)
    }

    func testNetworkReturnFlushesWithoutWaitingForTheBackoff() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = try XCTUnwrap(try blockIds(titled: tickTitles, in: rig).first)

        rig.server.goOffline()
        try rig.queue.enqueue(.tickBlock(id))
        await rig.engine.syncNow()
        XCTAssertEqual(try rig.queued().first?.attempts, 1)

        // Still inside the backoff: an ordinary sync does not send the action again.
        rig.server.goOnline()
        let before = rig.server.actionRequestCount
        await rig.engine.syncNow()
        XCTAssertEqual(rig.server.actionRequestCount, before)
        XCTAssertEqual(try rig.queued().count, 1)
        XCTAssertEqual(try rig.block(id)?.state, "done", "a queued tick must not flicker back after a sync")

        // The network coming back forces it.
        await rig.engine.syncNow(force: true)
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertEqual(rig.server.blockState(id: id), "done")
    }

    // MARK: - 2. A duplicate action

    func testDuplicateActionCountsOnce() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = try XCTUnwrap(try blockIds(titled: tickTitles, in: rig).first)

        let action = try rig.queue.enqueue(.tickBlock(id))
        let payload = ActionPayload(id: action.id, type: action.type, at: action.atISO, dataJSON: action.dataJSON)

        // The action reaches the server, but the phone never hears back (say the answer was lost).
        let first = try await rig.api.send(actions: [payload])
        XCTAssertEqual(first.map(\.result), ["applied"])
        XCTAssertEqual(rig.server.appliedCount, 1)
        XCTAssertEqual(try rig.queued().count, 1)

        // The queue sends it again with the same id: a duplicate, treated as applied.
        let second = try await rig.api.send(actions: [payload])
        XCTAssertEqual(second.map(\.result), ["duplicate"])
        try await rig.queue.flush()
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertEqual(rig.server.appliedCount, 1, "the tick must not count twice")
        XCTAssertEqual(rig.server.blockState(id: id), "done")
        XCTAssertEqual(try rig.block(id)?.state, "done")
        XCTAssertNil(rig.queue.notice)
    }

    // MARK: - 3. A plan replaced while ticks are queued

    func testPlanReplacedWhileTicksQueued() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let oldIds = try blockIds(titled: Array(tickTitles.prefix(2)), in: rig)

        rig.server.goOffline()
        for id in oldIds { try rig.queue.enqueue(.tickBlock(id)) }
        for id in oldIds { XCTAssertEqual(try rig.block(id)?.state, "done") }

        // Meanwhile the plan is replaced on the server: the same day, new block ids.
        let newIds = rig.server.replaceTodayPlan()
        XCTAssertTrue(Set(newIds).isDisjoint(with: oldIds))
        rig.server.goOnline()

        // The flush gets `dropped: block replaced`; the optimistic ticks are undone.
        try await rig.queue.flush()
        XCTAssertEqual(try rig.queued().count, 0)
        for id in oldIds { XCTAssertEqual(try rig.block(id)?.state, "planned") }
        XCTAssertEqual(rig.server.appliedCount, 0)

        // One line of notice, naming the first tick that did not count.
        let notice = try XCTUnwrap(rig.engine.notice)
        XCTAssertFalse(notice.contains("\n"))
        XCTAssertTrue(notice.hasPrefix("A tick on 'Module A: read chapter 2' didn't count: block replaced"), notice)
        XCTAssertTrue(notice.hasSuffix("(and 1 more)"), notice)

        // After the sync the cache holds the new blocks only.
        await rig.engine.syncNow()
        let blocks = try rig.blocks()
        XCTAssertEqual(blocks.map(\.id), rig.server.todayBlockIds)
        XCTAssertEqual(Set(blocks.map(\.id)), Set(newIds))
        XCTAssertEqual(try rig.block(titled: "Module A: read chapter 2")?.state, "planned")
        XCTAssertEqual(try rig.block(titled: "Porridge")?.state, "done")
        XCTAssertNotNil(rig.engine.notice, "the notice stays until the screen clears it")
    }

    func testOneDroppedActionGivesTheExactLine() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = try XCTUnwrap(try blockIds(titled: tickTitles, in: rig).first)
        try rig.queue.enqueue(.tickBlock(id))
        rig.server.replaceTodayPlan()
        await rig.engine.syncNow()
        XCTAssertEqual(rig.engine.notice, "A tick on 'Module A: read chapter 2' didn't count: block replaced")
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertEqual(Set(try rig.blocks().map(\.id)), Set(rig.server.todayBlockIds))
    }

    func testADroppedNoticeClearsItselfAfterTenMinutes() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = try XCTUnwrap(try blockIds(titled: tickTitles, in: rig).first)
        try rig.queue.enqueue(.tickBlock(id))
        rig.server.replaceTodayPlan()
        await rig.engine.syncNow()
        XCTAssertNotNil(rig.engine.notice)
        rig.clock.now = rig.clock.now.addingTimeInterval(60 * 60)
        try await rig.queue.flush()
        XCTAssertNotNil(rig.engine.notice, "he has not seen it yet")
        rig.engine.noticeSeen()
        rig.clock.now = rig.clock.now.addingTimeInterval(9 * 60)
        try await rig.queue.flush()
        XCTAssertNotNil(rig.engine.notice, "still fresh at 9 minutes")
        rig.clock.now = rig.clock.now.addingTimeInterval(2 * 60)
        try await rig.queue.flush()
        XCTAssertNil(rig.engine.notice)
    }

    /// The screen does not draw the same words again, so it never says a second time that they were seen.
    func testTheSameNoticeAgainStillClearsItself() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        rig.queue.notice = "Two other blocks are still started"
        rig.engine.noticeSeen()
        rig.clock.now = rig.clock.now.addingTimeInterval(8 * 60)
        rig.queue.notice = "Two other blocks are still started"
        rig.clock.now = rig.clock.now.addingTimeInterval(8 * 60)
        try await rig.queue.flush()
        XCTAssertNotNil(rig.engine.notice, "ten minutes from the second time")
        rig.clock.now = rig.clock.now.addingTimeInterval(3 * 60)
        try await rig.queue.flush()
        XCTAssertNil(rig.engine.notice)
        // Another one starts unseen.
        rig.queue.notice = "Something else"
        rig.clock.now = rig.clock.now.addingTimeInterval(60 * 60)
        try await rig.queue.flush()
        XCTAssertNotNil(rig.engine.notice)
    }

    /// Locking the phone cancels the task that asked for a sync: the sync still finishes, and nothing
    /// reads as offline.
    func testACancelledCallerDoesNotCutTheSyncOff() async throws {
        let rig = try Rig()
        let task = Task { await rig.engine.syncNow() }
        task.cancel()
        await task.value
        XCTAssertFalse(rig.engine.isOffline)
        XCTAssertNotNil(rig.engine.lastSyncedAt)
        XCTAssertFalse(try rig.blocks().isEmpty)
    }

    func testACancelledRequestIsNotOffline() async throws {
        let rig = try Rig()
        let api = rig.api
        let task = Task { try await api.sync(since: 0) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("it was cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }

    // MARK: - A refusal, then the truth from the server

    /// Two moves of one block, both refused: what the first left behind must not stay on screen, not
    /// even when the sync after the refusals fails.
    func testTwoRefusedMovesLeaveTheServersTime() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let gym = try XCTUnwrap(try rig.block(titled: "Gym: upper body"))
        let shift = try XCTUnwrap(try rig.block(titled: "Shift at Example Cafe")?.start)
        let before = gym.startAt
        for minutes in [30.0, 60.0] {
            let start = shift.addingTimeInterval(minutes * 60)
            try rig.queue.enqueue(.moveBlock(gym.id, start: start, end: start.addingTimeInterval(3600)))
        }
        try await rig.queue.flush()
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertNotNil(rig.engine.notice)

        rig.server.goOffline()
        await rig.engine.syncNow()
        XCTAssertEqual(try SyncState.current(in: rig.context).marker, 0, "still to be asked for")
        rig.server.goOnline()
        await rig.engine.syncNow()
        XCTAssertEqual(try rig.block(titled: "Gym: upper body")?.startAt, before)
        XCTAssertEqual(try SyncState.current(in: rig.context).marker, rig.server.marker)
    }

    /// The fixture server refuses what the real one does (movePlannedBlock, setSetting).
    func testMovesAndSettingsTheServerRefuses() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let gym = try XCTUnwrap(try rig.block(titled: "Gym: upper body"))
        let today = rig.server.todayKey
        func notice(_ draft: ActionDraft) async throws -> String? {
            rig.queue.notice = nil
            try rig.queue.enqueue(draft)
            try await rig.queue.flush()
            return rig.queue.notice
        }
        let tomorrow = try XCTUnwrap(DayKey.date(day: DayKey.key(today, addingDays: 1), hour: 10, minute: 0))
        let elsewhere = try await notice(.moveBlock(gym.id, start: tomorrow, end: tomorrow.addingTimeInterval(3600)))
        XCTAssertEqual(elsewhere, "'Gym: upper body' didn't fit there any more, so it stays as it was.")
        XCTAssertEqual(ActionQueue.noticeLine(type: "missed_tomorrow", title: "Read", reason: "no room"),
                       "That day has no room left for 'Read', so it stays as it was.")

        let ahead = try await notice(.setSetting(key: OpenDay.settingKey, value: DayKey.key(today, addingDays: 2)))
        let stays = "The new day couldn't be opened, so this one stays."
        XCTAssertEqual(ahead, stays)
        let back = try await notice(.setSetting(key: OpenDay.settingKey, value: DayKey.key(today, addingDays: -1)))
        XCTAssertNil(back, "a day already over: a later one is open")
        let unknown = try await notice(.setSetting(key: "inbox_sent", value: "1"))
        XCTAssertTrue(unknown?.hasSuffix("setting not allowed") ?? false, unknown ?? "applied")
        let next = try await notice(.setSetting(key: OpenDay.settingKey, value: DayKey.key(today, addingDays: 1)))
        XCTAssertNil(next)
    }

    func testARefusalTakesTheUndoAway() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        var refusals = 0
        rig.queue.onRefused = { _, _ in refusals += 1 }
        let id = try XCTUnwrap(try blockIds(titled: tickTitles, in: rig).first)
        try rig.queue.enqueue(.startBlock(id))
        try await rig.queue.flush()
        XCTAssertEqual(refusals, 0)
        try rig.queue.enqueue(.startBlock("no-such-block"))
        try await rig.queue.flush()
        XCTAssertEqual(refusals, 1)
    }

    func testOnlyABlockEndedHereCountsAsEndedHere() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let ids = try blockIds(titled: tickTitles, in: rig)
        try rig.queue.enqueue(.tickBlock(ids[0]))
        try rig.queue.enqueue(.notNeededBlock(ids[1]))
        try await rig.send(.tickBlock(ids[2]))
        await rig.engine.syncNow()
        XCTAssertEqual(try rig.block(ids[2])?.state, Block.stateDone)
        XCTAssertEqual(ids.map { rig.queue.takeEndedHere($0) }, [true, true, false])
        XCTAssertFalse(rig.queue.takeEndedHere(ids[0]), "asked once")
    }

    func testNoticeLines() {
        XCTAssertEqual(ActionQueue.noticeLine(type: "move_block", title: "Gym", reason: "day is past"),
                       "That day is over, so 'Gym' stays as it was.")
        XCTAssertEqual(ActionQueue.noticeLine(type: "tick_block", title: "Porridge", reason: "block replaced"),
                       "A tick on 'Porridge' didn't count: block replaced")
        XCTAssertEqual(ActionQueue.noticeLine(type: "untick_deadline", title: nil, reason: nil),
                       "An untick didn't count")
        XCTAssertEqual(ActionQueue.noticeLine(type: "stop_timer", title: "", reason: "timer not found"),
                       "A timer change didn't count: timer not found")
        XCTAssertFalse(ActionQueue.noticeLine(type: "tick_block", title: "two\nlines", reason: "a\nb").contains("\n"))
        XCTAssertEqual(ActionQueue.noticeLine(type: "start_timer", title: "Gym", reason: "not open"),
                       "'Gym' was already ended somewhere else, so no timer is running on it.")
        XCTAssertEqual(ActionQueue.noticeLine(type: "extend_timer", title: nil, reason: "timer not running"),
                       "That timer had already stopped somewhere else, so no time was added.")
        XCTAssertEqual(ActionQueue.noticeLine(type: "start_block", title: "Gym", reason: "older than current state"),
                       "'Gym' was changed somewhere else after that, so it stays as it is there.")
    }

    // MARK: - 4. A relaunch with 3 actions queued

    func testRelaunchWithThreeActionsQueued() async throws {
        let url = try temporaryStoreURL()
        let server = FixtureServer()
        var ids: [String] = []

        // First run: sync, go offline, queue 3 ticks, then the app goes away.
        do {
            let rig = try Rig(server: server, container: try AppSchema.makeContainer(url: url))
            await rig.engine.syncNow()
            ids = try blockIds(titled: tickTitles, in: rig)
            server.goOffline()
            for id in ids { try rig.queue.enqueue(.tickBlock(id)) }
            XCTAssertEqual(try rig.queued().count, 3)
        }

        // Second run: a new container on the same file, a new engine and queue.
        let rig = try Rig(server: server, container: try AppSchema.makeContainer(url: url))
        let queued = try rig.queued()
        XCTAssertEqual(queued.count, 3)
        XCTAssertEqual(rig.queue.pendingCount, 3)
        XCTAssertEqual(queued.map(\.type), ["tick_block", "tick_block", "tick_block"])
        XCTAssertEqual(queued.compactMap(\.targetId), ids)
        for id in ids {
            XCTAssertEqual(try rig.block(id)?.state, "done", "the optimistic tick is still shown")
            XCTAssertEqual(server.blockState(id: id), "planned")
        }

        server.goOnline()
        let before = server.actionRequestCount
        await rig.engine.syncNow()
        XCTAssertEqual(server.actionRequestCount, before + 1)
        XCTAssertEqual(try rig.queued().count, 0)
        for id in ids { XCTAssertEqual(server.blockState(id: id), "done") }
        XCTAssertEqual(server.appliedCount, 3)

        // An action queued after the relaunch goes behind the old ones.
        let next = try rig.queue.enqueue(.untickBlock(ids[0]))
        XCTAssertGreaterThan(next.order, queued.map(\.order).max() ?? 0)
    }

    // MARK: - Wake and sleep times

    private func dayRow(_ day: String, in rig: Rig) throws -> DaySetting? {
        try rig.context.fetch(FetchDescriptor<DaySetting>()).first { $0.day == day }
    }

    private func book(_ rig: Rig) throws -> DayTimes {
        DayTimes(rows: try rig.context.fetch(FetchDescriptor<DaySetting>()),
                 settings: try rig.context.fetch(FetchDescriptor<Setting>()))
    }

    func testDayTimesShowAtOnceAndTheServerMovesTheDay() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let day = DayKey.key(rig.server.todayKey, addingDays: 1)
        XCTAssertEqual(try book(rig).wake(day), "08:00", "the usual time comes with the settings")
        XCTAssertEqual(try book(rig).sleep(day), "00:00")
        let start = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        try rig.queue.enqueue(.placeTask("planner-book", blockId: "moved", day: day, start: start, minutes: 30))

        try rig.queue.enqueue(.setDayTimes([.wake: "10:00", .sleep: "23:30"], day: day))
        XCTAssertEqual(try dayRow(day, in: rig)?.wakeTime, "10:00")
        XCTAssertEqual(try dayRow(day, in: rig)?.sleepTime, "23:30")
        XCTAssertNil(rig.server.dayTimes(day))

        await rig.engine.syncNow()
        XCTAssertEqual(rig.server.dayTimes(day)?.wake, "10:00")
        XCTAssertEqual(try dayRow(day, in: rig)?.version, 1)
        XCTAssertEqual(try rig.block("moved")?.start, start.addingTimeInterval(2 * 3600))

        // Nil is the usual time again; the one not named stays.
        try rig.queue.enqueue(.setDayTimes([.wake: nil], day: day))
        await rig.engine.syncNow()
        XCTAssertNil(try dayRow(day, in: rig)?.wakeTime)
        XCTAssertEqual(try dayRow(day, in: rig)?.sleepTime, "23:30")
        XCTAssertNil(rig.server.dayTimes(day)?.wake)
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertNil(rig.engine.notice)
    }

    func testTwoChangesToADayStayInOrderAndSurviveASyncInBetween() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let day = DayKey.key(rig.server.todayKey, addingDays: 1)
        rig.server.setFailActions(true)
        try rig.queue.enqueue(.setDayTimes([.wake: "09:00"], day: day))
        try rig.queue.enqueue(.setDayTimes([.wake: "11:00"], day: day))
        await rig.engine.syncNow(force: true, full: true)
        XCTAssertEqual(try dayRow(day, in: rig)?.wakeTime, "11:00", "a full sync does not undo what is waiting")
        XCTAssertEqual(try rig.queued().map(\.attempts), [1, 0], "the second waits for the first")

        rig.server.setFailActions(false)
        await rig.engine.syncNow(force: true)
        XCTAssertEqual(rig.server.dayTimes(day)?.wake, "11:00")
        XCTAssertEqual(try rig.queued().count, 0)
    }

    func testARefusedDayTimeGoesBackAndSaysSo() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let past = DayKey.key(rig.server.todayKey, addingDays: -1)
        try rig.queue.enqueue(.setDayTimes([.sleep: "22:00"], day: past))
        await rig.engine.syncNow()
        XCTAssertNil(try dayRow(past, in: rig)?.sleepTime)
        XCTAssertEqual(rig.engine.notice, "That day is over, so its times stay as they were.")
        try rig.queue.enqueue(.setDayTimes([.sleep: "05:00"], day: rig.server.todayKey))
        await rig.engine.syncNow()
        XCTAssertNil(try dayRow(rig.server.todayKey, in: rig)?.sleepTime)
        XCTAssertNil(rig.server.dayTimes(rig.server.todayKey))
        XCTAssertTrue(rig.engine.notice?.contains("by 04:00") ?? false)
        XCTAssertEqual(ActionQueue.noticeLine(type: "set_day_times", title: nil, reason: "unknown action type"),
                       "Wake up and sleep times need the server update, so they stay as they were.")
    }

    func testAnOlderServerLeavesDayTimesHidden() async throws {
        let rig = try Rig(server: FixtureServer(supportsDayTimes: false))
        await rig.engine.syncNow()
        XCTAssertFalse(try book(rig).isSupported)
        XCTAssertNil(try SyncState.current(in: rig.context).dayTimesLoaded)
    }

    /// A phone updated to this version has a current marker, so a change-only answer would leave out
    /// what was set on the laptop before.
    func testTimesSetBeforeTheUpdateArrive() async throws {
        let rig = try Rig()
        let day = DayKey.key(rig.server.todayKey, addingDays: 1)
        try await rig.send(.setDayTimes([.wake: "09:30"], day: day))
        let state = try SyncState.current(in: rig.context)
        state.marker = rig.server.marker
        state.plannerTasksEnabled = true
        try rig.context.save()

        await rig.engine.syncNow()
        XCTAssertEqual(try dayRow(day, in: rig)?.wakeTime, "09:30")
        XCTAssertEqual(state.dayTimesLoaded, true)
        let asked = rig.server.syncRequestCount
        await rig.engine.syncNow()
        XCTAssertEqual(rig.server.syncRequestCount, asked + 1, "only once")
    }

    // MARK: - Batches of 50

    func testFlushSendsBatchesOfFifty() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        for number in 0..<120 {
            try rig.queue.enqueue(.addSmallTask(id: "task-\(number)", title: "Task \(number)", area: "Free time"))
        }
        XCTAssertEqual(try rig.queued().count, 120)

        let before = rig.server.actionRequestCount
        try await rig.queue.flush()
        XCTAssertEqual(rig.server.actionRequestCount - before, 3, "120 actions go in 50, 50 and 20")
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertEqual(rig.server.appliedCount, 120)
        // Values for one setting go one at a time instead (ActionOrderTests).
        XCTAssertEqual(rig.server.smallTaskState(id: "task-0"), "open")
        XCTAssertEqual(rig.server.smallTaskState(id: "task-119"), "open")
    }

    // MARK: - Backoff

    func testBackoffSequence() {
        let waits = (1...11).map { ActionQueue.backoff(attempts: $0) }
        XCTAssertEqual(waits, [2, 4, 8, 16, 32, 64, 128, 256, 300, 300, 300])
        XCTAssertEqual(ActionQueue.backoff(attempts: 0), 2)
        XCTAssertEqual(ActionQueue.backoff(attempts: 10_000), 300)
    }

    func testFailedFlushesBackOff() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = try XCTUnwrap(try blockIds(titled: tickTitles, in: rig).first)
        rig.server.goOffline()
        try rig.queue.enqueue(.tickBlock(id))

        var expectedWait: TimeInterval = 2
        for attempt in 1...4 {
            let requestsBefore = rig.server.requestCount
            do {
                try await rig.queue.flush()
                XCTFail("an offline flush must throw")
            } catch {
                XCTAssertEqual(error as? APIError, .offline)
            }
            XCTAssertEqual(rig.server.requestCount, requestsBefore + 1)
            let action = try XCTUnwrap(try rig.queued().first)
            XCTAssertEqual(action.attempts, attempt)
            XCTAssertEqual(action.nextTryAt, rig.clock.now.addingTimeInterval(expectedWait))

            // Before the wait is over nothing is sent.
            rig.clock.advance(expectedWait - 1)
            try await rig.queue.flush()
            XCTAssertEqual(rig.server.requestCount, requestsBefore + 1)

            rig.clock.advance(1)
            expectedWait *= 2
        }
    }

    func testErrorResultKeepsTheActionAndTheSameId() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let id = try XCTUnwrap(try blockIds(titled: tickTitles, in: rig).first)
        let action = try rig.queue.enqueue(.tickBlock(id))
        let actionId = action.id

        rig.server.setFailActions(true)
        try await rig.queue.flush()
        XCTAssertEqual(try rig.queued().map(\.id), [actionId])
        XCTAssertEqual(try rig.queued().first?.attempts, 1)
        XCTAssertEqual(rig.server.blockState(id: id), "planned")
        XCTAssertNil(rig.queue.notice)

        // A full sync brings the server's row (still planned); the queued tick goes back on top.
        try SyncState.current(in: rig.context).marker = 0
        await rig.engine.syncNow()
        XCTAssertEqual(try rig.block(id)?.state, "done")

        rig.server.setFailActions(false)
        rig.clock.advance(5)
        await rig.engine.syncNow()
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertEqual(rig.server.blockState(id: id), "done")
    }

    // MARK: - Other optimistic changes

    func testSmallTaskDeadlineAndTimerActions() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()

        let taskId = UUID().uuidString.lowercased()
        try rig.queue.enqueue(.addSmallTask(id: taskId, title: "Water the plants", area: "Free time"))
        try rig.queue.enqueue(.tickSmallTask(taskId))
        try rig.queue.enqueue(.tickDeadline("module-a-cw1"))
        let timerId = UUID().uuidString.lowercased()
        try rig.queue.enqueue(.startTimer(id: timerId, minutes: 25))
        try rig.queue.enqueue(.extendTimer(id: timerId, minutes: 25))
        try rig.queue.enqueue(.stopTimer(id: timerId, outcome: "done"))

        let tasks = try rig.context.fetch(FetchDescriptor<SmallTask>())
        XCTAssertEqual(tasks.first { $0.id == taskId }?.state, "done")
        let deadlines = try rig.context.fetch(FetchDescriptor<Deadline>())
        XCTAssertEqual(deadlines.first { $0.key == "module-a-cw1" }?.ticked, true)

        await rig.engine.syncNow()
        XCTAssertEqual(try rig.queued().count, 0)
        XCTAssertNil(rig.engine.notice)
        XCTAssertEqual(rig.server.smallTaskState(id: taskId), "done")
        XCTAssertEqual(rig.server.deadlineTicked(key: "module-a-cw1"), true)
        XCTAssertEqual(rig.server.timerRow(id: timerId)?["state"] as? String, "done")
        XCTAssertEqual(rig.server.timerRow(id: timerId)?["extended_minutes"] as? Int, 25)

        let after = try rig.context.fetch(FetchDescriptor<SmallTask>())
        XCTAssertEqual(after.count, 3)
        XCTAssertEqual(after.first { $0.id == taskId }?.title, "Water the plants")
        let ticked = try rig.context.fetch(FetchDescriptor<Deadline>()).first { $0.key == "module-a-cw1" }
        XCTAssertEqual(ticked?.ticked, true)
    }

    func testDroppedDeadlineTickIsUndone() async throws {
        let rig = try Rig()
        rig.context.insert(Deadline(key: "invented-only-here", title: "Module C essay", due: "2027-01-29"))
        try rig.context.save()
        try rig.queue.enqueue(.tickDeadline("invented-only-here"))
        XCTAssertEqual(try rig.context.fetch(FetchDescriptor<Deadline>()).first?.ticked, true)

        try await rig.queue.flush()
        XCTAssertEqual(try rig.context.fetch(FetchDescriptor<Deadline>()).first?.ticked, false)
        XCTAssertEqual(rig.queue.notice, "A tick on 'Module C essay' didn't count: deadline not found")
    }

    func testReplanFromNowGivesNewBlocks() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let oldIds = Set(try rig.blocks().map(\.id))
        try rig.queue.enqueue(.replanFromNow(day: rig.server.todayKey))
        await rig.engine.syncNow()
        let newIds = Set(try rig.blocks().map(\.id))
        XCTAssertEqual(newIds.count, 7)
        XCTAssertTrue(newIds.isDisjoint(with: oldIds))
        XCTAssertEqual(newIds, Set(rig.server.todayBlockIds))
    }

    // MARK: - API client

    func testPairing() async throws {
        let server = FixtureServer()
        var token: String?
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })

        do {
            _ = try await api.pair(code: "00000000", deviceName: "Test phone")
            XCTFail("a wrong code must be refused")
        } catch {
            XCTAssertEqual(error as? APIError, .server(status: 403, message: "pairing refused"))
        }

        do {
            _ = try await api.sync(since: 0)
            XCTFail("sync without a token must be refused")
        } catch {
            XCTAssertEqual(error as? APIError, .unauthorised)
        }

        try await api.requestCode()
        let paired = try await api.pair(code: FixtureServer.pairingCode, deviceName: "Test phone")
        XCTAssertFalse(paired.deviceId.isEmpty)
        token = paired.token

        let response = try await api.sync(since: 0)
        XCTAssertEqual(response.full, true)
        XCTAssertEqual(response.changed?.blocks?.count, 7)
        XCTAssertEqual(response.changed?.smallTasks?.count, 2)
        XCTAssertEqual(response.deadlines?.count, 2)
        XCTAssertNotNil(response.serverTime)

        let again = try await api.sync(since: response.marker)
        XCTAssertEqual(again.full, false)
        XCTAssertNil(again.changed?.blocks)
        XCTAssertEqual(again.marker, response.marker)
    }

    func testOfflineIsItsOwnError() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        server.goOffline()
        do {
            _ = try await api.sync(since: 0)
            XCTFail("an offline request must throw")
        } catch {
            XCTAssertEqual(error as? APIError, .offline)
        }
    }

    func testUnauthorisedSyncAsksForPairingAndKeepsTheQueue() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { "not-a-token" })
        let engine = SyncEngine(container: container, api: api)
        try engine.queue.enqueue(.setSetting(key: "fixture_setting", value: "1"))

        await engine.syncNow()
        XCTAssertTrue(engine.needsPairing)
        XCTAssertFalse(engine.isOffline)
        let queued = try engine.queue.pending()
        XCTAssertEqual(queued.count, 1)
        XCTAssertEqual(queued.first?.attempts, 0)
        XCTAssertNil(queued.first?.nextTryAt)
    }

    func testSyncAnswerWithoutTheDeadlinesFeedStillDecodes() throws {
        // The real server's shape today: no `deadlines` key, ticks in `deadline_ticks`.
        let json = """
        {"since": 0, "marker": 12, "full": true, "server_time": "2027-01-12T08:00:00Z",
         "changed": {"blocks": [{"id": "b1", "plan_id": "p1", "day": "2027-01-12",
                                  "start_at": "2027-01-12T08:00:00Z", "end_at": "2027-01-12T09:30:00Z",
                                  "title": "Module A: read chapter 2", "kind": "study", "link_type": "none",
                                  "state": "planned", "first_step": "Open the book", "changed_at": "x",
                                  "board": "education", "lane": "DEMO0001 Module A"}],
                     "settings": [{"key": "wake_time", "value": 7, "changed_at": "x"}],
                     "deadline_ticks": [{"deadline_key": "module-a-cw1", "ticked_at": "2027-01-12T08:00:00Z"}],
                     "stuck": [{"id": 3, "what": "fixture"}]},
         "gone": {}, "lock": {"state": "normal"}}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(SyncResponse.self, from: Data(json.utf8))
        XCTAssertNil(response.deadlines)
        XCTAssertEqual(response.marker, 12)
        XCTAssertEqual(response.changed?.blocks?.first?.firstStep, "Open the book")
        XCTAssertEqual(response.changed?.blocks?.first?.board, "education")
        XCTAssertEqual(response.changed?.blocks?.first?.lane, "DEMO0001 Module A")
        XCTAssertEqual(response.changed?.settings?.first?.value?.text, "7")
        XCTAssertEqual(response.changed?.deadlineTicks?.first?.isTicked, true)

        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(Deadline(key: "module-a-cw1", title: "Module A coursework 1", due: "2027-01-29"))
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let engine = SyncEngine(container: container, api: api)
        try engine.apply(response)

        XCTAssertEqual(try context.fetch(FetchDescriptor<Block>()).first?.title, "Module A: read chapter 2")
        XCTAssertEqual(try context.fetch(FetchDescriptor<Setting>()).first?.value, "7")
        let deadline = try XCTUnwrap(try context.fetch(FetchDescriptor<Deadline>()).first)
        XCTAssertTrue(deadline.ticked, "a tick row moves a cached deadline")
        XCTAssertEqual(try SyncState.current(in: context).marker, 12)
    }

    func testPlannerDueListFillsDeadlines() throws {
        // The planner server (db mode, 17 Dec 2026) sends the Due list as `due`; a key it leaves out is gone.
        let json = """
        {"since": 0, "marker": 40, "full": true,
         "changed": {"deadline_ticks": []}, "gone": {},
         "due": [{"key": "dl-1", "title": "MECH0020 report", "due": "2027-01-14", "ticked": false},
                 {"key": "dl-2", "title": "COMP0035 quiz", "due": "2027-01-12", "ticked": true}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(SyncResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.deadlines?.count, 2)

        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(Deadline(key: "old-note-key", title: "From the old note", due: "2027-01-10"))
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let engine = SyncEngine(container: container, api: api)
        try engine.apply(response)

        let cached = try context.fetch(FetchDescriptor<Deadline>())
        XCTAssertEqual(Set(cached.map(\.key)), ["dl-1", "dl-2"])
        XCTAssertEqual(cached.first { $0.key == "dl-2" }?.ticked, true)
        XCTAssertEqual(cached.first { $0.key == "dl-1" }?.due, "2027-01-14")
    }

    func testABadDueRowKeepsTheSyncWorking() throws {
        let json = """
        {"marker": 41, "full": false, "changed": {}, "gone": {},
         "due": [{"key": "dl-1", "title": "No day", "due": null, "ticked": false}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(SyncResponse.self, from: Data(json.utf8))
        XCTAssertNil(response.deadlines)
        XCTAssertEqual(response.marker, 41)
    }

    private func answer(_ json: String) throws -> SyncResponse {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(SyncResponse.self, from: Data(json.utf8))
    }

    private func rows(marker: Int, blockTitle: String, taskState: String = "open") -> String {
        """
        {"marker": \(marker), "full": false, "gone": {}, "settings": {"night_lock": "off"},
         "changed": {
           "blocks": [{"id": "b1", "plan_id": "p1", "day": "2027-01-12", "start_at": "2027-01-12T08:00:00Z",
                       "end_at": "2027-01-12T09:30:00Z", "title": "\(blockTitle)", "kind": "study",
                       "link_type": "none", "state": "planned", "changed_at": "x"}],
           "small_tasks": [{"id": "t1", "title": "Post a parcel", "area": "Free time", "created_day": "2027-01-11",
                            "state": "\(taskState)", "carried_days": 1, "changed_at": "x"}],
           "settings": [{"key": "wake_time", "value": 7, "changed_at": "x"}]}}
        """
    }

    /// An answer that repeats what the phone holds writes no row again, so no list redraws and
    /// only the sync marker is saved.
    func testARepeatedAnswerWritesNoRowAgain() throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let engine = SyncEngine(container: container, api: api)
        try engine.apply(answer(rows(marker: 1, blockTitle: "Read")))

        var written: [String] = []
        let watch = NotificationCenter.default.addObserver(forName: ModelContext.willSave, object: context, queue: nil) { _ in
            MainActor.assumeIsolated {
                written += context.changedModelsArray.map { String(describing: type(of: $0)) }
            }
        }
        defer { NotificationCenter.default.removeObserver(watch) }
        try engine.apply(answer(rows(marker: 2, blockTitle: "Read")))
        XCTAssertEqual(written.filter { $0 != "SyncState" }, [])
        XCTAssertEqual(try SyncState.current(in: context).marker, 2)
    }

    /// Time given to the timer on the laptop comes in its own table.
    func testTheTimersOfASyncAreHandedOn() throws {
        let server = FixtureServer()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let engine = SyncEngine(container: try makeContainer(inMemory: true), api: api)
        var seen: [TimerRow] = []
        engine.onTimers = { seen += $0 }
        let row = #"{"id": "t1", "block_id": null, "started_at": "x", "ended_at": null, "extended_minutes": 15, "state": "running"}"#
        try engine.apply(answer(#"{"marker": 1, "full": false, "changed": {"timer_sessions": [\#(row)]}, "gone": {}}"#))
        try engine.apply(answer(#"{"marker": 2, "full": false, "changed": {}, "gone": {}}"#))
        XCTAssertEqual(seen.map(\.id), ["t1"])
        XCTAssertEqual(seen.first?.extendedMinutes, 15)
        XCTAssertNil(seen.first?.endedAt)
    }

    /// A server that names the timer itself: that is the truth, and its sessions are not handed on.
    func testTheTimerTheServerNamesIsKept() throws {
        let server = FixtureServer()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let engine = SyncEngine(container: try makeContainer(inMemory: true), api: api)
        var handedOn = 0
        engine.onTimers = { handedOn += $0.count }
        let timer = #"{"id": "t1", "block_id": "b1", "state": "paused", "counts_from": "2027-01-12T08:00:00.000Z", "ends_at": "2027-01-12T09:30:00.000Z", "paused_at": "2027-01-12T08:20:00.000Z"}"#
        let sessions = #""changed": {"timer_sessions": [{"id": "t1", "extended_minutes": 15}]}, "gone": {}"#
        try engine.apply(answer(#"{"marker": 1, "full": false, "can": ["timer"], "timer": \#(timer), \#(sessions)}"#))
        XCTAssertEqual(engine.serverTimer, ServerTimer(id: "t1", blockId: "b1", state: "paused", countsFrom: "2027-01-12T08:00:00.000Z",
                                                       endsAt: "2027-01-12T09:30:00.000Z", pausedAt: "2027-01-12T08:20:00.000Z"))
        try engine.apply(answer(#"{"marker": 2, "full": false, "can": ["timer"], "timer": null, \#(sessions)}"#))
        XCTAssertNil(engine.serverTimer)
        XCTAssertEqual(handedOn, 0)
        // An older server: its sessions as before.
        try engine.apply(answer(#"{"marker": 3, "full": false, "can": [], \#(sessions)}"#))
        XCTAssertEqual(handedOn, 1)
    }

    /// A second device plays the laptop: the look at the timer syncs once for each change, and else not at all.
    func testTheLookAtTheTimerSyncsOnlyWhenItChanged() async throws {
        let phone = try Rig(server: FixtureServer(supportsTimer: true))
        let laptop = try Rig(server: phone.server)
        await laptop.engine.syncNow()
        await phone.engine.syncNow()
        let block = try XCTUnwrap(laptop.block(titled: "Module A: read chapter 2"))
        XCTAssertNil(phone.engine.serverTimer)

        func look() async -> Int {
            let before = phone.server.syncRequestCount
            let answered = await phone.engine.checkTimer()
            XCTAssertTrue(answered)
            return phone.server.syncRequestCount - before
        }
        let quiet = await look()
        XCTAssertEqual(quiet, 0)

        try laptop.queue.enqueue(.startBlock(block.id))
        try laptop.queue.enqueue(.startTimer(id: "lap", blockId: block.id, minutes: 90))
        await laptop.engine.syncNow(force: true)
        let begun = await look()
        XCTAssertEqual(begun, 1)
        XCTAssertEqual(phone.engine.serverTimer?.id, "lap")
        XCTAssertEqual(phone.engine.serverTimer?.state, "running")
        let same = await look()
        XCTAssertEqual(same, 0)

        try laptop.queue.enqueue(.stopTimer(id: "lap", outcome: "stopped"))
        await laptop.engine.syncNow(force: true)
        let paused = await look()
        XCTAssertEqual(paused, 1)
        XCTAssertEqual(phone.engine.serverTimer?.state, "paused")

        phone.server.goOffline()
        let answered = await phone.engine.checkTimer()
        XCTAssertFalse(answered)
    }

    /// The fixture's laptop, one press a request: it starts, pauses and ends its timer.
    func testTheFixtureLaptopPlaysItsTimer() async throws {
        let clock = TestClock()
        let server = FixtureServer(laptopTimer: true, now: { clock.now })
        let rig = try Rig(server: server)
        await rig.engine.syncNow()
        XCTAssertNil(rig.engine.serverTimer)
        var states: [String?] = []
        for wait in [7.0, 19.0, 20.0] {
            clock.advance(wait)
            await rig.engine.checkTimer()
            states.append(rig.engine.serverTimer?.state)
        }
        XCTAssertEqual(states, ["running", "paused", nil])
        XCTAssertEqual(try rig.block(titled: "Module A: read chapter 2")?.state, Block.stateDone)
    }

    func testAnOlderServerIsNeverAskedForTheTimer() async throws {
        let rig = try Rig()
        await rig.engine.syncNow()
        let answered = await rig.engine.checkTimer()
        XCTAssertTrue(answered)
        XCTAssertEqual(rig.server.timerRequestCount, 0)
        XCTAssertFalse(rig.engine.can.contains("timer"))
    }

    /// The other side: a changed row, a row gone and a full answer all still arrive.
    func testChangedAndGoneRowsStillArrive() throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let engine = SyncEngine(container: container, api: api)
        try engine.apply(answer(rows(marker: 1, blockTitle: "Read")))
        try engine.apply(answer(rows(marker: 2, blockTitle: "Write", taskState: "done")))
        XCTAssertEqual(try context.fetch(FetchDescriptor<Block>()).map(\.title), ["Write"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<SmallTask>()).map(\.state), ["done"])

        // Nothing for any table: everything stays.
        try engine.apply(answer(#"{"marker": 3, "full": false, "changed": {}, "gone": {}}"#))
        XCTAssertEqual(try context.fetch(FetchDescriptor<Block>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Setting>()).count, 2)

        // Only ids that went.
        try engine.apply(answer(#"{"marker": 4, "full": false, "changed": {}, "gone": {"blocks": ["b1"]}}"#))
        XCTAssertEqual(try context.fetch(FetchDescriptor<Block>()).count, 0)
        XCTAssertEqual(try context.fetch(FetchDescriptor<SmallTask>()).count, 1)

        // A full answer that names nothing empties the tables.
        try engine.apply(answer(#"{"marker": 5, "full": true, "changed": {}, "gone": {}}"#))
        XCTAssertEqual(try context.fetch(FetchDescriptor<SmallTask>()).count, 0)
    }
}
