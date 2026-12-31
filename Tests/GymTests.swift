import XCTest
import SwiftData
import SwiftUI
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
        XCTAssertEqual(row.warmup, GymWarmup(weight: 30, reps: 6))

        let chin = try XCTUnwrap(payload.exercises["Weighted chin-up"])
        XCTAssertNil(chin.weight)
        XCTAssertNil(chin.warmup)
        XCTAssertEqual(chin.suggestion?.asksForDecision, false)
    }

    func testWarmupLine() throws {
        XCTAssertEqual(GymFormat.warmup(GymWarmup(weight: 45, reps: 6)), "Warm-Up: 1 × 6 at 45 kg")
        XCTAssertEqual(GymFormat.warmup(GymWarmup(weight: nil, reps: 4)), "Warm-Up: 1 × 4 at Bodyweight")
        XCTAssertNil(GymFormat.warmup(GymWarmup(weight: nil, reps: nil)))
        XCTAssertNil(GymFormat.warmup(nil))
        // The server's own shape, and an older server that sends no warm-up.
        let sent = try decodeSnake(["splits": [], "exercises": [
            "A": ["name": "A", "warmup": ["weight": 17.5, "reps": 6]],
            "B": ["name": "B", "warmup": ["weight": NSNull(), "reps": 4]],
            "C": ["name": "C"],
        ]])
        XCTAssertEqual(sent.exercises["A"]?.warmup, GymWarmup(weight: 17.5, reps: 6))
        XCTAssertEqual(sent.exercises["B"]?.warmup, GymWarmup(weight: nil, reps: 4))
        XCTAssertNil(sent.exercises["C"]?.warmup)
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

    func testSplitsNamedByLetterTakeTheirColourFromTheirPlace() {
        // Since 6 Dec 2026 his splits are Day A, Day B, Day C: no name match, so the place in the
        // list decides, and every screen passes that place so a day keeps one colour throughout.
        XCTAssertEqual(GymAccent.color(for: "Day A", index: 0), Tokens.Gym.push)
        XCTAssertEqual(GymAccent.color(for: "Day B", index: 1), Tokens.Gym.pull)
        XCTAssertEqual(GymAccent.color(for: "Day C", index: 2), Tokens.Gym.legs)
        XCTAssertEqual(GymAccent.color(for: "Pull", index: 0), Tokens.Gym.pull)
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
        // Every set was at the top last time: the step up counts at once, he is not asked.
        XCTAssertEqual(before.reps, 8)
        XCTAssertEqual(before.weight, 52.5)

        gym.acceptTarget(exercise: "Cable row", weight: 52.5, reps: 8)
        XCTAssertEqual(gym.target(for: slot, exercise: "Cable row").weight, 52.5)
        XCTAssertEqual(gym.target(for: slot, exercise: "Cable row").reps, 8)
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

    // MARK: - Last time, the week, and the rest between sets

    /// The server's history holds the session being logged too, and last time is not today.
    func testLastTimePassesOverTodaysSets() throws {
        let clock = GymTestClock()
        clock.now = try XCTUnwrap(ISOTime.parse("2027-01-13T12:00:00Z")) // a Wednesday
        let past = GymHistorySession(sessionId: "past", day: "2027-01-10", sets: [
            GymHistorySet(setNo: 1, reps: 10, weight: 50), GymHistorySet(setNo: 2, reps: 9, weight: 50),
        ])
        var payload = try fixturePayload()
        payload.exercises["Cable row"]?.history = [past]
        let gym = GymStore(container: nil, now: { clock.now })
        gym.serverUpdate(payload)
        XCTAssertEqual(gym.lastTime("Cable row"), past)
        XCTAssertNil(gym.lastTime("Cable curl"))

        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 52.5, split: "Pull")
        let id = try XCTUnwrap(gym.session?.id)
        payload.exercises["Cable row"]?.history = [
            GymHistorySession(sessionId: id, day: "2027-01-13", sets: [GymHistorySet(setNo: 1, reps: 8, weight: 52.5)]), past,
        ]
        gym.serverUpdate(payload)
        XCTAssertEqual(gym.lastTime("Cable row"), past)
        // Also once a second split has replaced it.
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 5, weight: 60, split: "Push")
        XCTAssertEqual(gym.lastTime("Cable row"), past)
    }

    func testLastTimeInWords() {
        let past = GymHistorySession(sessionId: "a", day: "2027-01-10", sets: [
            GymHistorySet(setNo: 1, reps: 8, weight: 28), GymHistorySet(setNo: 2, reps: 7, weight: 28),
        ])
        XCTAssertEqual(GymFormat.lastTime(past, unit: "kg"), "Last Time 8, 7 at 28 kg")
        XCTAssertEqual(GymFormat.lastTime(past, setNo: 2, unit: "kg"), "Last Time 7 at 28 kg")
        XCTAssertNil(GymFormat.lastTime(past, setNo: 3, unit: "kg"))
        XCTAssertNil(GymFormat.lastTime(nil, unit: "kg"))
        let body = GymHistorySession(sessionId: "b", day: "2027-01-10", sets: [GymHistorySet(setNo: 1, reps: 4, weight: nil)])
        XCTAssertEqual(GymFormat.lastTime(body, unit: "kg"), "Last Time 4 Reps")
        XCTAssertEqual(GymFormat.day("2027-01-10"), "Sun 10 Jan")
    }

    /// Monday to today, a day once, with today's own as soon as a set is logged.
    func testSessionsThisWeek() throws {
        let clock = GymTestClock()
        clock.now = try XCTUnwrap(ISOTime.parse("2027-01-13T12:00:00Z")) // a Wednesday
        func point(_ day: String) -> GymTrendPoint { GymTrendPoint(day: day, top: 50, reps: 8, e1rm: 60) }
        var payload = try fixturePayload()
        for name in payload.exercises.keys { payload.exercises[name]?.trend = [] }
        payload.exercises["Cable row"]?.trend = [point("2027-01-08"), point("2027-01-10"), point("2027-01-11")]
        payload.exercises["Cable curl"]?.trend = [point("2027-01-11")]
        let gym = GymStore(container: nil, now: { clock.now })
        XCTAssertEqual(gym.sessionsThisWeek, 0)
        gym.serverUpdate(payload)
        XCTAssertEqual(gym.sessionsThisWeek, 1, "Sunday was last week, and Monday counts once")
        gym.start(split: "Pull")
        XCTAssertEqual(gym.sessionsThisWeek, 1, "nothing logged in it yet")
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        XCTAssertEqual(gym.sessionsThisWeek, 2)
        payload.exercises["Cable row"]?.trend.append(point("2027-01-13"))
        gym.serverUpdate(payload)
        XCTAssertEqual(gym.sessionsThisWeek, 2, "the server's copy of today is the same day")

        XCTAssertEqual(GymFormat.monday(of: "2027-01-11"), "2027-01-11")
        XCTAssertEqual(GymFormat.monday(of: "2027-01-17"), "2027-01-11")
        XCTAssertEqual([0, 1, 2].map(GymFormat.week),
                       ["0 of 3 This Week", "1 of 3 This Week", "2 of 3 This Week"])
    }

    func testWhatIsNextAfterASet() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        let pull = try split(payload, "Pull")
        let row = pull.slots[0]
        gym.log(exercise: "Cable row", setNo: 2, reps: 8, weight: 50, split: "Pull")
        XCTAssertEqual(gym.whatIsNext(after: row, in: pull), "Set 1 of Cable row")
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        XCTAssertEqual(gym.whatIsNext(after: row, in: pull), "Set 3 of Cable row")
        let next = try XCTUnwrap(gym.nextSet(after: row, in: pull))
        XCTAssertEqual(next.setNo, 3)
        XCTAssertEqual(next.slot, row.key)
        XCTAssertTrue(next.load.hasPrefix("50 kg × "), "the weight he has just lifted: \(next.load)")
        gym.log(exercise: "Cable row", setNo: 3, reps: 8, weight: 50, split: "Pull")
        XCTAssertEqual(gym.whatIsNext(after: row, in: pull), "Weighted chin-up")
        for slot in pull.slots.dropFirst() {
            for setNo in 1...slot.plannedSets { gym.log(exercise: gym.chosen(slot), setNo: setNo, reps: 4, weight: nil, split: "Pull") }
        }
        XCTAssertNil(gym.whatIsNext(after: row, in: pull))

        XCTAssertTrue(gym.isTraining(pull))
        XCTAssertFalse(gym.isTraining(try split(payload, "Push")))
        gym.end()
        XCTAssertFalse(gym.isTraining(pull), "a set filled in after Finish starts no rest")
    }

    func testRestCountsDownAndKeepsTheLengthHeGivesAnExercise() {
        let clock = GymTestClock()
        let rest = GymRestTimer(defaults: nil, systemFeatures: false, now: { clock.now })
        let began = clock.now
        rest.start(exercise: "Cable row", setNo: 1, next: "Set 2 of Cable row")
        XCTAssertEqual(rest.rest?.secondsLeft(at: began), 120)
        XCTAssertEqual(rest.rest?.secondsLeft(at: began.addingTimeInterval(30.5)), 90)
        XCTAssertEqual(rest.rest?.isOver(at: began.addingTimeInterval(119)), false)
        XCTAssertEqual(rest.rest?.isOver(at: began.addingTimeInterval(120)), true)

        rest.change(by: 15)
        rest.change(by: 15)
        XCTAssertEqual(rest.rest?.secondsLeft(at: began), 150)
        rest.start(exercise: "Cable curl", setNo: 1, next: "Set 2 of Cable curl")
        XCTAssertEqual(rest.rest?.seconds, 120, "each exercise has its own")
        rest.start(exercise: "Cable row", setNo: 2, next: "Set 3 of Cable row")
        XCTAssertEqual(rest.rest?.seconds, 150)

        for _ in 0..<20 { rest.change(by: -15) }
        XCTAssertEqual(rest.rest?.seconds, 15, "never under 15 seconds")
        clock.now = clock.now.addingTimeInterval(60)
        rest.change(by: 15)
        XCTAssertEqual(rest.rest?.seconds, 15, "an ended rest is not made longer")
    }

    func testRestStopsWithItsSetAndTheLastOne() {
        let rest = GymRestTimer(defaults: nil, systemFeatures: false)
        rest.start(exercise: "Cable row", setNo: 2, next: "Set 3 of Cable row")
        rest.setCleared(exercise: "Cable row", setNo: 1)
        XCTAssertNotNil(rest.rest)
        rest.setCleared(exercise: "Cable row", setNo: 2)
        XCTAssertNil(rest.rest)
        rest.start(exercise: "Cable row", setNo: 2, next: "Set 3 of Cable row")
        rest.start(exercise: "Cable row", setNo: 3, next: nil)
        XCTAssertNil(rest.rest, "the split is done")
        rest.setNext("Cable curl")
        XCTAssertNil(rest.rest, "nothing to rename")
        rest.start(exercise: "Cable row", setNo: 3, next: "Weighted chin-up")
        rest.setNext("Cable curl")
        XCTAssertEqual(rest.rest?.next, "Cable curl")
        rest.setNext(nil)
        XCTAssertEqual(rest.rest?.next, "Cable curl")
    }

    func testRestSurvivesARelaunchUntilItIsLongOver() throws {
        let suite = "gym-rest-tests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let clock = GymTestClock()
        let first = GymRestTimer(defaults: defaults, systemFeatures: false, now: { clock.now })
        first.start(exercise: "Cable row", setNo: 1, next: "Set 2 of Cable row")
        first.change(by: 15)
        clock.now = clock.now.addingTimeInterval(60)
        let again = GymRestTimer(defaults: defaults, systemFeatures: false, now: { clock.now })
        XCTAssertEqual(again.rest, first.rest)
        XCTAssertEqual(again.length(for: "Cable row"), 135)
        clock.now = clock.now.addingTimeInterval(3600)
        XCTAssertNil(GymRestTimer(defaults: defaults, systemFeatures: false, now: { clock.now }).rest)
    }

    func testRestInWords() {
        XCTAssertEqual([0, 9, 60, 105, 600].map(GymRestTimer.clock), ["0:00", "0:09", "1:00", "1:45", "10:00"])
        XCTAssertEqual(GymRestTimer.spoken(105), "1 minute 45 seconds")
        XCTAssertEqual(GymRestTimer.spoken(120), "2 minutes")
        XCTAssertEqual(GymRestTimer.spoken(1), "1 second")
        XCTAssertEqual(GymRestTimer.spoken(0), "0 seconds")
    }

    // MARK: - A choice is only a choice (bug hunt, 23 Dec)

    func testChoosingANameNeverStartsOrEndsASession() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        var sent: [ActionDraft] = []
        gym.perform = { sent.append($0) }
        let slot = try split(payload, "Push").slots[1]

        // At home, nothing running.
        gym.swap(slot: slot, to: "Dumbbell incline press", split: "Push")
        XCTAssertEqual(gym.chosen(slot), "Dumbbell incline press")
        XCTAssertNil(gym.session)
        XCTAssertEqual(sent.map(\.type), [])

        // In the middle of Pull, looking at Push.
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        let pull = try XCTUnwrap(gym.session?.id)
        gym.swap(slot: slot, to: "Machine incline press", split: "Push")
        gym.swap(slot: slot, to: "Dumbbell incline press", split: "Push")
        XCTAssertEqual(gym.session?.id, pull)
        XCTAssertTrue(gym.isRunning)
        XCTAssertEqual(sent.map(\.type), ["start_gym_session", "log_set"], "Pull's own, nothing of Push")

        // The first set on Push starts it, and the choice goes along once.
        gym.log(exercise: "Dumbbell incline press", setNo: 1, reps: 8, weight: 20, split: "Push")
        gym.log(exercise: "Dumbbell incline press", setNo: 2, reps: 8, weight: 20, split: "Push")
        let push = try XCTUnwrap(gym.session?.id)
        XCTAssertEqual(sent.dropFirst(2).map(\.type),
                       ["end_gym_session", "start_gym_session", "log_set", "swap_exercise", "log_set"])
        XCTAssertEqual(sent[5].data["session_id"] as? String, push)
        XCTAssertEqual(sent[5].data["slot"] as? String, slot.key)
        XCTAssertEqual(sent[5].data["exercise"] as? String, "Dumbbell incline press")
        XCTAssertEqual(gym.chosen(slot), "Dumbbell incline press")
    }

    func testTappingTheChosenNameDoesNothing() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        var sent: [ActionDraft] = []
        gym.perform = { sent.append($0) }
        let slot = try split(payload, "Push").slots[1]
        gym.swap(slot: slot, to: gym.chosen(slot), split: "Push")
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 5, weight: 60, split: "Push")
        gym.swap(slot: slot, to: gym.chosen(slot), split: "Push")
        XCTAssertEqual(sent.map(\.type), ["start_gym_session", "log_set"])
        // With a session there, the other name is sent at once.
        gym.swap(slot: slot, to: "Dumbbell incline press", split: "Push")
        XCTAssertEqual(sent.last?.type, "swap_exercise")
    }

    func testAWaitingChoiceSurvivesARelaunchAndEndsWithItsDay() throws {
        let container = try makeContainer(inMemory: true)
        let clock = GymTestClock()
        clock.now = try XCTUnwrap(ISOTime.parse("2027-01-12T12:00:00Z"))
        let payload = try fixturePayload()
        let slot = try split(payload, "Push").slots[1]
        let gym = GymStore(container: container, now: { clock.now })
        gym.serverUpdate(payload)
        gym.swap(slot: slot, to: "Dumbbell incline press", split: "Push")
        let again = GymStore(container: container, now: { clock.now })
        XCTAssertEqual(again.chosen(slot), "Dumbbell incline press")

        XCTAssertEqual(again.today, "2027-01-12")
        clock.now = clock.now.addingTimeInterval(24 * 3600)
        XCTAssertEqual(again.today, "2027-01-13", "the Gym tab forgets the split he picked when this changes")
        XCTAssertEqual(again.chosen(slot), "Machine incline press")
        var sent: [String] = []
        again.perform = { sent.append($0.type) }
        again.log(exercise: "Barbell floor press", setNo: 1, reps: 5, weight: 60, split: "Push")
        XCTAssertEqual(sent, ["start_gym_session", "log_set"])
    }

    /// Saved by the version before: no choices in it.
    func testAStateSavedBeforeChoicesCouldWaitStillReads() throws {
        let saved = try JSONDecoder().decode(LocalGymState.self, from: Data(#"{"earlier":[]}"#.utf8))
        XCTAssertNil(saved.waiting)
        XCTAssertEqual(saved.earlier, [])
    }

    // MARK: - Two splits in one day (testers, 5 Dec: saved sets vanished after switching split)

    func testSetsStayWhenAnotherSplitIsLogged() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        let push = try split(payload, "Push")
        let pull = try split(payload, "Pull")

        for n in 1...3 { gym.log(exercise: "Barbell floor press", setNo: n, reps: 5, weight: 60, split: "Push") }
        gym.end()
        for n in 1...3 { gym.log(exercise: "Cable row", setNo: n, reps: 8, weight: 52.5, split: "Pull") }

        XCTAssertEqual(gym.loggedSets("Barbell floor press", split: "Push").map(\.reps), [5, 5, 5],
                       "Push keeps its sets while Pull is logged")
        XCTAssertEqual(gym.doneCount(push), 1)
        XCTAssertEqual(gym.doneCount(pull), 1)

        // Back on Push for another exercise: neither split loses a set.
        gym.log(exercise: "Cable pushdown", setNo: 1, reps: 10, weight: 25, split: "Push")
        XCTAssertEqual(gym.loggedSets("Cable row", split: "Pull").map(\.weight), [52.5, 52.5, 52.5])
        XCTAssertEqual(gym.loggedSets("Barbell floor press", split: "Push").count, 3)
        XCTAssertEqual(gym.loggedSets("Cable pushdown", split: "Push").count, 1)
        XCTAssertEqual(gym.doneCount(push), 1)
        XCTAssertEqual(gym.doneCount(pull), 1)

        // Clearing a set logged in the earlier Push session takes it away.
        gym.clear(exercise: "Barbell floor press", setNo: 3, split: "Push")
        XCTAssertEqual(gym.loggedSets("Barbell floor press", split: "Push").map(\.setNo), [1, 2])
    }

    func testEarlierSplitSurvivesARelaunch() throws {
        let container = try makeContainer(inMemory: true)
        let gym = GymStore(container: container)
        gym.serverUpdate(try fixturePayload())
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 5, weight: 60, split: "Push")
        gym.end()
        gym.log(exercise: "Cable curl", setNo: 1, reps: 8, weight: 15, split: "Pull")
        let again = GymStore(container: container)
        XCTAssertEqual(again.loggedSets("Barbell floor press", split: "Push").map(\.reps), [5])
        XCTAssertEqual(again.loggedSets("Cable curl", split: "Pull").map(\.reps), [8])
    }

    func testSetsStayAfterSyncsAndShowInLastSessions() async throws {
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
        let push = try split(gym.payload, "Push")

        for n in 1...3 { gym.log(exercise: "Barbell floor press", setNo: n, reps: 5, weight: 60, split: "Push") }
        gym.end()
        clock.now = clock.now.addingTimeInterval(3)
        await engine.syncNow(force: true)
        for n in 1...3 { gym.log(exercise: "Cable row", setNo: n, reps: 8, weight: 52.5, split: "Pull") }
        clock.now = clock.now.addingTimeInterval(3)
        await engine.syncNow(force: true)
        gym.end()
        clock.now = clock.now.addingTimeInterval(3)
        await engine.syncNow(force: true)
        XCTAssertEqual(try engine.queue.pending().count, 0)

        XCTAssertEqual(gym.doneCount(push), 1, "Push still shows its exercise done after Pull was logged and synced")
        XCTAssertEqual(gym.loggedSets("Barbell floor press", split: "Push").count, 3)
        XCTAssertEqual(gym.loggedSets("Cable row", split: "Pull").count, 3)
        // Today's sets lead "Last sessions", as on the real server.
        XCTAssertEqual(gym.exercise("Cable row").history.first?.sets.map(\.weight), [52.5, 52.5, 52.5])
        XCTAssertEqual(gym.exercise("Barbell floor press").history.first?.sets.map(\.reps), [5, 5, 5])
    }

    func testAnExerciseWithNoHistorySuggestsThePlansReps() throws {
        let payload = try fixturePayload()
        // The split says 3 x 5: the suggestion carries the 5, as the real server's does.
        XCTAssertEqual(payload.exercises["Barbell floor press"]?.suggestion?.reps, 5)
        // No weight in the note: the reason does not talk about "the note's weight".
        let chin = try XCTUnwrap(payload.exercises["Weighted chin-up"]?.suggestion)
        XCTAssertFalse(chin.reason.contains("note's weight"), chin.reason)
    }

    func testTheChartSaysWhyThereIsNoLine() {
        func gap(_ all: Int, _ shown: Int) -> String? { GymProgressChart.gap(all: all, shown: shown, range: .weeks4) }
        XCTAssertEqual(gap(0, 0), "No sessions yet. The chart starts after the first.")
        XCTAssertEqual(gap(1, 0), "One session so far. The line starts after the next.")
        XCTAssertEqual(gap(5, 0), "No sessions in the last 4 weeks. A longer range shows the rest.")
        XCTAssertEqual(gap(5, 1), "One session in the last 4 weeks. A longer range shows the rest.")
        XCTAssertNil(gap(5, 2))

        let body = GymTrendPoint(day: "2027-01-10", top: nil, reps: 6, e1rm: nil)
        XCTAssertTrue(GymProgressChart.countsReps([body]))
        XCTAssertFalse(GymProgressChart.countsReps([body, GymTrendPoint(day: "2027-01-12", top: 5, reps: 6, e1rm: 6)]))
        XCTAssertFalse(GymProgressChart.countsReps([]))
    }

    func testOneRep() {
        XCTAssertEqual([1, 2].map(GymFormat.reps), ["1 Rep", "2 Reps"])
        XCTAssertEqual(GymFormat.setsLine([GymHistorySet(setNo: 1, reps: 1, weight: nil)], unit: "kg"), "1 Rep")
    }

    /// Most sets should need only Save: the weight stays as he loaded it, the reps follow last time.
    func testTheNextSetStartsOnTheWeightJustSaved() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        let slot = try split(payload, "Push").slots[0]
        XCTAssertEqual(gym.startValues(for: slot, setNo: 1, split: "Push"), GymSet(reps: 5, weight: 60))
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 6, weight: 61.25, split: "Push")
        XCTAssertEqual(gym.startValues(for: slot, setNo: 2, split: "Push"), GymSet(reps: 6, weight: 61.25), "as the set before, whatever a sync works out")
        XCTAssertEqual(gym.startValues(for: slot, setNo: 1, split: "Push"), GymSet(reps: 6, weight: 61.25))
        // Without a weight stays without one.
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 6, weight: nil, split: "Push")
        XCTAssertEqual(gym.startValues(for: slot, setNo: 2, split: "Push"), GymSet(reps: 6, weight: nil))
    }

    // MARK: - The order of the day, 31 Dec

    private func pairSplit(kind: GymBlock.Kind, canPair: Bool = false, rest: Int? = 90) -> GymSplit {
        var pair = GymGroup(name: "Pair", slots: [
            GymSlot(key: "curl", options: ["curl"], sets: 2, repsLow: 8, repsHigh: 12),
            GymSlot(key: "press", options: ["press"], sets: 3, repsLow: 8, repsHigh: 12),
        ])
        pair.block = GymBlock(title: "Pair", kind: kind, canPair: canPair, rest: rest)
        let last = GymGroup(name: "Core", slots: [GymSlot(key: "raise", options: ["raise"], sets: 1, repsLow: 8, repsHigh: 12)])
        return GymSplit(id: "x", name: "X", groups: [pair, last])
    }

    /// Every set in the order it comes, with the rest before the next one.
    private func walk(_ split: GymSplit, paired: Bool = false) -> [String] {
        var done: Set<GymSpot> = []
        var at = GymPlan.next(after: nil, in: split, paired: { _ in paired }, isDone: { done.contains($0) })
        var out: [String] = []
        while let now = at {
            done.insert(now)
            at = GymPlan.next(after: now, in: split, paired: { _ in paired }, isDone: { done.contains($0) })
            let rest = at.map { GymPlan.rest(after: now, before: $0, in: split, paired: { _ in paired }).map(String.init) ?? "?" }
            out.append("\(now.slot)\(now.setNo)" + (rest.map { " " + $0 } ?? ""))
        }
        return out
    }

    func testAPairGoesInTurnsWithTheRestAfterBoth() {
        XCTAssertEqual(walk(pairSplit(kind: .pair)), ["curl1 0", "press1 90", "curl2 0", "press2 90", "press3 90", "raise1"])
        XCTAssertEqual(walk(pairSplit(kind: .alternate)), ["curl1 90", "press1 90", "curl2 90", "press2 90", "press3 90", "raise1"])
    }

    func testTwoMachinesGoOneAtATimeUntilHePairsThem() {
        let split = pairSplit(kind: .alone, canPair: true)
        XCTAssertEqual(walk(split), ["curl1 90", "curl2 90", "press1 90", "press2 90", "press3 90", "raise1"])
        XCTAssertEqual(walk(split, paired: true).prefix(3), ["curl1 0", "press1 90", "curl2 0"])
        XCTAssertEqual(walk(pairSplit(kind: .alone, rest: nil)).first, "curl1 ?", "his note gives no rest")
    }

    func testStartingInTheMiddleStaysThereThenGoesBack() {
        let split = pairSplit(kind: .alone)
        var done: Set<GymSpot> = [GymSpot(slot: "press", setNo: 1)]
        func next(_ slot: String, _ setNo: Int) -> GymSpot? {
            done.insert(GymSpot(slot: slot, setNo: setNo))
            return GymPlan.next(after: GymSpot(slot: slot, setNo: setNo), in: split, paired: { _ in false }, isDone: { done.contains($0) })
        }
        XCTAssertEqual(next("press", 1), GymSpot(slot: "press", setNo: 2))
        XCTAssertEqual(next("press", 2), GymSpot(slot: "press", setNo: 3))
        XCTAssertEqual(next("press", 3), GymSpot(slot: "curl", setNo: 1), "the block's other exercise")
        XCTAssertEqual(next("raise", 1), GymSpot(slot: "curl", setNo: 1), "round to what was left at the start")
    }

    func testBlockDataDecodesAndSkippingMovesOn() throws {
        let container = try makeContainer(inMemory: true)
        let payload = try fixturePayload()
        let gym = GymStore(container: container)
        gym.serverUpdate(payload)
        let arms = try split(payload, "Arms and core")
        XCTAssertEqual(arms.groups[0].block, GymBlock(title: "Pair at the cable", kind: .pair, rest: 90, half: true))
        XCTAssertEqual(arms.slots[0].warmup, true)
        XCTAssertEqual(arms.slots[0].cues, ["Pulley at 2"])
        XCTAssertNil(arms.slots[2].warmup)
        XCTAssertEqual(payload.nextSplit, "Legs")
        XCTAssertEqual(payload.past.first?.setCount, 3)
        XCTAssertNotNil(try split(payload, "Pull").lastDay)

        XCTAssertEqual(gym.setCount(arms).all, 7)
        gym.skip(arms.slots[0], split: arms.name)
        gym.warmUp(arms.slots[1], split: arms.name)
        XCTAssertEqual(gym.nextSpot(in: arms), GymSpot(slot: "Cable pushdown", setNo: 1))
        XCTAssertEqual(gym.setCount(arms).all, 5)
        // Kept through a relaunch, and only on that split: Cable curl is on Pull too.
        let again = GymStore(container: container)
        XCTAssertTrue(again.isSkipped(arms.slots[0], split: arms.name))
        XCTAssertFalse(again.isSkipped(arms.slots[0], split: "Pull"))
        XCTAssertTrue(again.isWarmedUp(arms.slots[1], split: arms.name))
        again.skip(arms.slots[0], split: arms.name, false)
        XCTAssertEqual(again.nextSpot(in: arms), GymSpot(slot: "Cable curl", setNo: 1))
    }

    /// Finish, then on again: one workout, with its clock and its sets together.
    func testGoingOnAfterFinishIsTheSameWorkout() throws {
        let clock = GymTestClock()
        clock.now = try XCTUnwrap(ISOTime.parse("2027-01-13T12:00:00Z"))
        let payload = try fixturePayload()
        let gym = GymStore(container: nil, now: { clock.now })
        gym.serverUpdate(payload)
        var sent: [String] = []
        gym.perform = { sent.append($0.type) }
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 5, weight: 60, split: "Push")
        let id = gym.session?.id
        gym.end()
        clock.now = clock.now.addingTimeInterval(600)
        XCTAssertEqual(gym.start(split: "Push"), id)
        XCTAssertTrue(gym.isRunning)
        XCTAssertEqual(sent, ["start_gym_session", "log_set", "end_gym_session"], "the server reopens it with the next set")
        gym.end()
        clock.now = clock.now.addingTimeInterval(4 * 3600)
        XCTAssertNotEqual(gym.start(split: "Push"), id, "hours later is another workout")
    }

    func testCarryingOnGoesFromTheLastSetAndASwapLosesNothing() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        let push = try split(payload, "Push")
        gym.log(exercise: "Cable pushdown", setNo: 1, reps: 10, weight: 25, split: "Push")
        XCTAssertEqual(gym.nextSpot(in: push), GymSpot(slot: "Cable pushdown", setNo: 2), "not back to the top of the day")
        gym.log(exercise: "Machine incline press", setNo: 1, reps: 10, weight: 45, split: "Push")
        gym.swap(slot: push.slots[1], to: "Dumbbell incline press", split: "Push")
        XCTAssertEqual(gym.setCount(push).done, 2)
        XCTAssertEqual(gym.setCount(push).all, 10)
        XCTAssertEqual(GymRecapScreen.rows(push, gym: gym).map(\.name), ["Cable pushdown", "Machine incline press"])
        XCTAssertEqual(gym.isBusyElsewhere(than: "Pull"), "Push")
        XCTAssertNil(gym.isBusyElsewhere(than: "Push"))
    }

    func testMarksLastPastMidnightWhileHeTrains() throws {
        let clock = GymTestClock()
        clock.now = try XCTUnwrap(ISOTime.parse("2027-01-13T23:50:00Z"))
        let payload = try fixturePayload()
        let gym = GymStore(container: nil, now: { clock.now })
        gym.serverUpdate(payload)
        let push = try split(payload, "Push")
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 5, weight: 60, split: "Push")
        gym.skip(push.slots[1], split: "Push")
        clock.now = clock.now.addingTimeInterval(20 * 60)
        XCTAssertTrue(gym.isSkipped(push.slots[1], split: "Push"))
        gym.end()
        clock.now = clock.now.addingTimeInterval(24 * 3600)
        XCTAssertFalse(gym.isSkipped(push.slots[1], split: "Push"))
    }

    func testATakenMachineSwapsForTheSameMuscle() throws {
        let payload = try fixturePayload()
        let gym = GymStore(container: nil)
        gym.serverUpdate(payload)
        let pull = try split(payload, "Pull")
        XCTAssertEqual(gym.offers(for: pull.slots[0], in: pull), ["Cable row"], "the other back exercise is on the day already")
        let legs = try split(payload, "Push").slots[0]
        XCTAssertEqual(gym.offers(for: legs, in: pull), ["Barbell floor press", "Dumbbell incline press", "Machine incline press"])
    }

    func testWhatToLiftNextTime() throws {
        let slot = GymSlot(key: "a", options: ["a"], sets: 2, repsLow: 6, repsHigh: 8)
        func sets(_ all: (Int, Double?)...) -> [LocalGymSet] {
            all.enumerated().map { LocalGymSet(id: "\($0.offset)", exercise: "a", setNo: $0.offset + 1, reps: $0.element.0, weight: $0.element.1, at: Date()) }
        }
        let press = GymExercise(name: "a", equipment: "Dumbbell", step: 2)
        XCTAssertEqual(GymPlan.nextTime(slot: slot, exercise: press, sets: sets((8, 24), (8, 24))), .init(weight: 26, reps: 6, goesUp: true))
        XCTAssertEqual(GymPlan.nextTime(slot: slot, exercise: press, sets: sets((8, 24), (7, 24))), .init(weight: 24, reps: 8, goesUp: false))
        XCTAssertEqual(GymPlan.nextTime(slot: slot, exercise: press, sets: sets((8, 24))), .init(weight: 24, reps: 8, goesUp: false))
        XCTAssertNil(GymPlan.nextTime(slot: slot, exercise: press, sets: []))
        let machine = GymExercise(name: "a", equipment: "Machine")
        XCTAssertEqual(GymPlan.nextTime(slot: slot, exercise: machine, sets: sets((8, nil), (8, nil)))?.goesUp, false, "a weight he did not give")
        let belt = GymExercise(name: "a", equipment: "Bodyweight + weight", step: 1.25)
        XCTAssertEqual(GymPlan.nextTime(slot: slot, exercise: belt, sets: sets((8, nil), (8, nil)))?.weight, 1.25)
        let raise = GymExercise(name: "a", equipment: "Bodyweight")
        XCTAssertEqual(GymPlan.nextTime(slot: slot, exercise: raise, sets: sets((8, nil), (8, nil)))?.goesUp, false)
    }

    func testABestIsMoreThanEverBefore() {
        let past = [GymTrendPoint(day: "2027-01-01", top: 24, reps: 8, e1rm: nil), GymTrendPoint(day: "2027-01-04", top: 26, reps: 6, e1rm: nil)]
        func best(_ reps: Int, _ weight: Double?, trend: [GymTrendPoint]? = nil) -> Bool {
            GymPlan.isBest(GymSet(reps: reps, weight: weight), trend: trend ?? past, today: "2027-01-08", earlier: [])
        }
        XCTAssertTrue(best(3, 28))
        XCTAssertTrue(best(7, 26))
        XCTAssertFalse(best(6, 26))
        XCTAssertFalse(best(12, 24))
        XCTAssertFalse(best(6, 26, trend: []), "everything is new on the first day")
    }

    func testAPlannedRestIsForThatRestOnly() {
        let rest = GymRestTimer(defaults: nil, systemFeatures: false)
        rest.start(exercise: "Cable row", setNo: 1, next: "Set 2 of Cable row", planned: 90)
        rest.change(by: 15)
        XCTAssertEqual(rest.rest?.seconds, 105)
        XCTAssertEqual(rest.length(for: "Cable row"), 120)
        rest.start(exercise: "Cable row", setNo: 2, next: "Cable curl", planned: 0)
        XCTAssertNil(rest.rest, "straight on to the other one of a pair")
    }

    func testTypingANumber() {
        func type(_ keys: String, decimals: Bool = true) -> String {
            keys.reduce("") { GymKeypad.press(String($1), on: $0, decimals: decimals) }
        }
        XCTAssertEqual(type("23.75"), "23.75")
        XCTAssertEqual(type("23.755"), "23.75")
        XCTAssertEqual(type("2..5"), "2.5")
        XCTAssertEqual(type(".5"), "0.5")
        XCTAssertEqual(type("07"), "7")
        XCTAssertEqual(type("12⌫"), "1")
        XCTAssertEqual(type("1.2", decimals: false), "12")
        XCTAssertEqual(type("2000"), "200", "the server takes up to 1000 kg")
        XCTAssertNil(GymKeypad.number(""))
    }

    func testClockAndPlanInWords() {
        XCTAssertEqual([5, 247, 3750].map { GymFormat.clock($0) }, ["0:05", "4:07", "1:02:30"])
        let slot = GymSlot(key: "a", options: ["a"], sets: 2, repsLow: 6, repsHigh: 8)
        XCTAssertEqual(slot.range, "6 to 8 Reps")
        XCTAssertEqual(GymFormat.today(slot, GymSet(reps: 6, weight: 26), unit: "kg"), "2 × 6 at 26 kg")
        XCTAssertEqual(GymFormat.today(slot, GymSet(reps: 8, weight: nil), unit: "kg"), "2 × 8")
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

    // MARK: - Bug hunt, 23 Dec

    /// R1: a session he never finished must not take next week's sets.
    func testASessionLeftRunningEndsBeforeTheNextOne() throws {
        let clock = GymTestClock()
        let gym = GymStore(container: nil, now: { clock.now })
        gym.serverUpdate(try fixturePayload())
        var sent: [ActionDraft] = []
        gym.perform = { sent.append($0) }
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        let old = try XCTUnwrap(gym.session?.id)

        clock.now = clock.now.addingTimeInterval(7 * 24 * 3600)
        XCTAssertNil(gym.session)
        XCTAssertFalse(gym.isRunning)
        XCTAssertTrue(gym.loggedSets("Cable row", split: "Pull").isEmpty)

        gym.log(exercise: "Cable row", setNo: 1, reps: 10, weight: 50, split: "Pull")
        XCTAssertNotEqual(gym.session?.id, old)
        XCTAssertEqual(sent.map(\.type), ["start_gym_session", "log_set", "end_gym_session", "start_gym_session", "log_set"])
        XCTAssertEqual(sent[2].data["session_id"] as? String, old)
        XCTAssertEqual(gym.loggedSets("Cable row", split: "Pull").map(\.reps), [10])
    }

    /// R2: a set corrected after Finish stays in the finished session.
    func testACorrectionAfterFinishStaysInThatSession() throws {
        let gym = GymStore(container: nil)
        gym.serverUpdate(try fixturePayload())
        var sent: [ActionDraft] = []
        gym.perform = { sent.append($0) }
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        let id = try XCTUnwrap(gym.session?.id)
        gym.end()
        gym.log(exercise: "Cable row", setNo: 1, reps: 9, weight: 50, split: "Pull")
        XCTAssertEqual(gym.session?.id, id)
        XCTAssertFalse(gym.isRunning)
        XCTAssertEqual(gym.loggedSets("Cable row", split: "Pull").map(\.reps), [9])
        XCTAssertEqual(sent.map(\.type), ["start_gym_session", "log_set", "end_gym_session", "log_set"])

        // Also once another split runs: Pull's set goes to Pull, and Push keeps running.
        gym.log(exercise: "Barbell floor press", setNo: 1, reps: 5, weight: 60, split: "Push")
        gym.log(exercise: "Cable row", setNo: 1, reps: 7, weight: 50, split: "Pull")
        XCTAssertEqual(sent.last?.data["session_id"] as? String, id)
        XCTAssertEqual(gym.session?.split, "Push")
        XCTAssertTrue(gym.isRunning)
        XCTAssertEqual(gym.loggedSets("Cable row", split: "Pull").map(\.reps), [7])
    }

    /// Finished with no signal, and no sync before the next session a week later.
    func testASessionFinishedLastWeekDoesNotTakeTodaysSets() throws {
        let clock = GymTestClock()
        let gym = GymStore(container: nil, now: { clock.now })
        gym.serverUpdate(try fixturePayload())
        var sent: [ActionDraft] = []
        gym.perform = { sent.append($0) }
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        let old = try XCTUnwrap(gym.session?.id)
        gym.end()

        clock.now = clock.now.addingTimeInterval(7 * 24 * 3600)
        XCTAssertNil(gym.session)
        gym.log(exercise: "Cable row", setNo: 1, reps: 10, weight: 50, split: "Pull")
        XCTAssertNotEqual(gym.session?.id, old)
        XCTAssertEqual(sent.map(\.type), ["start_gym_session", "log_set", "end_gym_session", "start_gym_session", "log_set"])
        XCTAssertNotEqual(sent.last?.data["session_id"] as? String, old)
    }

    /// He pressed Start new day in the evening, then trained: the server files the session under
    /// the day he opened, and it must still show, also once it is finished.
    func testASessionOnADayOpenedEarlyStillShows() throws {
        let container = try makeContainer(inMemory: true)
        let clock = GymTestClock()
        clock.now = try XCTUnwrap(ISOTime.parse("2027-01-12T19:00:00Z"))
        container.mainContext.insert(Setting(key: OpenDay.settingKey, value: "2027-01-13"))
        try container.mainContext.save()
        let gym = GymStore(container: container, now: { clock.now })
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        XCTAssertEqual(gym.session?.day, "2027-01-13")
        gym.end()
        XCTAssertEqual(gym.loggedSets("Cable row", split: "Pull").map(\.reps), [8])
    }

    /// Past the day's end a session goes on while he is still training, then is over after 3 hours.
    func testASessionGoesOnPastTheDaysEndWhileHeTrains() throws {
        let clock = GymTestClock()
        clock.now = try XCTUnwrap(ISOTime.parse("2027-01-13T03:30:00Z"))
        let gym = GymStore(container: nil, now: { clock.now })
        gym.log(exercise: "Cable row", setNo: 1, reps: 8, weight: 50, split: "Pull")
        let id = gym.session?.id
        clock.now = clock.now.addingTimeInterval(3600)
        XCTAssertEqual(gym.session?.id, id)
        XCTAssertTrue(gym.isRunning)
        clock.now = clock.now.addingTimeInterval(3 * 3600)
        XCTAssertNil(gym.session)
    }
}
