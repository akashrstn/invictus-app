import XCTest
import SwiftUI
import SwiftData
@testable import Invictus

// Night 9: the `week` object (decoded leniently, cached), the store's choices laid over the
// server's until it agrees, the actions it queues, the chunk capsules, and the week screen
// rendered light and dark for review. Invented data only.
@MainActor
final class WeekTests: XCTestCase {
    private let serverJSON = """
    {"week": "2027-01-04", "end": "2027-01-10", "next": {"start": "2027-01-11", "end": "2027-01-17"},
     "state": "open",
     "boards": [
       {"code": "cd1", "name": "DEMO0101", "kind": "study", "done": 4, "open": 5, "in_progress": 1, "stalled": 0,
        "finished": [{"id": "cd1-01", "title": "Read the brief"}]},
       {"code": "crd", "name": "Reading", "kind": "life", "done": 0, "open": 3},
       {"name": "no code"}
     ],
     "nights": {"planned": 4, "skipped": 1, "of": 6},
     "blocks": {"done": 23, "not_needed": 3, "left": 4},
     "carried": [
       {"id": "t-1", "title": "Return the library book", "area": "Free time", "days": 6, "flagged": true, "decision": null, "day": null},
       {"id": "t-2", "title": "Email the demo tutor", "area": "Education", "days": 2, "flagged": false, "decision": "schedule", "day": "2027-01-13"}
     ],
     "undecided": 1,
     "chunks": [
       {"id": "cd1-06", "board": "DEMO0101", "code": "cd1", "title": "Write the results", "min": 50, "kind": "study", "picked": false, "day": null},
       {"id": "crd-08", "board": "Reading", "code": "crd", "title": "Next chapter", "min": 50, "kind": "life", "picked": true, "day": null}
     ]}
    """

    private func decode() throws -> WeekPayload {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(WeekPayload.self, from: Data(serverJSON.utf8))
    }

    private final class Sent {
        var drafts: [ActionDraft] = []
    }

    private func makeStore() throws -> (WeekStore, Sent) {
        let store = WeekStore(payload: try decode())
        let sent = Sent()
        store.perform = { sent.drafts.append($0) }
        return (store, sent)
    }

    func testDecodesLenientlyAndSurvivesTheCache() throws {
        let payload = try decode()
        XCTAssertEqual(payload.week, "2027-01-04")
        // The board with no code is skipped, not the whole object.
        XCTAssertEqual(payload.boards.map(\.code), ["cd1", "crd"])
        XCTAssertEqual(payload.boards[0].total, 9)
        XCTAssertEqual(payload.boards[0].area, .education)
        XCTAssertEqual(payload.boards[1].area, .interests)
        XCTAssertEqual(payload.blocks, WeekBlocks(done: 23, notNeeded: 3, left: 4))
        XCTAssertEqual(payload.nights, WeekNights(planned: 4, skipped: 1, of: 6))
        XCTAssertEqual(payload.carried.map(\.decision), [nil, "schedule"])
        XCTAssertEqual(payload.nextDays.first, "2027-01-11")
        XCTAssertEqual(payload.nextDays.last, "2027-01-17")
        XCTAssertEqual(WeekPayload.fromCache(payload.cacheData()), payload)
        XCTAssertEqual(WeekPayload.fromCache(nil), .empty)
        XCTAssertTrue(WeekPayload.empty.isEmpty)
        // A sync answer with no week (an older server) decodes with week nil.
        let old = try JSONDecoder.snake.decode(SyncResponse.self, from: Data(#"{"marker": 3}"#.utf8))
        XCTAssertNil(old.week)
    }

    func testDecisionsShowAtOnceQueueTheActionAndGiveWayOnceTheServerAgrees() throws {
        let (store, sent) = try makeStore()
        XCTAssertEqual(store.undecided, 1)
        let task = try XCTUnwrap(store.carried.first { $0.id == "t-1" })
        XCTAssertFalse(store.finish(), "a carried task still needs its decision")
        XCTAssertTrue(sent.drafts.isEmpty)

        store.decide(task, decision: "do")
        XCTAssertEqual(store.undecided, 0)
        XCTAssertEqual(store.carried.first { $0.id == "t-1" }?.day, "2027-01-11", "do means next Monday")
        XCTAssertEqual(sent.drafts.last?.type, "week_decide")
        XCTAssertEqual(sent.drafts.last?.data["decision"] as? String, "do")
        XCTAssertEqual(sent.drafts.last?.data["week"] as? String, "2027-01-04")

        // A day outside next week is refused on the phone too.
        store.decide(task, decision: "schedule", day: "2027-01-20")
        XCTAssertEqual(sent.drafts.count, 1)
        store.decide(task, decision: "schedule", day: "2027-01-14")
        XCTAssertEqual(sent.drafts.last?.data["day"] as? String, "2027-01-14")
        XCTAssertEqual(WeekWords.decision(store.carried[0]), "Thu 14 Jan")

        XCTAssertTrue(store.finish())
        XCTAssertEqual(sent.drafts.last?.type, "week_done")
        XCTAssertNil(sent.drafts.last?.data["skip_reason"])

        // The server agrees: the local choice is dropped and the server's is shown.
        var fresh = try decode()
        fresh.carried[0].decision = "schedule"
        fresh.carried[0].day = "2027-01-14"
        store.serverUpdate(fresh)
        XCTAssertTrue(store.localDecisions.isEmpty)
        XCTAssertEqual(store.carried[0].day, "2027-01-14")
    }

    func testAChoiceTheServerHasNotSeenYetStays() throws {
        let (store, _) = try makeStore()
        store.decide(store.carried[0], decision: "drop")
        store.serverUpdate(try decode())
        XCTAssertEqual(store.carried[0].decision, "drop")
        // A new week clears what was chosen for the old one.
        var next = try decode()
        next.week = "2027-01-11"
        store.serverUpdate(next)
        XCTAssertTrue(store.localDecisions.isEmpty)
    }

    func testChunkPicksAndDays() throws {
        let (store, sent) = try makeStore()
        let chunk = try XCTUnwrap(store.chunks.first { $0.id == "cd1-06" })
        store.pick(chunk, picked: true)
        XCTAssertEqual(store.chunks.first { $0.id == "cd1-06" }?.picked, true)
        XCTAssertNil(sent.drafts.last?.data["day"])
        store.pick(chunk, picked: true, day: "2027-01-12")
        XCTAssertEqual(store.chunks.first { $0.id == "cd1-06" }?.day, "2027-01-12")
        XCTAssertEqual(sent.drafts.last?.data["day"] as? String, "2027-01-12")
        store.pick(chunk, picked: true, day: "2027-02-01")
        XCTAssertEqual(sent.drafts.count, 2, "a day outside next week is not sent")
        store.pick(chunk, picked: false)
        XCTAssertEqual(sent.drafts.last?.data["remove"] as? Bool, true)
        XCTAssertEqual(store.chunks.first { $0.id == "cd1-06" }?.picked, false)
    }

    func testLaterNeedsAReason() throws {
        let (store, sent) = try makeStore()
        XCTAssertFalse(store.later(reason: " a "))
        XCTAssertTrue(sent.drafts.isEmpty)
        XCTAssertTrue(store.later(reason: "  exam tomorrow "))
        XCTAssertEqual(sent.drafts.last?.data["skip_reason"] as? String, "exam tomorrow")
    }

    func testCapsulesAndWords() {
        XCTAssertEqual(WeekView.capsules(done: 4, total: 9).done, 4)
        XCTAssertEqual(WeekView.capsules(done: 4, total: 9).total, 9)
        XCTAssertEqual(WeekView.capsules(done: 0, total: 5).done, 0)
        XCTAssertEqual(WeekView.capsules(done: 0, total: 5).total, 5)
        XCTAssertEqual(WeekView.capsules(done: 12, total: 24).done, 6)
        XCTAssertEqual(WeekView.capsules(done: 12, total: 24).total, 12)
        XCTAssertEqual(WeekView.capsules(done: 1, total: 40).done, 1, "one done still shows")
        XCTAssertEqual(WeekView.capsules(done: 1, total: 40).total, 12)
        XCTAssertEqual(WeekView.capsules(done: 0, total: 40).done, 0)
        XCTAssertEqual(WeekView.capsules(done: 0, total: 40).total, 12)
        XCTAssertEqual(WeekWords.carriedButton(1), "Decide 1 Carried Task")
        XCTAssertEqual(WeekWords.carriedButton(3), "Decide 3 Carried Tasks")
        XCTAssertEqual(WeekWords.header("2027-01-10"), "Sunday 10 January")
        XCTAssertEqual(WeekWords.day("2027-01-11"), "Mon 11 Jan")
        XCTAssertEqual(WeekWords.nights(WeekNights(planned: 4, skipped: 1, of: 6)), "4 of 6 Nights Planned")
    }

    func testFixtureServerAppliesTheWeekActions() async throws {
        let container = try makeContainer(inMemory: true)
        let server = FixtureServer()
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: container, api: api)
        let store = WeekStore(container: container)
        engine.onWeek = { store.serverUpdate($0) }
        store.perform = { engine.perform($0) }
        await engine.syncNow()
        XCTAssertFalse(store.payload.isEmpty)
        XCTAssertEqual(store.undecided, 2)
        for task in store.carried { store.decide(task, decision: "drop") }
        XCTAssertTrue(store.finish())
        await engine.syncNow()
        await engine.syncNow()
        XCTAssertEqual(store.payload.state, "done")
        XCTAssertEqual(store.payload.carried.compactMap(\.decision), ["drop", "drop"])
        // Cached for offline use.
        XCTAssertEqual(WeekPayload.fromCache(try SyncState.current(in: container.mainContext).weekJSON).state, "done")
    }

    /// "Monday" and "Drop", as the server keeps them: the two buttons of the carried tasks' sheet.
    func testTheServerKeepsMondayAndDrop() async throws {
        let container = try makeContainer(inMemory: true)
        let server = FixtureServer()
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: container, api: api)
        let store = WeekStore(container: container)
        engine.onWeek = { store.serverUpdate($0) }
        store.perform = { engine.perform($0) }
        await engine.syncNow()
        store.decide(try XCTUnwrap(store.carried.first { $0.id == "wt-1" }), decision: "do")
        store.decide(try XCTUnwrap(store.carried.first { $0.id == "wt-2" }), decision: "drop")
        await engine.syncNow()
        await engine.syncNow()
        // `payload` is the server's own answer, without the choices made on the phone.
        let monday = try XCTUnwrap(store.payload.carried.first { $0.id == "wt-1" })
        XCTAssertEqual(monday.decision, "do")
        XCTAssertEqual(monday.day, store.payload.next.start)
        let dropped = try XCTUnwrap(store.payload.carried.first { $0.id == "wt-2" })
        XCTAssertEqual(dropped.decision, "drop")
        XCTAssertNil(dropped.day)
        XCTAssertTrue(store.localDecisions.isEmpty, "the server agrees with both")
    }

    /// The week screen as built from design.md pick 11C, light and dark, for his review.
    func testWeekScreenSnapshot() throws {
        let (store, _) = try makeStore()
        let view = WeekView(store: store, onDone: {})
        let images = Snapshot.write(view, name: "week")
        XCTAssertEqual(images.count, 2)
        let decided = WeekStore(payload: try decode())
        decided.decide(decided.carried[0], decision: "do")
        XCTAssertEqual(Snapshot.write(WeekView(store: decided, onDone: {}), name: "week-decided").count, 2)
        XCTAssertEqual(Snapshot.write(WeekCarriedSheet(store: try makeStore().0, onClose: {}), name: "week-carried").count, 2)
    }
}

private extension JSONDecoder {
    static var snake: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
