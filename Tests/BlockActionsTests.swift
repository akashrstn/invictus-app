import XCTest
import SwiftData
@testable import Invictus

/// Each tap on a block queues exactly one action of the right type and data, with the
/// optimistic change in the cache. Nothing is sent here: the queue is never flushed.
@MainActor
final class BlockActionsTests: XCTestCase {
    private let day = "2027-01-12"
    private let blockId = "0b7e2a10-1c4d-4e8f-9a01-000000000002"

    private struct Bench {
        let server: FixtureServer
        let container: ModelContainer
        let queue: ActionQueue
        let actions: BlockActions
        let counter: Counter

        @MainActor var context: ModelContext { container.mainContext }
    }

    private final class Counter {
        var value = 0
    }

    private func makeBench(state: String = Block.statePlanned) throws -> Bench {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        container.mainContext.insert(Block(id: blockId, day: day, startAt: "2027-01-12T08:00:00Z",
                                           endAt: "2027-01-12T09:30:00Z", title: "Module A: read chapter 2",
                                           kind: "study", state: state))
        try container.mainContext.save()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let queue = ActionQueue(context: container.mainContext, api: api)
        let counter = Counter()
        let actions = BlockActions(queue: queue, afterQueue: { counter.value += 1 })
        return Bench(server: server, container: container, queue: queue, actions: actions, counter: counter)
    }

    private func blockState(_ bench: Bench) throws -> String? {
        try bench.context.fetch(FetchDescriptor<Block>()).first { $0.id == blockId }?.state
    }

    /// The one queued action: its type and its data.
    private func onlyQueued(_ bench: Bench, file: StaticString = #filePath, line: UInt = #line) throws -> (String, [String: Any]) {
        let pending = try bench.queue.pending()
        XCTAssertEqual(pending.count, 1, "exactly one action", file: file, line: line)
        let action = try XCTUnwrap(pending.first, file: file, line: line)
        return (action.type, action.dataObject)
    }

    func testDoneQueuesTickBlock() throws {
        let bench = try makeBench()
        bench.actions.done(blockId)
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "tick_block")
        XCTAssertEqual(data as NSDictionary, ["block_id": blockId] as NSDictionary)
        XCTAssertEqual(try blockState(bench), "done")
        XCTAssertEqual(bench.counter.value, 1)
    }

    func testNotDoneQueuesUntickBlock() throws {
        let bench = try makeBench(state: Block.stateDone)
        bench.actions.notDone(blockId)
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "untick_block")
        XCTAssertEqual(data as NSDictionary, ["block_id": blockId] as NSDictionary)
        XCTAssertEqual(try blockState(bench), "planned")
    }

    func testNotNeededQueuesNotNeededBlock() throws {
        let bench = try makeBench()
        bench.actions.notNeeded(blockId)
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "not_needed_block")
        XCTAssertEqual(data as NSDictionary, ["block_id": blockId] as NSDictionary)
        XCTAssertEqual(try blockState(bench), "not_needed")
    }

    func testStartQueuesStartBlock() throws {
        let bench = try makeBench()
        bench.actions.start(blockId)
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "start_block")
        XCTAssertEqual(data as NSDictionary, ["block_id": blockId] as NSDictionary)
        XCTAssertEqual(try blockState(bench), "started")
    }

    func testReplanFromNowQueuesTheDayAndLeavesTheBlocksToTheServer() throws {
        let bench = try makeBench()
        bench.actions.replanFromNow(day: day)
        let (type, data) = try onlyQueued(bench)
        XCTAssertEqual(type, "replan_from_now")
        XCTAssertEqual(data as NSDictionary, ["day": day] as NSDictionary)
        XCTAssertEqual(try bench.queue.pending().first?.targetKind, QueuedAction.targetNone)
        // The server moves the unstarted blocks; the phone changes nothing until the next sync.
        XCTAssertEqual(try blockState(bench), "planned")
        XCTAssertEqual(bench.counter.value, 1)
    }

    func testToggleDoneTicksAPlannedBlockAndUnticksADoneOne() throws {
        let planned = try makeBench()
        let block = try XCTUnwrap(try planned.context.fetch(FetchDescriptor<Block>()).first)
        planned.actions.toggleDone(block)
        XCTAssertEqual(try onlyQueued(planned).0, "tick_block")

        let done = try makeBench(state: Block.stateDone)
        let doneBlock = try XCTUnwrap(try done.context.fetch(FetchDescriptor<Block>()).first)
        done.actions.toggleDone(doneBlock)
        XCTAssertEqual(try onlyQueued(done).0, "untick_block")
    }

    func testIntentsMapToDrafts() {
        XCTAssertEqual(BlockIntent.done("b").draft.type, "tick_block")
        XCTAssertEqual(BlockIntent.notDone("b").draft.type, "untick_block")
        XCTAssertEqual(BlockIntent.notNeeded("b").draft.type, "not_needed_block")
        XCTAssertEqual(BlockIntent.start("b").draft.type, "start_block")
        XCTAssertEqual(BlockIntent.replanFromNow(day: day).draft.type, "replan_from_now")
        XCTAssertEqual(BlockIntent.start("b").draft.data["block_id"] as? String, "b")
        XCTAssertEqual(BlockIntent.replanFromNow(day: day).draft.data["day"] as? String, day)
    }

    // MARK: - -fixtureOffline

    func testFixtureOfflineLaunchArgument() {
        let plain = LaunchOptions(arguments: ["Invictus", "-fixtureServer"], environment: [:])
        XCTAssertFalse(plain.fixtureOffline)
        let offline = LaunchOptions(arguments: ["Invictus", "-fixtureServer", "-fixtureOffline"], environment: [:])
        XCTAssertTrue(offline.fixtureOffline)
    }

    func testFixtureServerGoesOfflineAfterTheFirstSync() async throws {
        let server = FixtureServer()
        server.goOfflineAfterFirstSync()
        let container = try makeContainer(inMemory: true)
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: container, api: api)

        await engine.syncNow()
        XCTAssertFalse(engine.isOffline)
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<Block>()).count, 7)

        // A tick now stays queued and shows as done.
        let id = try XCTUnwrap(server.blockId(titled: "Module A: read chapter 2"))
        BlockActions(queue: engine.queue).done(id)
        await engine.syncNow()
        XCTAssertTrue(engine.isOffline)
        XCTAssertEqual(try engine.queue.pending().count, 1)
        XCTAssertEqual(server.blockState(id: id), "planned")
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<Block>()).first { $0.id == id }?.state, "done")
    }
}
