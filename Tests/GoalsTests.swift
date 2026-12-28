import XCTest
@testable import Invictus

/// The goals on the You page: the payload, the wording on each row and the fixed colour order.
@MainActor
final class GoalsTests: XCTestCase {
    private func fixturePayload(today: String = "2026-12-06") throws -> GoalsPayload {
        let json = FixtureGoals.payload(today: today)
        return try GoalsPayload.decode(JSONSerialization.data(withJSONObject: json))
    }

    func testFixtureDecodesWithItsWeek() throws {
        let p = try fixturePayload()
        XCTAssertEqual(p.today.day, "2026-12-06")
        XCTAssertEqual(p.week.start, "2026-11-30") // Sunday 6 Dec belongs to the week from Mon 30 Nov
        XCTAssertEqual(p.week.end, "2026-12-06")
        XCTAssertEqual(p.today.goals.first?.name, "Study")
        XCTAssertTrue(p.today.goals[0].running)
        XCTAssertEqual(p.week.goals[0].plannedMinutes, 90)
        XCTAssertEqual(try fixturePayload(today: "2026-12-07").week.start, "2026-12-07")
    }

    func testAnOlderAnswerWithoutTheOptionalFieldsStillDecodes() throws {
        let json = #"{"today":{"day":"2026-12-06"},"week":{"start":"2026-11-30","end":"2026-12-06","goals":[{"name":"Gym","target_minutes":225}]}}"#
        let p = try GoalsPayload.decode(Data(json.utf8))
        XCTAssertEqual(p.today.goals, [])
        XCTAssertEqual(p.week.goals[0].doneMinutes, 0)
        XCTAssertTrue(p.noteFound)
    }

    func testRowWording() {
        XCTAssertEqual(GoalsFormat.done(13), "13 Min")
        XCTAssertEqual(GoalsFormat.done(377), "6 Hr 17 Min")
        XCTAssertEqual(GoalsFormat.target(20), "20 min")
        XCTAssertEqual(GoalsFormat.target(60), "1 hour")
        XCTAssertEqual(GoalsFormat.target(360), "6 hours")
        XCTAssertEqual(GoalsFormat.target(225), "3 h 45 min")
        let work = GoalsPayload.Goal(name: "Work", targetMinutes: 360, doneMinutes: 377)
        XCTAssertEqual(GoalsFormat.progress(work), "105% of 6 Hr")
        XCTAssertTrue(work.isHit)
        XCTAssertFalse(GoalsPayload.Goal(name: "Habits", targetMinutes: 20, doneMinutes: 13).isHit)
        XCTAssertEqual(GoalsFormat.spoken(work), "Work, 6 hours 17 minutes of 6 hours, 105 percent, target hit")
        XCTAssertEqual(GoalsFormat.day("2026-12-06"), "Sunday 6 Dec")
        XCTAssertEqual(GoalsFormat.dayTitle("2026-12-06", today: "2026-12-06"), "Goals Today")
        XCTAssertEqual(GoalsFormat.dayTitle("2026-12-06", today: "2026-12-07"), "Goals on Sunday")
        XCTAssertEqual(GoalsFormat.weekTitle(end: "2026-12-06", today: "2026-12-06"), "Goals This Week")
        XCTAssertEqual(GoalsFormat.weekTitle(end: "2026-12-06", today: "2026-12-07"), "Goals Last Week")
        XCTAssertEqual(GoalsFormat.weekTitle(end: "2026-12-06", today: "2026-12-13"), "Goals Last Week")
        XCTAssertEqual(GoalsFormat.weekTitle(end: "2026-12-06", today: "2026-12-14"), "Goals for an Earlier Week")
        XCTAssertEqual(GoalsFormat.weekTitle(end: "2026-12-13", today: "2026-12-06"), "Goals This Week", "a week opened early")
        XCTAssertEqual(GoalsFormat.range("2026-11-30", "2026-12-06"), "30 Nov to 6 Dec")
    }

    func testColourMeansArea() {
        XCTAssertEqual(GoalsPalette.hex(for: "Study"), Tokens.Hex.education)
        XCTAssertEqual(GoalsPalette.hex(for: "MECH0026"), Tokens.Hex.education)
        XCTAssertTrue(GoalsPalette.isModule("COMP0035"))
        XCTAssertFalse(GoalsPalette.isModule("Study"))
        XCTAssertEqual(GoalsPalette.hex(for: "Gym"), Tokens.Hex.free)
        XCTAssertEqual(GoalsPalette.hex(for: "Free Time"), Tokens.Hex.free)
        XCTAssertEqual(GoalsPalette.hex(for: "Routines"), Tokens.Hex.interests)
        XCTAssertNil(GoalsPalette.hex(for: "Philosophy Reading"))
    }

    func testStoreKeepsTheLastAnswerOnDisk() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("goals-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = GoalsStore(cacheURL: url)
        let payload = try fixturePayload()
        store.fetch = { payload }
        await store.refresh(force: true)
        XCTAssertEqual(store.payload, payload)
        XCTAssertEqual(GoalsStore(cacheURL: url).payload, payload)
    }

    /// R8: a refresh asked for just after an answer still happens, after the short wait.
    func testARefreshInsideTheGapIsNotLost() async throws {
        let payload = try fixturePayload()
        var clock = Date()
        let store = GoalsStore(cacheURL: nil, now: { clock })
        var calls = 0
        store.fetch = { calls += 1; return payload }
        await store.refresh()
        clock = clock.addingTimeInterval(GoalsStore.minimumGap - 0.2)
        await store.refresh()
        XCTAssertEqual(calls, 1)
        await store.refreshWhenDue()
        XCTAssertEqual(calls, 2)
    }

    /// Model the exact ordering of unpair and a late network answer without a timing-dependent sleep.
    func testLateAnswerCannotRestoreClearedCache() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("goals-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = GoalsStore(cacheURL: url)
        let payload = try fixturePayload()
        store.set(.init(payload: payload, fetchedAt: Date()))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        store.fetch = { @MainActor [weak store] in
            store?.fetch = nil
            store?.set(nil)
            return payload
        }
        await store.refresh(force: true)
        XCTAssertNil(store.payload)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOldFailureCannotMarkNewPairingOffline() async throws {
        let store = GoalsStore(cacheURL: nil)
        let payload = try fixturePayload()
        store.fetch = { @MainActor [weak store] in
            store?.fetch = nil
            store?.set(nil)
            store?.fetch = { payload }
            await store?.refresh(force: true)
            throw APIError.offline
        }
        await store.refresh()
        XCTAssertEqual(store.payload, payload)
        XCTAssertFalse(store.lastFailed)
    }
}
