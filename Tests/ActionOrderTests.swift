import XCTest
import SwiftData
@testable import Invictus

// What reaches the server in which order, and what the phone shows after a refusal. The fixture
// server answers all actions alike, so these put a thin layer in front of it that can answer
// `error` or `dropped` for one type of action, or fail a whole request.

private final class ScriptedServer {
    let fixture = FixtureServer()
    /// Types answered `error`, and types refused, without reaching the fixture server.
    var errorTypes = Set<String>()
    var refusedTypes = Set<String>()
    /// The first answer was lost: a refusal comes back as a duplicate with its reason.
    var refusesAsDuplicate = false
    /// What a duplicate's `first` field says; nil as an older server, which has none.
    var first: String?
    /// The data of each action that got through, and the `since` of each sync, in order.
    private(set) var sent: [[String: Any]] = []
    private(set) var sinces: [String] = []
    /// The `db` of each sync, nil when it carried none.
    private(set) var databases: [String?] = []
    /// A sync answers with this status and body instead.
    var syncAnswer: (status: Int, body: String)?
    /// Every request fails, as with no signal.
    var failsRequests = false
    /// The action types of each request, in order.
    private(set) var batches: [[String]] = []

    func answer(_ request: URLRequest, body: Data) -> FixtureServer.Answer {
        if failsRequests { return .failure(URLError(.notConnectedToInternet)) }
        let path = request.url?.path ?? ""
        if path == "/app/v1/sync" {
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
            sinces.append(query?.first { $0.name == "since" }?.value ?? "")
            databases.append(query?.first { $0.name == "db" }?.value)
        }
        if path == "/app/v1/sync", let syncAnswer {
            return .response(status: syncAnswer.status, body: Data(syncAnswer.body.utf8))
        }
        guard path == "/app/v1/actions" else { return fixture.handle(request, body: body) }
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        let actions = json["actions"] as? [[String: Any]] ?? []
        batches.append(actions.map { $0["type"] as? String ?? "" })
        var results: [[String: Any]] = []
        for action in actions {
            let type = action["type"] as? String ?? ""
            let id = action["id"] as? String ?? ""
            if errorTypes.contains(type) {
                results.append(["id": id, "result": "error", "reason": "internal error"])
            } else if refusedTypes.contains(type) {
                var result: [String: Any] = ["id": id, "result": refusesAsDuplicate ? "duplicate" : "dropped"]
                if let first { result["first"] = first } else { result["reason"] = "no" }
                results.append(result)
            } else {
                sent.append(action["data"] as? [String: Any] ?? [:])
                results += pass(action, request: request)
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: ["results": results])) ?? Data()
        return .response(status: 200, body: data)
    }

    private func pass(_ action: [String: Any], request: URLRequest) -> [[String: Any]] {
        let body = (try? JSONSerialization.data(withJSONObject: ["actions": [action]])) ?? Data()
        guard case .response(_, let data) = fixture.handle(request, body: body),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        return json["results"] as? [[String: Any]] ?? []
    }
}

private final class ScriptedProtocol: URLProtocol {
    static var server: ScriptedServer?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let server = ScriptedProtocol.server else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch server.answer(request, body: ScriptedProtocol.body(of: request)) {
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .response(let status, let body):
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                                 headerFields: ["Content-Type": "application/json"]) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// A session hands the body to a URLProtocol as a stream, not as `httpBody`.
    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data
    }
}

private final class OrderClock {
    var now = Date()
}

@MainActor
final class ActionOrderTests: XCTestCase {
    private var server = ScriptedServer()
    private let clock = OrderClock()

    override func tearDown() async throws {
        ScriptedProtocol.server = nil
    }

    private func makeEngine(in container: ModelContainer? = nil) throws -> SyncEngine {
        server = ScriptedServer()
        ScriptedProtocol.server = server
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScriptedProtocol.self]
        let token = server.fixture.issueToken()
        let api = APIClient(baseURL: server.fixture.baseURL, session: URLSession(configuration: configuration),
                            token: { token })
        let clock = self.clock
        let store = try container ?? makeContainer(inMemory: true)
        return SyncEngine(container: store, api: api, now: { clock.now })
    }

    private func block(_ id: String, _ context: ModelContext) throws -> Block {
        try XCTUnwrap(try context.fetch(FetchDescriptor<Block>()).first { $0.id == id })
    }

    // MARK: - P1: order

    func testTheUndoOfNotNeededSendsTheTimerWithItsBlock() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        try engine.queue.enqueue(.startTimer(id: "t1", blockId: "b1"))
        try engine.queue.enqueue(.startBlock("b1"))
        try engine.queue.enqueue(.startTimer(id: "t2", blockId: "b2"))
        try engine.queue.enqueue(.startBlock("b1"))
        try await engine.queue.flush()
        XCTAssertEqual(server.batches.first, ["start_timer", "start_block", "start_timer"], "another block's start waits")
    }

    func testALaterActionWaitsWhenTheEarlierOneInTheSameFlushErrors() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        try engine.queue.enqueue(.startTimer(id: "t1", minutes: 25))
        try engine.queue.enqueue(.stopTimer(id: "t1", outcome: "done"))
        try engine.queue.enqueue(.setSetting(key: "offset", value: "1"))
        server.errorTypes = ["start_timer"]

        try await engine.queue.flush()
        XCTAssertEqual(server.batches, [["start_timer", "set_setting"]], "the stop waits, the setting does not")
        XCTAssertEqual(try engine.queue.pending().map(\.type), ["start_timer", "stop_timer"])

        // Forced, or with the earlier one in its backoff: still behind it.
        try await engine.queue.flush(force: true)
        try await engine.queue.flush()
        XCTAssertEqual(server.batches.count, 2)
        XCTAssertEqual(server.batches.last, ["start_timer"])

        server.errorTypes = []
        try await engine.queue.flush(force: true)
        XCTAssertEqual(Array(server.batches.suffix(2)), [["start_timer"], ["stop_timer"]])
        XCTAssertEqual(server.fixture.timerRow(id: "t1")?["state"] as? String, "done")
        XCTAssertNil(engine.notice, "nothing was lost")
    }

    func testAGymSetWaitsForItsSessionAndTheInboxForItsPicks() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        try engine.queue.enqueue(.startGymSession(id: "s1", split: "Pull"))
        try engine.queue.enqueue(.logSet(id: "set1", sessionId: "s1", exercise: "Cable row", setNo: 1, reps: 8,
                                         weight: 50, targetReps: nil, targetWeight: nil))
        try engine.queue.enqueue(.addPick(id: "p1", day: "2027-01-13", type: "wish", text: "A long walk"))
        try engine.queue.enqueue(.sendInbox(day: "2027-01-13"))
        server.errorTypes = ["start_gym_session", "add_pick"]
        try await engine.queue.flush()
        XCTAssertEqual(server.batches, [["start_gym_session", "add_pick"]])
        XCTAssertEqual(try engine.queue.pending().count, 4)
    }

    /// One set the server has trouble with holds back only itself, a correction of it, and the end.
    func testSetsOfASessionDoNotWaitForEachOther() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        func log(_ id: String, _ exercise: String, _ number: Int) throws -> QueuedAction {
            try engine.queue.enqueue(.logSet(id: id, sessionId: "s1", exercise: exercise, setNo: number, reps: 8,
                                             weight: 50, targetReps: nil, targetWeight: nil))
        }
        let start = try engine.queue.enqueue(.startGymSession(id: "s1", split: "Pull"))
        let one = try log("a", "Cable row", 1)
        let again = try log("b", "Cable row", 1)
        _ = try log("c", "Cable row", 2)
        let end = try engine.queue.enqueue(.endGymSession(sessionId: "s1"))
        XCTAssertLessThan(start.atISO, one.atISO)
        XCTAssertLessThan(one.atISO, again.atISO)
        XCTAssertLessThan(again.atISO, end.atISO)

        server.errorTypes = ["log_set"]
        try await engine.queue.flush()
        XCTAssertEqual(server.batches, [["start_gym_session"], ["log_set", "log_set"]], "sets 1 and 2 together")
        XCTAssertEqual(try engine.queue.pending().map(\.type), ["log_set", "log_set", "log_set", "end_gym_session"])

        server.errorTypes = []
        try await engine.queue.flush(force: true)
        XCTAssertEqual(Array(server.batches.suffix(3)), [["log_set", "log_set"], ["log_set"], ["end_gym_session"]])
        XCTAssertEqual(try engine.queue.pending().count, 0)
    }

    func testOnlyTheNewestReadingPositionIsSentWithTheFurthest() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        try engine.queue.enqueue(.readProgress(path: "a.md", fraction: 0.7))
        try engine.queue.enqueue(.readProgress(path: "b.md", fraction: 0.2))
        let newest = try engine.queue.enqueue(.readProgress(path: "a.md", fraction: 0.4)).id
        server.errorTypes = ["read_progress"]
        try await engine.queue.flush()
        XCTAssertEqual(server.batches, [["read_progress", "read_progress"]])
        XCTAssertEqual(engine.queue.pendingCount, 2)
        XCTAssertEqual(try engine.queue.pending().last?.id, newest)

        server.errorTypes = []
        try await engine.queue.flush(force: true)
        XCTAssertEqual(server.sent.map { $0["path"] as? String }, ["b.md", "a.md"])
        XCTAssertEqual(server.sent.map { $0["fraction"] as? Double }, [0.2, 0.7])
    }

    /// Ten `error` answers in a row: the inbox no longer waits for that pick, he is told once, and what
    /// is about the same thing still waits.
    func testAnActionTheServerCannotTakeDoesNotHoldTheRestForEver() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        try engine.queue.enqueue(.addPick(id: "p1", day: "2027-01-13", type: "wish", text: "A long walk"))
        try engine.queue.enqueue(.removePick("p1"))
        try engine.queue.enqueue(.sendInbox(day: "2027-01-13"))
        server.errorTypes = ["add_pick"]
        for _ in 1..<ActionQueue.stuckAfter { try await engine.queue.flush(force: true) }
        XCTAssertEqual(try engine.queue.pending().map(\.type), ["add_pick", "remove_pick", "send_inbox"])
        XCTAssertNil(engine.notice)

        try await engine.queue.flush(force: true)
        XCTAssertEqual(engine.notice, "A pick 'A long walk' hasn't been saved yet: the server has a problem with it. "
                       + "The phone keeps trying.")
        XCTAssertEqual(try engine.queue.pending().map(\.type), ["add_pick", "remove_pick"], "the inbox went")

        engine.notice = nil
        try await engine.queue.flush(force: true)
        XCTAssertNil(engine.notice, "said once")
        XCTAssertEqual(server.batches.last, ["add_pick"], "still tried")
    }

    /// No signal is not the server's word on an action.
    func testFailedRequestsDoNotCountAsAnswers() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        try engine.queue.enqueue(.setSetting(key: "offset", value: "1"))
        server.failsRequests = true
        for _ in 0...ActionQueue.stuckAfter { try? await engine.queue.flush(force: true) }
        XCTAssertNil(try engine.queue.pending().first?.errorAnswers)
        XCTAssertNil(engine.notice)
    }

    func testDependencyKeys() {
        let start = ActionQueue.dependencyKeys(type: "start_timer", data: ["id": "t1", "block_id": "b1"])
        let stop = ActionQueue.dependencyKeys(type: "stop_timer", data: ["timer_id": "t1"])
        let tick = ActionQueue.dependencyKeys(type: "tick_block", data: ["block_id": "b1"])
        XCTAssertFalse(start.isDisjoint(with: stop))
        XCTAssertFalse(start.isDisjoint(with: tick))
        XCTAssertTrue(stop.isDisjoint(with: tick))
        let moves: [[String: Any]] = [["block_id": "b1", "choice": "later"]]
        let replan = ActionQueue.dependencyKeys(type: "replan_blocks", data: ["day": "2027-01-12", "moves": moves])
        XCTAssertFalse(replan.isDisjoint(with: tick))
    }

    func testValuesForTheSameSettingArriveInOrder() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        for number in 0..<6 {
            try engine.queue.enqueue(.setSetting(key: "offset", value: String(number)))
        }
        try await engine.queue.flush()
        XCTAssertEqual(server.batches.count, 6)
        XCTAssertEqual(server.fixture.settingValue(key: "offset"), "5")
    }

    /// Pushing blocks along sends the last one first, so each lands on free time. When one of them has
    /// to wait (here for the untick of its own block), the ones behind it wait too.
    func testMovesKeepTheirOrderAcrossBlocks() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        let last = try XCTUnwrap(server.fixture.blockId(titled: "Free evening"))
        let before = try XCTUnwrap(server.fixture.blockId(titled: "Gym: upper body"))
        let start = clock.now.addingTimeInterval(3600)
        server.errorTypes = ["move_block"]
        try engine.queue.enqueue(.untickBlock(last))
        try engine.queue.enqueue(.moveBlock(last, start: start, end: start.addingTimeInterval(1800)))
        try engine.queue.enqueue(.moveBlock(before, start: start, end: start.addingTimeInterval(1800)))
        try await engine.queue.flush()
        XCTAssertEqual(server.batches, [["untick_block"], ["move_block", "move_block"]])
    }

    func testWhatIsPlacedSharesItsBlockWithLaterActions() {
        let items: [[String: Any]] = [["chunk": "c1", "block_id": "b1"]]
        let place = ActionQueue.dependencyKeys(type: "place_chunks", data: ["day": "2027-01-12", "items": items])
        let tick = ActionQueue.dependencyKeys(type: "tick_block", data: ["block_id": "b1"])
        XCTAssertFalse(place.isDisjoint(with: tick))
    }

    // MARK: - P2: the time each action carries

    func testActionsInTheSameMomentCarryRisingTimes() throws {
        let engine = try makeEngine()
        let first = try engine.queue.enqueue(.tickBlock("b1"))
        let second = try engine.queue.enqueue(.untickBlock("b1"))
        XCTAssertLessThan(first.atISO, second.atISO)
        XCTAssertEqual(first.atISO.count, "2027-01-12T08:00:00.000Z".count)

        // The clock put back an hour: the order still holds. Moved on: the real time again.
        clock.now = clock.now.addingTimeInterval(-3600)
        let third = try engine.queue.enqueue(.tickBlock("b1"))
        XCTAssertLessThan(second.atISO, third.atISO)
        clock.now = clock.now.addingTimeInterval(7200)
        let fourth = try engine.queue.enqueue(.untickBlock("b1"))
        let read = try XCTUnwrap(ISOTime.parse(fourth.atISO))
        XCTAssertEqual(read.timeIntervalSince(clock.now), 0, accuracy: 0.002)
    }

    /// The tick was sent before the app was closed and the clock put back: its undo is still the later one.
    func testTheOrderOfTimesHoldsAcrossLaunches() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        let tick = try engine.queue.enqueue(.tickBlock("b1")).atISO
        try await engine.queue.flush()
        XCTAssertEqual(try engine.queue.pending().count, 0)

        clock.now = clock.now.addingTimeInterval(-3600)
        let relaunched = try makeEngine(in: container)
        XCTAssertLessThan(tick, try relaunched.queue.enqueue(.untickBlock("b1")).atISO)
    }

    /// The clock was an hour fast. Only the block it touched stays ahead: a replan of another one with a
    /// time ahead would be refused as "slot in the past".
    func testOnlyTheSameThingIsPushedForward() throws {
        let engine = try makeEngine()
        let ahead = try engine.queue.enqueue(.tickBlock("b1"))
        clock.now = clock.now.addingTimeInterval(-3600)
        let other = try engine.queue.enqueue(.startBlock("b2"))
        let read = try XCTUnwrap(ISOTime.parse(other.atISO))
        XCTAssertEqual(read.timeIntervalSince(clock.now), 0, accuracy: 0.002)
        let undo = try engine.queue.enqueue(.untickBlock("b1"))
        XCTAssertLessThan(ahead.atISO, undo.atISO)

        // More than a day ahead is a wrong clock, not a later action.
        clock.now = clock.now.addingTimeInterval(-3 * 86_400)
        let real = try engine.queue.enqueue(.tickBlock("b1"))
        XCTAssertLessThan(real.atISO, ahead.atISO)
    }

    // MARK: - P3: a refusal puts back the server's value

    func testARefusalAfterSyncsWhileQueuedPutsBackTheTrueState() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        await engine.syncNow()
        let id = try XCTUnwrap(server.fixture.blockId(titled: "Module A: read chapter 2"))
        try engine.queue.enqueue(.tickBlock(id))
        server.errorTypes = ["tick_block"]
        // Syncs that leave the block out, then a full one that brings it.
        await engine.syncNow()
        await engine.syncNow(force: true)
        await engine.syncNow(force: true, full: true)
        XCTAssertEqual(try block(id, container.mainContext).state, "done", "still queued, still shown")

        server.errorTypes = []
        server.refusedTypes = ["tick_block"]
        server.syncAnswer = (status: 500, body: "{}")
        await engine.syncNow(force: true)
        XCTAssertEqual(try block(id, container.mainContext).state, "planned")
        XCTAssertEqual(try engine.queue.pending().count, 0)
    }

    func testARefusalWhoseFirstAnswerWasLostIsStillUndone() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        await engine.syncNow()
        let id = try XCTUnwrap(server.fixture.blockId(titled: "Module A: read chapter 2"))
        try engine.queue.enqueue(.tickBlock(id))
        server.refusedTypes = ["tick_block"]
        server.refusesAsDuplicate = true
        try await engine.queue.flush()
        XCTAssertEqual(try block(id, container.mainContext).state, "planned")
        XCTAssertNotNil(engine.notice)
    }

    /// The server found no room: the copy the phone showed on the next day goes with the move.
    func testARefusedCarryOverTakesItsCopyWithIt() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        await engine.syncNow()
        let id = try XCTUnwrap(server.fixture.blockId(titled: "Module A: read chapter 2"))
        let day = DayKey.key(DayKey.key(for: clock.now), addingDays: 1)
        let start = try XCTUnwrap(DayKey.date(day: day, hour: 20, minute: 0))
        let shown: DayMoves.Span = (start: start, end: start.addingTimeInterval(1800))
        try engine.queue.enqueue(.missedTomorrow(id, newBlockId: "b-next", shown: shown))
        // A sync that leaves it queued keeps the copy, a full one too.
        server.errorTypes = ["missed_tomorrow"]
        await engine.syncNow(force: true, full: true)
        XCTAssertEqual(try block("b-next", container.mainContext).day, day)
        XCTAssertEqual(try block(id, container.mainContext).state, "not_needed")

        server.errorTypes = []
        server.refusedTypes = ["missed_tomorrow"]
        await engine.syncNow(force: true)
        XCTAssertEqual(try block(id, container.mainContext).state, "planned")
        let blocks = try container.mainContext.fetch(FetchDescriptor<Block>())
        XCTAssertFalse(blocks.contains { $0.id == "b-next" })
    }

    /// The server says what a duplicate was the first time, with or without a reason.
    func testADuplicatesFirstAnswerIsFollowed() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        await engine.syncNow()
        let id = try XCTUnwrap(server.fixture.blockId(titled: "Module A: read chapter 2"))
        server.refusedTypes = ["tick_block"]
        server.refusesAsDuplicate = true
        server.first = "applied"
        try engine.queue.enqueue(.tickBlock(id))
        try await engine.queue.flush()
        XCTAssertEqual(try block(id, container.mainContext).state, "done")
        XCTAssertNil(engine.notice)
        XCTAssertGreaterThan(try SyncState.current(in: container.mainContext).marker, 0, "nothing is in doubt")

        server.refusedTypes = ["untick_block"]
        server.first = "dropped"
        try engine.queue.enqueue(.untickBlock(id))
        try await engine.queue.flush()
        XCTAssertEqual(try block(id, container.mainContext).state, "done", "the untick was refused")
        XCTAssertNotNil(engine.notice)
    }

    /// The first answer to a late wake was lost: what it sent on is still said. Other answers are not news twice.
    func testALateAnswerToTheDaysTimesStillCounts() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        var heard: [String] = []
        engine.queue.onApplied = { action, _ in heard.append(action.type) }
        server.refusedTypes = ["set_day_times", "start_timer", "tick_small_task"]
        server.refusesAsDuplicate = true
        server.first = "applied"
        try engine.queue.enqueue(.setDayTimes([.wake: "10:00"], day: server.fixture.todayKey))
        try engine.queue.enqueue(.startTimer(id: "t1", minutes: 25))
        try engine.queue.enqueue(.tickSmallTask("small"))
        try await engine.queue.flush()
        XCTAssertEqual(heard, ["set_day_times", "start_timer"])
        XCTAssertNil(engine.notice)

        server.first = "dropped"
        try engine.queue.enqueue(.startTimer(id: "t2", minutes: 25))
        try await engine.queue.flush()
        XCTAssertEqual(heard.count, 2, "a refusal is none")
        XCTAssertNotNil(engine.notice)
    }

    /// An answer that cannot be saved changes nothing: the queued tick still shows.
    func testAFailedSaveLeavesTheQueuedChangesOnShow() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        await engine.syncNow()
        let id = try XCTUnwrap(server.fixture.blockId(titled: "Module A: read chapter 2"))
        try engine.queue.enqueue(.tickBlock(id))
        server.errorTypes = ["tick_block"]
        engine.beforeSave = { throw URLError(.cannotWriteToFile) }
        await engine.syncNow()
        XCTAssertTrue(engine.syncFailed)
        XCTAssertEqual(try block(id, container.mainContext).state, "done")

        engine.beforeSave = nil
        await engine.syncNow()
        XCTAssertFalse(engine.syncFailed)
        XCTAssertEqual(try block(id, container.mainContext).state, "done")
    }

    /// An older version may have left wrong undo values in the queue: once, the next sync brings all.
    func testTheFirstLaunchWithActionsWaitingAsksForEverything() async throws {
        let container = try makeContainer(inMemory: true)
        let old = try makeEngine(in: container)
        await old.syncNow()
        try old.queue.enqueue(.setSetting(key: "offset", value: "1"))
        try SyncState.current(in: container.mainContext).actionTimesJSON = nil
        try container.mainContext.save()

        let first = try makeEngine(in: container)
        server.errorTypes = ["set_setting"]
        await first.syncNow()
        XCTAssertEqual(server.sinces.first, "0")

        let second = try makeEngine(in: container)
        server.errorTypes = ["set_setting"]
        XCTAssertEqual(try second.queue.pending().count, 1)
        await second.syncNow()
        XCTAssertNotEqual(server.sinces.first, "0", "only once")
    }

    /// The server tells from the id that its data was restored from a backup, and sends everything.
    func testTheDatabasesIdGoesBackWithTheMarker() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        server.syncAnswer = (200, #"{"marker": 7, "db": "one", "full": true, "changed": {}, "gone": {}}"#)
        await engine.syncNow()
        XCTAssertEqual(try SyncState.current(in: container.mainContext).databaseId, "one")
        XCTAssertEqual(server.databases.first, .some(nil))
        await engine.syncNow()
        XCTAssertEqual(server.databases.last, .some("one"))
    }

    func testARefusedReplanAfterASyncPutsTheTimesBack() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        await engine.syncNow()
        let id = try XCTUnwrap(server.fixture.blockId(titled: "Module A: read chapter 2"))
        let before = try block(id, container.mainContext)
        let was = [before.startAt, before.endAt]
        let move: [String: Any] = ["block_id": id, "choice": "now", "start_at": "2027-01-12T18:00:00Z",
                                   "end_at": "2027-01-12T19:30:00Z"]
        try engine.queue.enqueue(.replanBlocks(day: server.fixture.todayKey, moves: [move]))
        try engine.queue.enqueue(.tickBlock(id))
        server.errorTypes = ["replan_blocks"]
        await engine.syncNow()
        await engine.syncNow(force: true, full: true)
        XCTAssertEqual(try block(id, container.mainContext).startAt, "2027-01-12T18:00:00Z")
        XCTAssertEqual(try block(id, container.mainContext).state, "done")

        // The replan is refused; the tick after it stands.
        server.errorTypes = ["tick_block"]
        server.refusedTypes = ["replan_blocks"]
        try await engine.queue.flush(force: true)
        let after = try block(id, container.mainContext)
        XCTAssertEqual([after.startAt, after.endAt], was)
        XCTAssertEqual(after.state, "done")
        XCTAssertEqual(try engine.queue.pending().map(\.type), ["tick_block"])
    }

    func testARefusedSettingGoesBackToTheServersValueOrGoesAway() async throws {
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(in: container)
        await engine.syncNow()
        try engine.queue.enqueue(.setSetting(key: "night_lock", value: "on"))
        try engine.queue.enqueue(.setSetting(key: "only_here", value: "1"))
        server.errorTypes = ["set_setting"]
        await engine.syncNow()
        await engine.syncNow(force: true, full: true)
        func value(_ key: String) throws -> String? {
            try container.mainContext.fetch(FetchDescriptor<Setting>()).first { $0.key == key }?.value
        }
        XCTAssertEqual(try value("night_lock"), "on")
        XCTAssertEqual(try value("only_here"), "1")

        server.errorTypes = []
        server.refusedTypes = ["set_setting"]
        try await engine.queue.flush(force: true)
        XCTAssertEqual(try value("night_lock"), "off")
        XCTAssertNil(try value("only_here"))
    }

    // MARK: - P4: a refused routine step

    func testTheQueueTellsTheStoresWhatWasRefused() async throws {
        let engine = try makeEngine()
        let step: [String: Any] = ["routine": "Morning", "day": "2027-01-12", "step": 1, "done": true]
        let undo: [String: Any] = ["routine": "Morning", "day": "2027-01-12", "step": 1, "done": false]
        try engine.queue.enqueue(ActionDraft(type: "tick_routine_step", data: step))
        try engine.queue.enqueue(ActionDraft(type: "swap_meal", data: ["id": "m1", "recipe": "Porridge"]))
        try engine.queue.enqueue(ActionDraft(type: "tick_routine_step", data: undo))
        server.refusedTypes = ["tick_routine_step"]
        var heard: [(type: String, later: Int)] = []
        engine.queue.onRefused = { draft, later in heard.append((type: draft.type, later: later.count)) }
        try await engine.queue.flush()
        XCTAssertEqual(heard.map { $0.type }, ["tick_routine_step", "tick_routine_step"])
        XCTAssertEqual(heard.map { $0.later }, [1, 0], "the first is told of the one still queued")
    }

    // MARK: - P5: the server answered, but the sync failed

    func testAServerErrorIsNotOfflineAndClearsWithTheNextGoodSync() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        XCTAssertFalse(engine.syncFailed)

        server.syncAnswer = (status: 500, body: "{\"error\": \"internal error\"}")
        await engine.syncNow()
        XCTAssertTrue(engine.syncFailed)
        XCTAssertFalse(engine.isOffline)

        server.syncAnswer = nil
        await engine.syncNow()
        XCTAssertFalse(engine.syncFailed)

        server.syncAnswer = (status: 200, body: "<html>")
        await engine.syncNow()
        XCTAssertTrue(engine.syncFailed)

        server.syncAnswer = nil
        server.fixture.goOffline()
        await engine.syncNow()
        XCTAssertTrue(engine.isOffline)
        server.fixture.goOnline()
        await engine.syncNow()
        XCTAssertFalse(engine.isOffline)
        XCTAssertFalse(engine.syncFailed)
    }

    // MARK: - P8: alerts and widget follow a tap at once

    func testABlockChangeIsAnnouncedOfflineAndWhenItIsUndone() async throws {
        let engine = try makeEngine()
        await engine.syncNow()
        let id = try XCTUnwrap(server.fixture.blockId(titled: "Module A: read chapter 2"))
        var calls = 0
        engine.queue.onBlocksChanged = { calls += 1 }
        server.fixture.goOffline()
        try engine.queue.enqueue(.tickBlock(id))
        XCTAssertEqual(calls, 1)
        try engine.queue.enqueue(.setSetting(key: "offset", value: "1"))
        XCTAssertEqual(calls, 1, "a setting changes no block")
        try engine.queue.enqueue(.setSetting(key: OpenDay.settingKey, value: server.fixture.todayKey))
        XCTAssertEqual(calls, 2, "which day is open decides what still gets an alert")

        server.fixture.goOnline()
        server.refusedTypes = ["tick_block"]
        try await engine.queue.flush(force: true)
        XCTAssertEqual(calls, 3, "the refused tick was undone")
    }

    func testAStopForSomethingAlreadyOverIsNotNews() {
        XCTAssertTrue(ActionQueue.alreadyOver(type: "stop_timer", reason: "no such timer"))
        XCTAssertTrue(ActionQueue.alreadyOver(type: "end_gym_session", reason: "older than current state"))
        XCTAssertFalse(ActionQueue.alreadyOver(type: "tick_block", reason: "older than current state"))
        XCTAssertFalse(ActionQueue.alreadyOver(type: "stop_timer", reason: nil))
        XCTAssertTrue(ActionQueue.alreadyOver(type: "extend_timer", reason: "no such timer"), "its start was refused, and he was told")
        XCTAssertFalse(ActionQueue.alreadyOver(type: "extend_timer", reason: "timer not running"))
        XCTAssertTrue(ActionQueue.alreadyOver(type: "undo", reason: "no such change"), "its change was refused, and he was told")
        XCTAssertFalse(ActionQueue.alreadyOver(type: "undo", reason: "older than current state"))
    }
}
