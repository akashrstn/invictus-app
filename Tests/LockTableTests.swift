import XCTest
import SwiftData
@testable import Invictus

// The 22:00 lock: every row of Fixtures/lock-cases.json (the table the server's lock.js is
// tested against) through the Swift mirror, the night switch, and how the inputs come from
// the cache.

private struct LockTable: Decodable {
    let version: Int
    let cases: [Case]

    struct Case: Decodable {
        let name: String
        let row: Int
        let inputs: Inputs
        let expect: String
    }

    struct Inputs: Decodable {
        let time: String
        let planForTargetDay: Bool
        let skipLogged: Bool
        let timerOrGymRunning: Bool
        let sunday: Bool
        let weekDone: Bool
        let planForToday: Bool
        let online: Bool?

        var lockInputs: LockInputs {
            LockInputs(planForTargetDay: planForTargetDay, skipLogged: skipLogged,
                       timerOrGymRunning: timerOrGymRunning, sunday: sunday, weekDone: weekDone,
                       planForToday: planForToday)
        }
    }
}

@MainActor
final class LockTableTests: XCTestCase {
    private func loadTable() throws -> LockTable {
        let bundle = Bundle(for: LockTableTests.self)
        let url = bundle.url(forResource: "lock-cases", withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: "lock-cases", withExtension: "json")
        let found = try XCTUnwrap(url, "lock-cases.json is not in the test bundle")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(LockTable.self, from: Data(contentsOf: found))
    }

    /// A London moment on an invented date at "HH:MM".
    private func moment(_ time: String, day: Int = 13) throws -> Date {
        let minutes = try XCTUnwrap(LockDecider.minutes(of: time), time)
        let parts = DateComponents(year: 2027, month: 1, day: day, hour: minutes / 60, minute: minutes % 60)
        return try XCTUnwrap(DayKey.calendar.date(from: parts))
    }

    // MARK: - The table

    func testEveryCaseInTheTable() throws {
        let table = try loadTable()
        XCTAssertEqual(table.version, 1)
        XCTAssertGreaterThanOrEqual(table.cases.count, 40)
        for item in table.cases {
            let decision = try LockDecider.decide(time: item.inputs.time, inputs: item.inputs.lockInputs)
            XCTAssertEqual(decision.screen.rawValue, item.expect, item.name)
            XCTAssertEqual(decision.row, item.row, item.name)
            // The same through the clock: a London moment at that time.
            let at = try moment(item.inputs.time)
            let atMoment = LockDecider.decide(now: at, inputs: item.inputs.lockInputs)
            XCTAssertEqual(atMoment, decision, "\(item.name) (clock)")
        }
    }

    func testTheTableCoversEveryRowAndScreen() throws {
        let table = try loadTable()
        XCTAssertEqual(Set(table.cases.map(\.row)), Set(1...7))
        XCTAssertEqual(Set(table.cases.map(\.expect)), Set(LockScreen.allCases.map(\.rawValue)))
        for screen in LockScreen.allCases {
            XCTAssertTrue(table.cases.contains { $0.expect == screen.rawValue && $0.row == screen.row }, screen.rawValue)
        }
    }

    func testOfflineIsNotAnInput() throws {
        // `online` is not part of LockInputs at all; the offline cases still give their screens.
        let offline = try loadTable().cases.filter { $0.inputs.online == false }
        XCTAssertFalse(offline.isEmpty)
        for item in offline {
            let decision = try LockDecider.decide(time: item.inputs.time, inputs: item.inputs.lockInputs)
            XCTAssertEqual(decision.screen.rawValue, item.expect, item.name)
        }
    }

    func testBadTimeThrows() {
        for bad in ["24:00", "9:00", "12:60", "", "1200", "ab:cd"] {
            XCTAssertThrowsError(try LockDecider.decide(time: bad, inputs: LockInputs()), bad)
        }
    }

    // MARK: - The night switch

    func testSwitchOffIsAlwaysNormal() throws {
        let table = try loadTable()
        for item in table.cases {
            let decided = try LockDecider.decide(time: item.inputs.time, inputs: item.inputs.lockInputs).screen
            XCTAssertEqual(NightLockSwitch.screen(isOn: false, decided: decided), .normal, item.name)
            XCTAssertEqual(NightLockSwitch.screen(isOn: true, decided: decided), decided, item.name)
        }
    }

    /// The synced setting no longer turns the lock on (his decision, 23 Dec 2026): only the launch argument does.
    func testOnlyTheLaunchArgumentTurnsTheLockOn() {
        XCTAssertFalse(NightLockSwitch.isOn(override: nil))
        XCTAssertFalse(NightLockSwitch.isOn(override: "off"))
        XCTAssertFalse(NightLockSwitch.isOn(override: "true"))
        XCTAssertTrue(NightLockSwitch.isOn(override: "on"))
        XCTAssertTrue(NightLockSwitch.isOn(override: " ON "))
    }

    // MARK: - Inputs from the cache

    func testInputsFromCachedBlocksAndQueue() throws {
        let now = try moment("22:30") // Wednesday 13 Jan 2027
        let today = DayKey.key(for: now)
        let target = DayKey.key(today, addingDays: 1)
        XCTAssertEqual(today, "2027-01-13")
        XCTAssertEqual(target, "2027-01-14")

        let empty = LockInputsDeriver.derive(now: now, blockDays: [], snapshot: nil, local: LockLocal())
        XCTAssertEqual(empty, LockInputs())
        XCTAssertEqual(LockDecider.decide(now: now, inputs: empty).screen, .nightLocked)

        let planned = LockInputsDeriver.derive(now: now, blockDays: [today, target], snapshot: nil, local: LockLocal())
        XCTAssertTrue(planned.planForToday)
        XCTAssertTrue(planned.planForTargetDay)
        XCTAssertEqual(LockDecider.decide(now: now, inputs: planned).screen, .normalTomorrowShown)

        var local = LockLocal()
        local.queuedSkipDays = [target]
        let skipped = LockInputsDeriver.derive(now: now, blockDays: [today], snapshot: nil, local: local)
        XCTAssertTrue(skipped.skipLogged)
        XCTAssertEqual(LockDecider.decide(now: now, inputs: skipped).screen, .normalMorningPlanning)

        var timer = LockLocal()
        timer.timerRunning = true
        let running = LockInputsDeriver.derive(now: now, blockDays: [today], snapshot: nil, local: timer)
        XCTAssertEqual(LockDecider.decide(now: now, inputs: running).screen, .runningOnly)
    }

    func testServerSnapshotCountsOnlyForToday() throws {
        let now = try moment("23:00")
        let today = DayKey.key(for: now)
        var snapshot = LockSnapshot(today: today, planForTargetDay: true)
        XCTAssertTrue(LockInputsDeriver.derive(now: now, blockDays: [], snapshot: snapshot, local: LockLocal())
            .planForTargetDay)
        snapshot.today = DayKey.key(today, addingDays: -1)
        XCTAssertFalse(LockInputsDeriver.derive(now: now, blockDays: [], snapshot: snapshot, local: LockLocal())
            .planForTargetDay, "yesterday's snapshot never unlocks tonight")
    }

    /// "Start new day" pressed at 22:30: the server's day is the next one, and so is the phone's.
    func testServerSnapshotCountsForADayOpenedEarly() throws {
        let now = try moment("22:30")
        let clock = DayKey.key(for: now)
        let next = DayKey.key(clock, addingDays: 1)
        let snapshot = LockSnapshot(today: next, skipLogged: true, planForToday: true)
        let opened = LockInputsDeriver.derive(now: now, blockDays: [], snapshot: snapshot, local: LockLocal(), openDay: next)
        XCTAssertTrue(opened.planForToday)
        XCTAssertTrue(opened.skipLogged)
        XCTAssertTrue(opened.planForTargetDay, "that night is over")
        let notOpen = LockInputsDeriver.derive(now: now, blockDays: [], snapshot: snapshot, local: LockLocal(), openDay: clock)
        XCTAssertFalse(notOpen.planForToday)
        XCTAssertFalse(notOpen.skipLogged)
        XCTAssertFalse(notOpen.planForTargetDay)
    }

    func testSkipSentFromThisPhoneHoldsAfterTheQueueEmpties() throws {
        let now = try moment("23:00")
        let target = LockDecider.targetDay(now: now)
        let snapshot = LockSnapshot(today: nil, localSkipDay: target)
        let inputs = LockInputsDeriver.derive(now: now, blockDays: [], snapshot: snapshot, local: LockLocal())
        XCTAssertTrue(inputs.skipLogged)
        let other = LockSnapshot(today: nil, localSkipDay: DayKey.key(target, addingDays: -1))
        XCTAssertFalse(LockInputsDeriver.derive(now: now, blockDays: [], snapshot: other, local: LockLocal()).skipLogged)
    }

    func testSundayIncludesMondaySmallHours() throws {
        // 17 Jan 2027 is a Sunday; 01:00 on Monday 18th still belongs to Sunday's day key.
        let sundayNight = try moment("23:00", day: 17)
        let mondaySmallHours = try moment("01:00", day: 18)
        let mondayNight = try moment("23:00", day: 18)
        XCTAssertTrue(LockInputsDeriver.derive(now: sundayNight, blockDays: [], snapshot: nil, local: LockLocal()).sunday)
        XCTAssertTrue(LockInputsDeriver.derive(now: mondaySmallHours, blockDays: [], snapshot: nil, local: LockLocal()).sunday)
        XCTAssertFalse(LockInputsDeriver.derive(now: mondayNight, blockDays: [], snapshot: nil, local: LockLocal()).sunday)
        XCTAssertEqual(LockDecider.decide(now: sundayNight,
                                          inputs: LockInputsDeriver.derive(now: sundayNight, blockDays: [],
                                                                           snapshot: nil, local: LockLocal())).screen,
                       .weekThenNight)
        // The week finished on this phone: the night screen follows.
        let target = LockDecider.targetDay(now: sundayNight)
        let done = LockInputsDeriver.derive(now: sundayNight, blockDays: [],
                                            snapshot: LockSnapshot(localWeekDoneDay: target), local: LockLocal())
        XCTAssertEqual(LockDecider.decide(now: sundayNight, inputs: done).screen, .nightLocked)
    }

    func testSyncAnswerStoresTheServerLock() throws {
        let json = """
        {"marker": 3, "full": true, "changed": {}, "gone": {},
         "lock": {"time": "22:10", "today": "2027-01-13", "target_day": "2027-01-14",
                  "plan_for_target_day": false, "skip_logged": true, "timer_or_gym_running": false,
                  "sunday": false, "week_done": false, "plan_for_today": true}}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(SyncResponse.self, from: Data(json.utf8))
        let row = try XCTUnwrap(response.lock)
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        try LockCache.store(row, in: context, at: Date())
        try context.save()
        let cache = try LockCache.current(in: context)
        XCTAssertEqual(cache.serverToday, "2027-01-13")
        XCTAssertEqual(cache.serverTargetDay, "2027-01-14")
        XCTAssertTrue(cache.skipLogged)
        XCTAssertTrue(cache.planForToday)
        XCTAssertFalse(cache.planForTargetDay)
        XCTAssertEqual(try context.fetch(FetchDescriptor<LockCache>()).count, 1)
    }

    // MARK: - Not tonight and the launch arguments

    func testNotTonightNeedsThreeCharacters() {
        XCTAssertFalse(NotTonightRule.isValid(""))
        XCTAssertFalse(NotTonightRule.isValid("ab"))
        XCTAssertFalse(NotTonightRule.isValid("  ab  "))
        XCTAssertTrue(NotTonightRule.isValid("abc"))
        XCTAssertTrue(NotTonightRule.isValid(" too tired "))
        XCTAssertEqual(NotTonightRule.trimmed(" too tired "), "too tired")
        let draft = ActionDraft.skipPlan(day: "2027-01-14", reason: "too tired")
        XCTAssertEqual(draft.type, "skip_plan")
        XCTAssertEqual(draft.data["day"] as? String, "2027-01-14")
        XCTAssertEqual(draft.data["reason"] as? String, "too tired")
        XCTAssertEqual(NotTonightRule.costs(picksWaiting: 0).count, 2)
        XCTAssertEqual(NotTonightRule.costs(picksWaiting: 2).count, 3)
    }

    func testLaunchArgumentsForTheLock() throws {
        let json = #"{"plan_for_target_day":false,"skip_logged":true,"timer_or_gym_running":false,"sunday":false,"week_done":false,"plan_for_today":true}"#
        let options = LaunchOptions(arguments: ["Invictus", "-nightLock", "on", "-lockClock", "23:30",
                                                "-lockInputs", json], environment: [:])
        XCTAssertEqual(options.nightLock, "on")
        XCTAssertEqual(options.lockClock, "23:30")
        let text = try XCTUnwrap(options.lockInputs)
        let inputs = try XCTUnwrap(LockInputs.fromJSON(text))
        XCTAssertEqual(inputs, LockInputs(skipLogged: true, planForToday: true))
        XCTAssertNil(LockInputs.fromJSON(#"{"skip_logged":true}"#), "every flag is required")
        XCTAssertNil(LockInputs.fromJSON("not json"))

        let plain = LaunchOptions(arguments: ["Invictus"], environment: [:])
        XCTAssertNil(plain.nightLock)
        XCTAssertNil(plain.lockClock)
        XCTAssertNil(plain.lockInputs)

        let noon = try moment("12:00")
        let fixed = try XCTUnwrap(LockClock.fixedNow("22:15", today: noon))
        XCTAssertEqual(LockDecider.clockText(at: fixed), "22:15")
        XCTAssertNil(LockClock.fixedNow(nil))
        XCTAssertNil(LockClock.fixedNow("25:00"))
    }

    /// A TESTERS build starts on fixtures, locked at 22:30; an argument given at launch still wins.
    func testTesterBuildDefaults() {
        let tester = LaunchOptions(arguments: LaunchOptions.withTesterDefaults(["Invictus"]), environment: [:])
        XCTAssertTrue(tester.fixtureServer)
        XCTAssertEqual(tester.nightLock, "on")
        XCTAssertEqual(tester.lockClock, "22:30")
        XCTAssertFalse(tester.resetState)
        XCTAssertNil(tester.lockInputs)

        let given = LaunchOptions(arguments: LaunchOptions.withTesterDefaults(["Invictus", "-nightLock", "off"]),
                                  environment: [:])
        XCTAssertEqual(given.nightLock, "off")
        XCTAssertEqual(given.lockClock, "22:30")
    }
}
