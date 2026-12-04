import XCTest
import SwiftData
@testable import Invictus

private final class GymTestClock {
    var now = Date()
}

/// Night 10: the gym payload, the phone's session store, and an offline session reaching the
/// fixture server once. Everything here is invented.
@MainActor
final class GymTests: XCTestCase {
    private func decodeSnake(_ object: [String: Any]) throws -> GymPayload {
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(GymPayload.self, from: data)
    }

    private func fixturePayload() throws -> GymPayload {
        try decodeSnake(FixtureGym().payload(today: DayKey.key(for: Date())))
    }

    private func split(_ payload: GymPayload, _ name: String) throws -> GymSplit {
        try XCTUnwrap(payload.split(named: name), "no split \(name)")
    }

    // MARK: - Payload

    func testPayloadDecodesFromTheServerShape() throws {
        let payload = try fixturePayload()
        XCTAssertEqual(payload.splits.map(\.name), ["Push", "Pull", "Legs", "Arms and core"])
        XCTAssertEqual(payload.todaySplit, "Push")
        XCTAssertNil(payload.tomorrowSplit)
        XCTAssertNil(payload.session)

        let push = try split(payload, "Push")
        XCTAssertEqual(push.groups.map(\.name), ["Chest", "Triceps"])
        XCTAssertEqual(push.slots.count, 3)
        let pick = push.slots[1]
        XCTAssertTrue(pick.isPickOne)
        XCTAssertEqual(pick.options, ["Machine incline press", "Dumbbell incline press"])
        XCTAssertEqual(pick.repsLow, 8)
        XCTAssertEqual(pick.repsHigh, 10)

        let row = try XCTUnwrap(payload.exercises["Cable row"])
        XCTAssertEqual(row.weight, 50)
        XCTAssertEqual(row.step, 2.5)
        XCTAssertEqual(row.history.count, 2)
        XCTAssertEqual(row.history.first?.sets.count, 3)
        XCTAssertEqual(row.trend.count, 2)
        XCTAssertEqual(row.best?.reps, 10)
        XCTAssertEqual(row.suggestion?.weight, 52.5)
        XCTAssertEqual(row.suggestion?.reps, 8)
        XCTAssertEqual(row.suggestion?.asksForDecision, true)

        let chin = try XCTUnwrap(payload.exercises["Weighted chin-up"])
        XCTAssertNil(chin.weight)
        XCTAssertEqual(chin.suggestion?.asksForDecision, false)
    }

    func testAGapSlotShowsThreeSets() throws {
        let legs = try split(try fixturePayload(), "Legs")
        let gap = legs.slots[0]
        XCTAssertFalse(gap.given)
        XCTAssertNil(gap.sets)
        XCTAssertEqual(gap.plannedSets, 3)
    }

    func testOneBadItemIsSkippedNotTheWholeObject() throws {
        var body = FixtureGym().payload(today: "2027-01-07")
        var splits = body["splits"] as? [[String: Any]] ?? []
        splits.append(["id": 7, "name": NSNull()])
        body["splits"] = splits
        var exercises = body["exercises"] as? [String: Any] ?? [:]
        exercises["Broken"] = "not an object"
        body["exercises"] = exercises
        let payload = try decodeSnake(body)
        XCTAssertEqual(payload.splits.count, 4)
        XCTAssertEqual(payload.exercises.count, 10)
    }

    func testCacheRoundTrip() throws {
        let payload = try fixturePayload()
        let back = GymPayload.fromCache(payload.cacheData())
        XCTAssertEqual(back, payload)
        XCTAssertEqual(GymPayload.fromCache(nil), .empty)
        XCTAssertEqual(GymPayload.fromCache(Data("junk".utf8)), .empty)
    }

    func testFormat() {
        XCTAssertEqual(GymFormat.number(62.5), "62.5")
        XCTAssertEqual(GymFormat.number(60), "60")
        XCTAssertNil(GymFormat.weight(nil))
        XCTAssertEqual(GymFormat.weight(22.5), "22.5 kg")
    }

    // MARK: - Store

    func testNextSlotAndDoneCount() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        var sent: [ActionDraft] = []
        gym.perform = { sent.append($0) }
        let push = try split(payload, "Push")

        XCTAssertEqual(gym.defaultSplit, "Push")
        XCTAssertFalse(gym.isRunning)
        XCTAssertEqual(gym.nextSlot(push)?.slot.key, "Barbell floor press")
        XCTAssertEqual(gym.doneCount(push), 0)

        for n in 1...3 {
            gym.log(exercise: "Barbell floor press", setNo: n, reps: 5, weight: 60, split: "Push")
        }
        XCTAssertTrue(gym.isRunning)
        XCTAssertEqual(gym.doneCount(push), 1)
        XCTAssertEqual(gym.nextSlot(push)?.slot.options.first, "Machine incline press")
        // One start, then three sets.
        XCTAssertEqual(sent.map(\.type), ["start_gym_session", "log_set", "log_set", "log_set"])

        // Correcting a set replaces it, not adds one.
        gym.log(exercise: "Barbell floor press", setNo: 2, reps: 4, weight: 60, split: "Push")
        XCTAssertEqual(gym.loggedSets("Barbell floor press", split: "Push").map(\.reps), [5, 4, 5])
        // Another split shows nothing logged.
        XCTAssertTrue(gym.loggedSets("Barbell floor press", split: "Pull").isEmpty)

        gym.clear(exercise: "Barbell floor press", setNo: 3, split: "Push")
        XCTAssertEqual(gym.doneCount(push), 0)
        XCTAssertTrue(sent.last?.data["reps"] is NSNull)
    }

    func testSwapPicksTheOtherOption() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        let slot = try split(payload, "Push").slots[1]
        XCTAssertEqual(gym.chosen(slot), "Machine incline press")
        gym.swap(slot: slot, to: "Dumbbell incline press", split: "Push")
        XCTAssertEqual(gym.chosen(slot), "Dumbbell incline press")
        // Not one of the options: ignored.
        gym.swap(slot: slot, to: "Cable row", split: "Push")
        XCTAssertEqual(gym.chosen(slot), "Dumbbell incline press")
    }

    func testStartingAnotherSplitEndsTheFirst() throws {
        let gym = GymStore(container: nil)
        gym.serverUpdate(try fixturePayload())
        var sent: [String] = []
        gym.perform = { sent.append($0.type) }
        let first = gym.start(split: "Push")
        XCTAssertEqual(gym.start(split: "Push"), first, "same split: same session")
        let second = gym.start(split: "Pull")
        XCTAssertNotEqual(second, first)
        XCTAssertEqual(gym.session?.split, "Pull")
        XCTAssertEqual(sent, ["start_gym_session", "end_gym_session", "start_gym_session"])
        gym.end()
        XCTAssertFalse(gym.isRunning)
    }

    func testTargetUsesTheSuggestionThenAcceptMovesTheWeight() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        var sent: [ActionDraft] = []
        gym.perform = { sent.append($0) }
        let slot = try split(payload, "Pull").slots[0]

        let before = gym.target(for: slot, exercise: "Cable row")
        XCTAssertEqual(before.reps, 8)
        XCTAssertEqual(before.weight, 50)

        gym.acceptTarget(exercise: "Cable row", weight: 52.5, reps: 8)
        XCTAssertEqual(gym.target(for: slot, exercise: "Cable row").weight, 52.5)
        XCTAssertEqual(gym.exercise("Cable row").suggestion?.asksForDecision, false)
        XCTAssertEqual(sent.map(\.type), ["set_next_target"])
        XCTAssertEqual(sent.first?.data["weight"] as? Double, 52.5)
    }

    func testMissingExerciseIsAPlaceholder() {
        let gym = GymStore(container: nil)
        let ex = gym.exercise("Nothing like this")
        XCTAssertTrue(ex.missing)
        XCTAssertEqual(ex.name, "Nothing like this")
    }

    func testLocalSessionSurvivesARelaunch() throws {
        let container = try makeContainer(inMemory: true)
        let gym = GymStore(container: container)
        gym.serverUpdate(try fixturePayload())
        gym.log(exercise: "Cable curl", setNo: 1, reps: 8, weight: 15, split: "Pull")
        let again = GymStore(container: container)
        XCTAssertEqual(again.session?.id, gym.session?.id)
        XCTAssertEqual(again.loggedSets("Cable curl", split: "Pull").map(\.reps), [8])
    }

    // MARK: - Offline session, synced once

    func testOfflineSessionReachesTheServerOnce() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let container = try makeContainer(inMemory: true)
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let clock = GymTestClock()
        let engine = SyncEngine(container: container, api: api, now: { clock.now })
        let gym = GymStore(container: container)
        engine.onGym = { gym.serverUpdate($0) }
        gym.perform = { draft in _ = try? engine.queue.enqueue(draft) }

        await engine.syncNow()
        XCTAssertEqual(gym.payload.splits.count, 4)

        // In the basement: a whole exercise logged with no signal.
        server.goOffline()
        for n in 1...3 {
            gym.log(exercise: "Cable row", setNo: n, reps: 10, weight: 52.5, split: "Pull")
        }
        gym.log(exercise: "Cable row", setNo: 3, reps: 9, weight: 52.5, split: "Pull")
        gym.end()
        await engine.syncNow()
        XCTAssertTrue(engine.isOffline)
        XCTAssertEqual(server.gymAppliedCount, 0)
        XCTAssertEqual(gym.loggedSets("Cable row", split: "Pull").count, 3, "the phone keeps the sets")

        // Signal again: everything arrives, each set once.
        server.goOnline()
        clock.now = clock.now.addingTimeInterval(3)
        await engine.syncNow(force: true)
        XCTAssertEqual(try engine.queue.pending().count, 0)
        let stored = server.gymSets(exercise: "Cable row")
        XCTAssertEqual(stored.count, 3)
        XCTAssertEqual(stored.compactMap { $0["set_no"] as? Int }.sorted(), [1, 2, 3])
        XCTAssertEqual(stored.first { ($0["set_no"] as? Int) == 3 }?["reps"] as? Int, 9)
        // start + 4 log_set + end
        XCTAssertEqual(server.gymAppliedCount, 6)

        // Another sync sends nothing again.
        let before = server.actionRequestCount
        await engine.syncNow(force: true)
        XCTAssertEqual(server.actionRequestCount, before)
        XCTAssertEqual(server.gymAppliedCount, 6)

        // The server saw it ended, so the phone's copy is cleared and the server's shows.
        XCTAssertNil(gym.local)
        XCTAssertEqual(gym.session?.sets.count, 3)
        XCTAssertFalse(gym.isRunning)
    }
}
