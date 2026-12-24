import SwiftData
import XCTest
@testable import Invictus

/// The welcome back after a gap: when Today leads with it, what a start on it does, and how it is kept.
@MainActor
final class WelcomeBackTests: XCTestCase {
    private let day = "2027-01-12"

    private func at(_ h: Int, _ m: Int = 0) -> Date { DayKey.date(day: day, hour: h, minute: m)! }

    private func block(_ id: String, _ from: Date, _ to: Date, state: String = Block.statePlanned) -> Block {
        Block(id: id, day: day, startAt: ISOTime.string(from: from), endAt: ISOTime.string(from: to), title: id, kind: "life", state: state)
    }

    private func payload(_ count: Int = 2, day: String? = nil) -> RestartPayload {
        RestartPayload(items: (0..<count).map { .init(chunkId: "c\($0)", title: "Card \($0)", dueDay: "2027-01-20", firstStep: "Step \($0)") },
                       day: day ?? self.day)
    }

    private func make(_ payload: RestartPayload?, _ blocks: [Block], now: Date) -> WelcomeBack? {
        WelcomeBack.make(payload, blocks: blocks, day: day, now: now, until: at(23))
    }

    // MARK: - When

    func testItOffersTheTimeUntilTheNextBlock() throws {
        let back = try XCTUnwrap(make(payload(), [block("a", at(8), at(9)), block("gym", at(13), at(14))], now: at(10, 12)))
        XCTAssertEqual(back.start, at(10, 10), "on a 5 minute mark, already begun, so it is on now")
        XCTAssertEqual(back.end, at(13))
        XCTAssertEqual(back.minutes, 30, "a short start, not the whole gap")
    }

    func testItNeverStartsOverTheBlockThatJustEnded() {
        XCTAssertEqual(make(payload(), [block("a", at(8), at(10, 11))], now: at(10, 12))?.start, at(10, 11))
    }

    func testAShortGapGivesAShortStart() {
        XCTAssertEqual(make(payload(), [block("gym", at(10, 20), at(11))], now: at(10))?.minutes, 20)
        XCTAssertNil(make(payload(), [block("gym", at(10, 10), at(11))], now: at(10)), "ten minutes is not worth a start")
    }

    func testNothingWhileABlockIsOn() {
        XCTAssertNil(make(payload(), [block("a", at(9), at(11))], now: at(10)))
        XCTAssertNotNil(make(payload(), [block("a", at(9), at(11), state: Block.stateNotNeeded)], now: at(10)))
    }

    func testItGoesOnceHeHasDoneSomethingToday() {
        for state in [Block.stateDone, Block.stateStarted] {
            XCTAssertNil(make(payload(), [block("a", at(7), at(8), state: state)], now: at(10)), state)
        }
    }

    func testAnOldOneOrNoneShowsNothing() {
        XCTAssertNil(make(nil, [], now: at(10)))
        XCTAssertNil(make(payload(0), [], now: at(10)))
        XCTAssertNil(make(payload(day: "2027-01-11"), [], now: at(10)), "kept from yesterday")
    }

    func testAQuietEveningIsLeftAlone() {
        XCTAssertNotNil(make(payload(), [], now: at(17)))
        XCTAssertNil(make(payload(), [], now: at(19)))
        let past = at(0, 30)
        XCTAssertNil(WelcomeBack.make(payload(), blocks: [], day: day, now: past, until: past.addingTimeInterval(7200)), "after midnight is still the evening")
        XCTAssertNotNil(make(payload(), [block("late", at(21), at(22))], now: at(19)))
    }

    func testThreeAtMost() {
        XCTAssertEqual(make(payload(5), [], now: at(10))?.items.count, 3)
    }

    // MARK: - Synced, and started

    /// Held for the whole test: a fixture server that is let go of stops answering.
    private var servers: [FixtureServer] = []

    private func synced(at moment: Date) async throws -> SyncEngine {
        let server = FixtureServer(away: true, now: { moment })
        servers.append(server)
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: try makeContainer(inMemory: true), api: api, now: { moment })
        await engine.syncNow()
        return engine
    }

    func testTheServersNullTakesItAway() async throws {
        let engine = try await synced(at: at(16, 10))
        XCTAssertEqual(engine.restart?.items.map(\.chunkId), ["cmoda-03", "cmodb-01"])
        XCTAssertEqual(engine.restart?.items.first?.firstStep, "Do question 1 on paper")
        XCTAssertEqual(engine.restart?.day, day)
        let context = engine.container.mainContext
        XCTAssertEqual(RestartPayload.fromCache(try SyncState.current(in: context).restartJSON), engine.restart, "kept for offline")

        let first = try XCTUnwrap(try context.fetch(FetchDescriptor<Block>()).first)
        XCTAssertTrue(engine.enqueueOnly(.startBlock(first.id)))
        await engine.syncNow()
        XCTAssertNil(engine.restart)
        XCTAssertNil(try SyncState.current(in: context).restartJSON)
    }

    /// The block of `id` after a start at 16:12 on `item`, and what leads Today a minute later.
    private func start(_ engine: SyncEngine, _ item: RestartPayload.Item) throws -> (Block, NowSummary) {
        let context = engine.container.mainContext
        let back = try XCTUnwrap(WelcomeBack.make(RestartPayload(items: [item], day: day),
                                                  blocks: try context.fetch(FetchDescriptor<Block>()), day: day, now: at(16, 12), until: at(23)))
        let id = engine.putNow(item, in: back, now: at(16, 12))
        XCTAssertTrue(engine.enqueueOnly(.startBlock(id)))
        let blocks = try context.fetch(FetchDescriptor<Block>())
        return (try XCTUnwrap(blocks.first { $0.id == id }), NowSummary.make(blocks.filter { $0.day == day }, now: at(16, 13)))
    }

    func testAStartPutsTheCardOnNowForAShortWhile() async throws {
        let engine = try await synced(at: at(16, 12))
        let before = try engine.container.mainContext.fetchCount(FetchDescriptor<Block>())
        let (block, summary) = try start(engine, try XCTUnwrap(engine.restart?.items.first))
        XCTAssertEqual([block.start, block.end], [at(16, 10), at(16, 40)])
        XCTAssertEqual(block.chunkId, "cmoda-03")
        XCTAssertEqual(summary.lead, .current(id: block.id))
        XCTAssertEqual(try engine.container.mainContext.fetchCount(FetchDescriptor<Block>()), before + 1)
        await engine.syncNow()
        XCTAssertNil(engine.notice)
        XCTAssertNil(engine.restart)
    }

    func testAStartSaysItIsOnlyAStart() throws {
        let chunk = NightChunk(id: "c", board: "", code: "", title: "C", min: 30, first: "", kind: "study")
        func flag(_ draft: ActionDraft) -> Bool? { (draft.data["items"] as? [[String: Any]])?.first?["start"] as? Bool }
        XCTAssertEqual(flag(.placeChunk(chunk, blockId: "b", day: day, start: at(10), minutes: 30, startsCard: true)), true)
        XCTAssertNil(flag(.placeChunk(chunk, blockId: "b", day: day, start: at(10), minutes: 30)))
    }

    /// Its own block, missed this morning or waiting for later, comes to now and keeps its id.
    func testItsOwnBlockComesToNow() async throws {
        for (title, end) in [("Module A: read chapter 2", at(17)), ("Laundry and tidy up", at(16, 42))] {
            let engine = try await synced(at: at(16, 12))
            let context = engine.container.mainContext
            let own = try XCTUnwrap(try context.fetch(FetchDescriptor<Block>()).first { $0.title == title })
            let before = try context.fetchCount(FetchDescriptor<Block>())
            let (block, summary) = try start(engine, .init(chunkId: "x", title: title, blockId: own.id))
            XCTAssertEqual(block.id, own.id)
            XCTAssertEqual([block.start, block.end], [at(16, 12), end], "its length, but not into the gym at 17:00")
            XCTAssertEqual(summary.lead, .current(id: own.id))
            XCTAssertEqual(try context.fetchCount(FetchDescriptor<Block>()), before)
        }
    }

    func testAnOwnBlockHeTookOffGetsANewOne() async throws {
        let engine = try await synced(at: at(16, 12))
        let own = try XCTUnwrap(try engine.container.mainContext.fetch(FetchDescriptor<Block>()).first { $0.title == "Laundry and tidy up" })
        XCTAssertTrue(engine.enqueueOnly(.notNeededBlock(own.id)))
        let (block, _) = try start(engine, .init(chunkId: "cmodb-01", title: "B", blockId: own.id))
        XCTAssertNotEqual(block.id, own.id)
    }

    func testABadOneKeepsTheSyncWorking() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        for json in ["{\"marker\": 3, \"restart\": {\"items\": 4}}", "{\"marker\": 3, \"restart\": null}", "{\"marker\": 3}"] {
            let response = try decoder.decode(SyncResponse.self, from: Data(json.utf8))
            XCTAssertEqual(response.marker, 3)
            XCTAssertNil(response.restart)
        }
    }
}
