import XCTest
@testable import Invictus

// Night 11: the `routines` object (decoded leniently, cached), the store's step ticks laid over
// the server's until it agrees, and the "add a routine" line (80% for 14 days).
@MainActor
final class RoutinesTests: XCTestCase {
    private let serverJSON = """
    {"routines": [
      {"name": "Morning", "status": "active", "anchor": "after wake", "length": 15, "days": ["mon", "tue"],
       "kind": "health", "steps": ["Glass of water", "Brush teeth"], "started": "2026-12-01", "problem": null,
       "rate": {"history_days": 20, "due": 14, "done": 12, "percent": 85, "held": true, "short": null}},
      {"name": "Evening", "status": "active", "steps": [], "rate": {"history_days": 5, "due": 5, "done": 5, "percent": 100,
       "held": false, "short": "5 of 14 days so far"}},
      {"name": "Journal", "status": "paused", "rate": null},
      {"status": "active"}
    ],
    "can_add": false,
    "short": [{"name": "Evening", "reason": "5 of 14 days so far"}],
    "runs": [{"routine": "Morning", "day": "2027-01-12", "done": false, "steps": [{"step": 2, "done": true}]}]}
    """

    private func decode() throws -> RoutinesPayload {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(RoutinesPayload.self, from: Data(serverJSON.utf8))
    }

    func testDecodesLenientlyAndSurvivesTheCache() throws {
        let payload = try decode()
        // The routine with no name is skipped, not the whole object.
        XCTAssertEqual(payload.routines.map(\.name), ["Morning", "Evening", "Journal"])
        XCTAssertEqual(payload.active.map(\.name), ["Morning", "Evening"])
        XCTAssertEqual(payload.routines[0].rate?.historyDays, 20)
        XCTAssertFalse(payload.canAdd)
        XCTAssertEqual(payload.short, [RoutineShort(name: "Evening", reason: "5 of 14 days so far")])
        XCTAssertEqual(RoutinesPayload.fromCache(payload.cacheData()), payload)
        XCTAssertEqual(RoutinesPayload.fromCache(nil), .empty)
    }

    func testABlockFindsItsRoutineByLinkThenTitle() throws {
        let payload = try decode()
        XCTAssertEqual(payload.routine(named: "morning")?.name, "Morning")
        XCTAssertEqual(payload.routine(named: nil, title: "Evening")?.name, "Evening")
        XCTAssertNil(payload.routine(named: "Gym", title: "Gym"))
    }

    func testAnOrdinaryBlockOpensToItsOwnStepsAndARoutineBlockToItsNote() throws {
        let json = """
        {"routines": [
          {"name": "Morning", "status": "active", "steps": ["Glass of water"]},
          {"name": "block:b-lunch", "status": "block", "title": "Lunch", "block": "b-lunch", "day": "2027-01-12",
           "source": "recipe", "steps": ["Warm 200 g beans", "Eat it: ticking this logs it to your Food log"], "done_step": 2}
        ], "can_add": false, "short": [], "runs": []}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let payload = try decoder.decode(RoutinesPayload.self, from: Data(json.utf8))
        let lunch = Block(id: "b-lunch", day: "2027-01-12", startAt: "2027-01-12T12:00:00Z", endAt: "2027-01-12T12:30:00Z",
                          title: "Lunch", kind: "health", linkType: "recipe", link: "Beans")
        let routineBlock = Block(id: "b-m", day: "2027-01-12", startAt: "2027-01-12T07:00:00Z", endAt: "2027-01-12T07:10:00Z",
                                 title: "Morning", kind: "health", linkType: "routine", link: "Morning")
        let plain = Block(id: "b-x", day: "2027-01-12", startAt: "2027-01-12T09:00:00Z", endAt: "2027-01-12T10:00:00Z",
                          title: "Morning", kind: "life")
        let own = payload.steps(for: lunch)
        XCTAssertEqual(own?.title, "Lunch")
        XCTAssertEqual(own?.doneStep, 2)
        XCTAssertEqual(own?.isRoutine, false)
        XCTAssertTrue(payload.hasSteps(lunch))
        XCTAssertEqual(payload.steps(for: routineBlock)?.name, "Morning")
        // A block that only shares a routine's title does not open to the routine.
        XCTAssertNil(payload.steps(for: plain))
        XCTAssertFalse(payload.hasSteps(plain))
        // Block entries stay out of "Your routines" and survive the cache.
        XCTAssertEqual(payload.active.map(\.name), ["Morning"])
        XCTAssertEqual(RoutinesPayload.fromCache(payload.cacheData()), payload)
    }

    func testATickShowsAtOnceIsQueuedAndGivesWayOnceTheServerAgrees() throws {
        let payload = try decode()
        let store = RoutinesStore(payload: payload)
        var sent: [ActionDraft] = []
        store.perform = { sent.append($0) }
        let morning = payload.routines[0]
        XCTAssertTrue(store.isTicked(routine: "Morning", day: "2027-01-12", step: 2)) // from the server
        XCTAssertFalse(store.isTicked(routine: "Morning", day: "2027-01-12", step: 1))

        store.toggle(routine: morning, day: "2027-01-12", step: 1)
        XCTAssertTrue(store.isTicked(routine: "Morning", day: "2027-01-12", step: 1))
        XCTAssertEqual(store.tickedCount(morning, day: "2027-01-12"), 2)
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent[0].type, "tick_routine_step")
        XCTAssertEqual(sent[0].data["step"] as? Int, 1)
        XCTAssertEqual(sent[0].data["done"] as? Bool, true)
        XCTAssertEqual(sent[0].data["text"] as? String, "Glass of water")

        // A sync that has not seen it yet keeps the local tick; one that has drops it.
        store.serverUpdate(payload)
        XCTAssertTrue(store.isTicked(routine: "Morning", day: "2027-01-12", step: 1))
        var agreed = payload
        agreed.runs[0].steps.append(RoutineStepTick(step: 1, done: true))
        store.serverUpdate(agreed)
        XCTAssertTrue(store.localTicks.isEmpty)
        XCTAssertTrue(store.isTicked(routine: "Morning", day: "2027-01-12", step: 1))
    }

    func testARefusedTickComesOffUnlessALaterOneIsStillQueued() throws {
        let payload = try decode()
        let store = RoutinesStore(payload: payload)
        var sent: [ActionDraft] = []
        store.perform = { sent.append($0) }
        let morning = payload.routines[0]
        store.toggle(routine: morning, day: "2027-01-12", step: 1)
        store.toggle(routine: morning, day: "2027-01-12", step: 2)
        store.refused(sent[0], later: [sent[1]])
        XCTAssertFalse(store.isTicked(routine: "Morning", day: "2027-01-12", step: 1), "the server has it unticked")
        XCTAssertFalse(store.isTicked(routine: "Morning", day: "2027-01-12", step: 2), "the other step is untouched")

        store.toggle(routine: morning, day: "2027-01-12", step: 1)
        store.toggle(routine: morning, day: "2027-01-12", step: 1)
        store.toggle(routine: morning, day: "2027-01-12", step: 1)
        store.refused(sent[2], later: [sent[3], sent[4]])
        XCTAssertTrue(store.isTicked(routine: "Morning", day: "2027-01-12", step: 1), "the last tick has not been answered")
        store.refused(ActionDraft(type: "tick_block", data: ["block_id": "b"]), later: [])
        XCTAssertEqual(store.localTicks.count, 2)
    }

    func testAddARoutineIsOfferedOnlyWhenEveryRoutineHolds() throws {
        var payload = try decode()
        XCTAssertTrue(RoutinesStore.addLine(payload).contains("Evening (5 of 14 days so far)"))
        payload.canAdd = true
        payload.short = []
        XCTAssertTrue(RoutinesStore.addLine(payload).hasPrefix("Every routine is holding"))
        XCTAssertTrue(RoutinesStore.addLine(.empty).hasPrefix("No routines yet"))
    }

    func testCountsArePlain() {
        XCTAssertEqual(RoutineRate(historyDays: 20, due: 14, done: 12, held: true).countLine,
                       "Done 12 of the Last 14 Days It Was Due")
        XCTAssertEqual(RoutineRate(historyDays: 5, due: 5, done: 4, held: false).countLine,
                       "Day 6 of 14 · Done 4 of 5 So Far")
    }
}
