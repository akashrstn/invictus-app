import XCTest
import SwiftData
@testable import Invictus

// The `night` feed (decoded tolerantly, cached), and planning the next day on the fixture server:
// placing chunks and to-dos, taking them back, and picks left from before. The rules themselves
// are in NightPlanTests.

@MainActor
final class NightTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private func loadFixture() throws -> NightPayload {
        let bundle = Bundle(for: NightTests.self)
        let url = bundle.url(forResource: "night", withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: "night", withExtension: "json")
        let found = try XCTUnwrap(url, "night.json is not in the test bundle")
        return try decoder().decode(NightPayload.self, from: Data(contentsOf: found))
    }

    private func makeEngine(on server: FixtureServer, container: ModelContainer? = nil) throws -> SyncEngine {
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        return SyncEngine(container: try container ?? makeContainer(inMemory: true), api: api)
    }

    // MARK: - Decoding

    func testNightFixtureDecodes() throws {
        let night = try loadFixture()
        XCTAssertEqual(night.day, "2027-01-13")
        XCTAssertEqual(night.review.done.map(\.title), ["Porridge"])
        XCTAssertEqual(night.review.notNeeded.map(\.title), ["Laundry and tidy up"])
        XCTAssertEqual(night.review.carried.map(\.title), ["Return the library book"])
        XCTAssertEqual(night.chunks.map(\.id), ["cmoda-03", "cmodb-01", "guitar-02"])
        XCTAssertEqual(night.chunks.first?.min, 90)
        XCTAssertEqual(night.chunks.first?.first, "Do question 1 on paper")
        XCTAssertEqual(night.meals, ["Lentil soup", "Rice and beans", "Porridge"])
        XCTAssertEqual(night.gymSplits.map(\.name), ["Upper body A", "Lower body A"])
        XCTAssertEqual(night.specialDates, [SpecialDate(date: "2027-01-12", title: "A friend's birthday")])
        XCTAssertEqual(night.inbox.count, 4)
        XCTAssertEqual(night.reviewItems.map(\.kind), ["capture", "draft", "next_step", "capture"])
        XCTAssertEqual(night.reviewItems.last?.summaryTitle, "Demo chord video")
        XCTAssertEqual(night.reviewItems.first?.captureId, "cap-seed-1")
        XCTAssertEqual(night.reviewItems[1].first, "Open your marked answers (5 min)")
        XCTAssertEqual(night.sorted.map(\.route), ["event"])
        XCTAssertEqual(night.plan, .empty)
        XCTAssertEqual(night.events, [NightEvent(start: "14:00", end: "15:00", title: "Module B lab", endGiven: true)])
        XCTAssertEqual(night.gaps.map(\.min), [120, 150, 480])
    }

    /// The fixture server sends the same invented night as Fixtures/night.json (its day moves with the clock).
    func testFixtureServerSendsTheFixtureNight() async throws {
        let fixture = try loadFixture()
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        await engine.syncNow(force: true)
        let night = engine.night
        XCTAssertEqual(night.day, DayKey.key(server.todayKey, addingDays: 1))
        XCTAssertEqual(night.chunks, fixture.chunks)
        XCTAssertEqual(night.meals, fixture.meals)
        XCTAssertEqual(night.gymSplits, fixture.gymSplits)
        XCTAssertEqual(night.specialDates.map(\.title), fixture.specialDates.map(\.title))
        XCTAssertEqual(night.specialDates.first?.date, server.todayKey)
        XCTAssertEqual(night.review.done.map(\.title), ["Porridge"])
        XCTAssertEqual(night.review.carried.map(\.title), ["Return the library book"])
        XCTAssertEqual(night.inbox.map(\.title), fixture.inbox.map(\.title))
        XCTAssertEqual(night.reviewItems, fixture.reviewItems)
        XCTAssertEqual(night.sorted, fixture.sorted)
        XCTAssertEqual(night.plan.state, "none")
        XCTAssertEqual(night.events, fixture.events)
        XCTAssertEqual(night.gaps, fixture.gaps)
    }

    /// The top-level settings object lands in the settings cache (night_lock, off by default).
    func testTopLevelSettingsAreCached() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let rows = try container.mainContext.fetch(FetchDescriptor<Setting>())
        XCTAssertEqual(rows.first { $0.key == "night_lock" }?.value, "off")

        let json = #"{"marker": 9, "full": true, "changed": {"settings": []}, "settings": {"night_lock": "on"}}"#
        try engine.apply(try decoder().decode(SyncResponse.self, from: Data(json.utf8)))
        let after = try container.mainContext.fetch(FetchDescriptor<Setting>())
        XCTAssertEqual(after.first { $0.key == "night_lock" }?.value, "on", "a full sync does not drop it")
    }

    func testMissingNightIsEmpty() throws {
        let json = #"{"marker": 3, "full": true, "changed": {}, "gone": {}}"#
        let response = try decoder().decode(SyncResponse.self, from: Data(json.utf8))
        XCTAssertNil(response.night)

        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        try engine.apply(response)
        XCTAssertEqual(engine.night, .empty)
        XCTAssertFalse(engine.night.hasDay)
    }

    func testBrokenPartsAreSkippedNotFatal() throws {
        let json = """
        {"marker": 4, "night": {"day": "2027-01-13",
          "review": {"done": [{"id": 7, "title": "Porridge"}, {"title": "no id"}], "carried": "oops"},
          "chunks": [{"id": "c1", "title": "Good", "min": 30, "board_id": "adventures"}, {"title": "no id"}, 5],
          "meals": ["Lentil soup", 3],
          "plan": {"state": "refused", "reasons": ["Too much on", 2]}}}
        """
        let response = try decoder().decode(SyncResponse.self, from: Data(json.utf8))
        let night = try XCTUnwrap(response.night)
        XCTAssertEqual(night.review.done, [NightItem(id: "7", title: "Porridge")])
        XCTAssertEqual(night.review.carried, [])
        XCTAssertEqual(night.chunks.map(\.id), ["c1"])
        XCTAssertEqual(night.chunks.first?.kind, "study")
        XCTAssertEqual(night.chunks.first?.area, .adventures, "its board colours it, not its kind")
        XCTAssertEqual(NightPayload.fromCache(night.cacheData()).chunks.first?.boardId, "adventures")
        XCTAssertEqual(night.meals, ["Lentil soup"])
        XCTAssertEqual(night.gymSplits, [])
        XCTAssertTrue(night.plan.isRefused)
        XCTAssertEqual(night.plan.reasons, ["Too much on"])
        XCTAssertEqual(night.plan.inboxVersion, 0)

        let unreadable = #"{"marker": 5, "night": "not an object"}"#
        let other = try decoder().decode(SyncResponse.self, from: Data(unreadable.utf8))
        XCTAssertNil(other.night)
        XCTAssertEqual(other.marker, 5)
    }

    func testNightIsCachedAcrossEngines() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let first = try makeEngine(on: server, container: container)
        await first.syncNow(force: true)
        XCTAssertTrue(first.night.hasDay)
        server.goOffline()
        let second = try makeEngine(on: server, container: container)
        XCTAssertEqual(second.night, first.night, "a new engine starts from the cached night")
    }

    // MARK: - Picks and sending

    func testPicksGoToTheServerAndShowAtOnce() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        let queue = engine.queue
        let store = container.mainContext

        try queue.enqueue(.addPick(id: "p-meal", day: day, type: "meal", ref: "Lentil soup"))
        try queue.enqueue(.addPick(id: "p-wish", day: day, type: "wish", text: "A long walk"))
        try queue.enqueue(.addPick(id: "p-chunk", day: day, type: "chunk", ref: "cmodb-01",
                                   slotStart: "07:00", slotMin: 30))
        let shown = try store.fetch(FetchDescriptor<Pick>()).filter { $0.day == day && $0.isActive }
        XCTAssertEqual(Set(shown.map(\.id)), ["p-meal", "p-wish", "p-chunk", "5d1f7c3e-8a2b-4c6d-9e0f-000000000201"],
                       "queued picks show before the server has them")

        await engine.syncNow(force: true)
        let rows = server.picks(day: day)
        XCTAssertEqual(rows.count, 4)
        let chunk = try XCTUnwrap(rows.first { ($0["id"] as? String) == "p-chunk" })
        XCTAssertEqual(chunk["slot_start"] as? String, "07:00")
        XCTAssertEqual(chunk["slot_min"] as? Int, 30)
        XCTAssertEqual(rows.first { ($0["id"] as? String) == "p-meal" }?["ref"] as? String, "Lentil soup")
        XCTAssertEqual(rows.first { ($0["id"] as? String) == "p-wish" }?["text"] as? String, "A long walk")

        try engine.queue.enqueue(.removePick("p-meal"))
        let removed = try store.fetch(FetchDescriptor<Pick>()).first { $0.id == "p-meal" }
        XCTAssertEqual(removed?.isActive, false, "a removal shows at once")
        await engine.syncNow(force: true)
        XCTAssertEqual(server.picks(day: day).count, 3)
        XCTAssertEqual(try store.fetch(FetchDescriptor<Pick>()).first { $0.id == "p-meal" }?.isActive, false)
        XCTAssertEqual(engine.queue.pendingCount, 0)
    }

    func testSendInboxAndSkipPlanAreApplied() async throws {
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        await engine.syncNow(force: true)
        let day = engine.night.day
        try engine.queue.enqueue(.sendInbox(day: day))
        try engine.queue.enqueue(.skipPlan(day: day, reason: "Out late"))
        await engine.syncNow(force: true)
        XCTAssertEqual(server.inboxSendCount, 1)
        XCTAssertNotNil(server.settingValue(key: "inbox_sent:" + day))
        XCTAssertNil(engine.notice, "nothing was dropped")
        XCTAssertEqual(engine.night.plan.inboxVersion, 1)
    }

    // MARK: - Placing on tomorrow

    /// A day that already holds its routines takes a chunk and a to-do, and counts as planned
    /// without anything being sent.
    func testPlacingOnADayWithOnlyRoutinesPlansIt() async throws {
        let server = FixtureServer(tomorrow: true)
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        XCTAssertFalse(engine.night.plan.isAccepted)
        XCTAssertEqual(try titles(on: day, in: container), ["Morning", "Module B lab", "Evening reset"])

        let chunk = try XCTUnwrap(engine.night.chunks.first { $0.id == "cmodb-01" })
        let nine = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        try engine.queue.enqueue(.placeChunk(chunk, blockId: "b-chunk", day: day, start: nine, minutes: 30))
        XCTAssertTrue(try titles(on: day, in: container).contains(chunk.title), "it shows before the server has it")
        try engine.queue.enqueue(.placeTask("planner-book", blockId: "b-task", day: day,
                                            start: nine.addingTimeInterval(1800), minutes: 30))
        await engine.syncNow(force: true)

        XCTAssertNil(engine.notice, "nothing was dropped")
        XCTAssertTrue(engine.night.plan.isAccepted)
        XCTAssertEqual(server.inboxSendCount, 0)
        XCTAssertFalse(engine.night.chunks.contains { $0.id == "cmodb-01" }, "it is on the day now")
        XCTAssertEqual(try titles(on: day, in: container),
                       ["Morning", chunk.title, "Return the library book", "Module B lab", "Evening reset"])
    }

    /// One missed block sent to tomorrow and one to-do put there: tomorrow is still to plan, on the server
    /// and on the phone. Setting the plan counts at once, also with no signal.
    func testOnlyAPlanPlansTomorrow() async throws {
        let server = FixtureServer(tomorrow: true)
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        func isPlanned() throws -> Bool {
            let lock = try container.mainContext.fetch(FetchDescriptor<LockCache>()).first
            return PlanKnowledge(night: engine.night, lock: lock, queued: engine.queue.plannedDays).isPlanned(day)
        }
        let lunch = try XCTUnwrap(server.blockId(titled: "Rice and beans"))
        let nine = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        try engine.queue.enqueue(.missedTomorrow(lunch, newBlockId: "b-lunch"))
        try engine.queue.enqueue(.placeTask("planner-book", blockId: "b-1", day: day, start: nine, minutes: 30))
        XCTAssertFalse(try isPlanned(), "waiting to be sent")
        await engine.syncNow(force: true)
        XCTAssertNil(engine.notice)
        XCTAssertTrue(try titles(on: day, in: container).contains("Rice and beans"))
        XCTAssertFalse(try isPlanned())

        server.goOffline()
        var rebuilds = 0
        engine.queue.onBlocksChanged = { rebuilds += 1 }
        try engine.queue.enqueue(.sendInbox(day: day))
        XCTAssertTrue(try isPlanned())
        XCTAssertEqual(rebuilds, 1, "the 22:00 reminder goes at once")
        server.goOnline()
        try await engine.queue.flush(force: true)
        XCTAssertTrue(try isPlanned(), "sent, and the next sync has not come yet")
        await engine.syncNow(force: true)
        XCTAssertTrue(engine.night.plan.isAccepted)
        XCTAssertTrue(try isPlanned())
        XCTAssertEqual(engine.queue.plannedDays, [], "from here on it is the server's word")
    }

    /// Undo puts a to-do back on the list, so it can be placed again.
    func testUndoAfterPlacingAToDoPutsItBack() async throws {
        let server = FixtureServer(tomorrow: true)
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        let nine = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        try engine.queue.enqueue(.placeTask("planner-book", blockId: "b-1", day: day, start: nine, minutes: 30))
        await engine.syncNow(force: true)
        XCTAssertFalse(try isListed("planner-book", in: container), "it has a time")

        XCTAssertTrue(engine.queue.unplace("b-1"))
        XCTAssertFalse(try titles(on: day, in: container).contains("Return the library book"), "it goes at once")
        await engine.syncNow(force: true)
        XCTAssertNil(engine.notice)
        XCTAssertTrue(try isListed("planner-book", in: container))

        try engine.queue.enqueue(.placeTask("planner-book", blockId: "b-2", day: day, start: nine, minutes: 30))
        await engine.syncNow(force: true)
        XCTAssertNil(engine.notice)
        XCTAssertTrue(try titles(on: day, in: container).contains("Return the library book"))
    }

    /// Swiped off after two moves: the moves are undone too, or the server would refuse.
    func testAMovedToDoGoesBackOnTheList() async throws {
        let server = FixtureServer(tomorrow: true)
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        let nine = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        try engine.queue.enqueue(.placeTask("planner-book", blockId: "b-1", day: day, start: nine, minutes: 30))
        for hours in [2.0, 0] {
            let start = nine.addingTimeInterval(hours * 3600)
            try engine.queue.enqueue(.moveBlock("b-1", start: start, end: start.addingTimeInterval(1800)))
        }
        await engine.syncNow(force: true)
        XCTAssertTrue(engine.queue.unplace("b-1"))
        await engine.syncNow(force: true)
        XCTAssertNil(engine.notice)
        XCTAssertFalse(try titles(on: day, in: container).contains("Return the library book"))
        XCTAssertTrue(try isListed("planner-book", in: container))
        XCTAssertFalse(engine.queue.unplace("b-1"), "once")
    }

    /// Once it is started or ticked it is no longer only a plan, and a routine never was a to-do.
    func testOnlyAnUntouchedToDoGoesBack() async throws {
        let server = FixtureServer(tomorrow: true)
        let engine = try makeEngine(on: server)
        await engine.syncNow(force: true)
        let day = engine.night.day
        let nine = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        try engine.queue.enqueue(.placeTask("planner-book", blockId: "b-1", day: day, start: nine, minutes: 30))
        try engine.queue.enqueue(.tickBlock("b-1"))
        let waiting = engine.queue.pendingCount
        XCTAssertFalse(engine.queue.unplace("b-1"))
        XCTAssertFalse(engine.queue.unplace("tomorrow-morning"))
        XCTAssertEqual(engine.queue.pendingCount, waiting, "nothing is queued")
    }

    /// Placed and taken back with no signal: both wait, and the server ends where the phone is.
    func testPlacingAndUndoingOffline() async throws {
        let server = FixtureServer(tomorrow: true)
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        let nine = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        server.goOffline()
        try engine.queue.enqueue(.placeTask("planner-book", blockId: "b-1", day: day, start: nine, minutes: 30))
        await engine.syncNow(force: true)
        XCTAssertTrue(engine.isOffline)
        XCTAssertTrue(try titles(on: day, in: container).contains("Return the library book"))
        XCTAssertTrue(engine.queue.unplace("b-1"))
        XCTAssertEqual(engine.queue.pendingCount, 2)

        server.goOnline()
        await engine.syncNow(force: true)
        XCTAssertEqual(engine.queue.pendingCount, 0)
        XCTAssertNil(engine.notice)
        XCTAssertFalse(try titles(on: day, in: container).contains("Return the library book"))
        XCTAssertTrue(try isListed("planner-book", in: container))
    }

    /// A chunk picked in an older build is put on the day at the time he gave it.
    func testSendingPlacesAWaitingPick() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        try engine.queue.enqueue(.sendInbox(day: day))
        await engine.syncNow(force: true)
        let block = try XCTUnwrap(try container.mainContext.fetch(FetchDescriptor<Block>())
            .first { $0.id == "pick:5d1f7c3e-8a2b-4c6d-9e0f-000000000201" })
        XCTAssertEqual(block.chunkId, "cmoda-03")
        XCTAssertEqual(block.start.map { TimelineLayout.clock($0) }, "10:00")
        XCTAssertTrue(engine.night.plan.isAccepted)
    }

    /// Carried over with no signal: the block shows on the next day at once, so its time is not offered
    /// as free, and Undo puts it back, whether or not the server has it yet.
    func testCarryingOverShowsOnTheNextDayAndCanBeUndone() async throws {
        let server = FixtureServer(tomorrow: true)
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day, title = "Module A: read chapter 2"
        let id = try XCTUnwrap(server.blockId(titled: title))
        func block(_ id: String) throws -> Block? {
            try container.mainContext.fetch(FetchDescriptor<Block>()).first { $0.id == id }
        }
        let eight = try XCTUnwrap(DayKey.date(day: day, hour: 20, minute: 0))
        let shown: DayMoves.Span = (start: eight, end: eight.addingTimeInterval(1800))

        server.goOffline()
        let first = try engine.queue.enqueue(.missedTomorrow(id, newBlockId: "b-next", shown: shown)).id
        await engine.syncNow(force: true)
        XCTAssertTrue(engine.isOffline)
        XCTAssertEqual(try block(id)?.state, Block.stateNotNeeded)
        XCTAssertEqual(try block("b-next")?.day, day)
        XCTAssertEqual(try block("b-next")?.start, eight)
        try engine.queue.enqueue(.undoMissedTomorrow(first, blockId: id, newBlockId: "b-next"))
        XCTAssertEqual(try block(id)?.state, Block.statePlanned)
        XCTAssertFalse(try titles(on: day, in: container).contains(title))

        server.goOnline()
        await engine.syncNow(force: true)
        XCTAssertEqual(engine.queue.pendingCount, 0)
        XCTAssertNil(engine.notice)
        XCTAssertEqual(try block(id)?.state, Block.statePlanned)
        XCTAssertFalse(try titles(on: day, in: container).contains(title))

        // Again with a signal: the server's own time replaces the phone's guess.
        let second = try engine.queue.enqueue(.missedTomorrow(id, newBlockId: "b-again", shown: shown)).id
        await engine.syncNow(force: true)
        XCTAssertNil(engine.notice)
        XCTAssertEqual(try titles(on: day, in: container).filter { $0 == title }.count, 1)
        XCTAssertNotNil(try block("b-again")?.changedAt)
        try engine.queue.enqueue(.undoMissedTomorrow(second, blockId: id, newBlockId: "b-again"))
        await engine.syncNow(force: true)
        XCTAssertNil(engine.notice)
        XCTAssertEqual(try block(id)?.state, Block.statePlanned)
        XCTAssertFalse(try titles(on: day, in: container).contains(title))
    }

    /// The day's blocks still on it, in time order.
    private func titles(on day: String, in container: ModelContainer) throws -> [String] {
        try container.mainContext.fetch(FetchDescriptor<Block>())
            .filter { $0.day == day && $0.state != Block.stateNotNeeded }
            .sorted { $0.startAt < $1.startAt }.map(\.title)
    }

    private func isListed(_ id: String, in container: ModelContainer) throws -> Bool {
        let task = try container.mainContext.fetch(FetchDescriptor<PlannerTask>()).first { $0.id == id }
        let blocks = try container.mainContext.fetch(FetchDescriptor<Block>())
        let held = PlannerTaskRules.Held(blocks, today: DayKey.key(for: Date()))
        return task.map { PlannerTaskRules.isListed($0, held: held) } ?? false
    }

    func testOfflineLine() {
        XCTAssertEqual(NightStatus.offlineLine(waiting: 0), "Offline. Showing what the phone last had.")
        XCTAssertEqual(NightStatus.offlineLine(waiting: 1), "Offline. 1 change waits to send.")
        XCTAssertEqual(NightStatus.offlineLine(waiting: 3), "Offline. 3 changes wait to send.")
    }

    // MARK: - Today

    func testNightEntryShowsInTheEveningWhileTheLockIsOff() throws {
        let day = "2027-01-12"
        let evening = try XCTUnwrap(DayKey.date(day: day, hour: 19, minute: 0))
        let morning = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        XCTAssertTrue(TodayView.showsNightEntry(now: evening, fixture: false))
        XCTAssertFalse(TodayView.showsNightEntry(now: morning, fixture: false))
        XCTAssertTrue(TodayView.showsNightEntry(now: morning, fixture: true))
    }

    func testSpecialDateBanner() {
        var night = NightPayload.empty
        night.specialDates = [SpecialDate(date: "2027-01-12", title: "A friend's birthday")]
        XCTAssertEqual(TodayView.specialBanner(night: night, dayKey: "2027-01-12"), "A friend's birthday")
        XCTAssertNil(TodayView.specialBanner(night: night, dayKey: "2027-01-13"))
    }
}
