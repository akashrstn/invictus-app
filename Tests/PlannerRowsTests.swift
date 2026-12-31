import XCTest
import SwiftData
@testable import Invictus

/// The planner's own rows: which days an event falls on, what each form sends, where the dots of the year
/// ring go, and each change against the fixture server and back.
@MainActor
final class PlannerRowsTests: XCTestCase {
    private typealias Event = PlannerRows.Event

    private func event(_ id: String = "e", _ title: String = "Band Practice", kind: String = "event", day: String,
                       recur: String? = nil, until: String? = nil, skip: String? = nil) -> Event {
        Event(id: id, kind: kind, title: title, day: day, recur: recur, untilDay: until, skipDays: skip, version: 1)
    }

    // MARK: Days

    func testCalendarDayCountsAsTheCalendarDoes() {
        XCTAssertEqual(CalendarDay("2026-12-28")?.weekday, 0, "a Monday")
        XCTAssertEqual(CalendarDay("2026-12-29")?.adding(5).key, "2027-01-03")
        XCTAssertEqual(CalendarDay("2027-03-01")?.adding(-1).key, "2027-02-28")
        XCTAssertEqual(CalendarDay("2028-02-28")?.adding(1).key, "2028-02-29")
        XCTAssertEqual(CalendarDay("2027-01-31")?.addingMonths(-1).key, "2026-12-01")
        XCTAssertEqual(CalendarDay("2026-12-31")?.addingMonths(2).key, "2027-02-01")
        XCTAssertNil(CalendarDay("Soon"))
    }

    func testEventFallsOnItsDays() {
        let weekly = event(day: "2027-01-05", recur: "weekly", until: "2027-02-02", skip: "2027-01-12")
        XCTAssertTrue(weekly.falls(on: "2027-01-05"))
        XCTAssertFalse(weekly.falls(on: "2027-01-12"), "skipped")
        XCTAssertTrue(weekly.falls(on: "2027-02-02"), "the last day counts")
        XCTAssertFalse(weekly.falls(on: "2027-02-09"))
        XCTAssertFalse(weekly.falls(on: "2026-12-29"), "before it began")
        XCTAssertEqual(weekly.next(from: "2027-01-06"), "2027-01-19")

        let monthly = event(day: "2027-01-31", recur: "monthly")
        XCTAssertTrue(monthly.falls(on: "2027-02-28"), "a short month's last day")
        XCTAssertFalse(monthly.falls(on: "2027-03-28"))

        let leap = event(day: "2000-02-29", recur: "yearly")
        XCTAssertTrue(leap.falls(on: "2027-02-28"))
        XCTAssertTrue(leap.falls(on: "2028-02-29"))
        XCTAssertFalse(leap.falls(on: "2028-02-28"))
    }

    // MARK: Birthdays

    func testSpecialDaysComeInOrderWithTheirOwnColours() {
        var rows = PlannerRows()
        for (id, name, day) in [("a", "Maya Hill", "2000-12-29"), ("b", "Leo Marsh", "2000-01-06"), ("c", "Ada Finch", "2000-12-28")] {
            rows.events[id] = event(id, name + "'s Birthday", kind: "special", day: day, recur: "yearly")
        }
        let days = rows.specialDays(from: "2026-12-29")
        XCTAssertEqual(days.map(\.name), ["Maya Hill", "Leo Marsh", "Ada Finch"])
        XCTAssertEqual(days.map(\.awayText), ["Today", "In 8 Days", "In 364 Days"])
        XCTAssertEqual(days.map(\.initials), ["MH", "LM", "AF"])
        // By the order of the year, whatever today is.
        XCTAssertEqual(days.map(\.colour), [2, 0, 1])
        XCTAssertEqual(rows.specialDays(from: "2027-06-01").first { $0.id == "b" }?.colour, 0)
    }

    func testAWishedBirthdayLeavesTodayAndStaysInTheCalendar() {
        var rows = PlannerRows()
        rows.events["a"] = event("a", "Maya Hill’s Birthday", kind: "special", day: "2000-12-29", recur: "yearly")
        XCTAssertEqual(rows.toWish(on: "2026-12-29").map(\.name), ["Maya Hill"])
        XCTAssertTrue(rows.toWish(on: "2026-12-28").isEmpty)
        rows.settle(type: "wish_event", data: ["id": "a", "day": "2026-12-29", "done": true], at: "", version: nil, newVersion: nil)
        XCTAssertTrue(rows.toWish(on: "2026-12-29").isEmpty)
        XCTAssertEqual(rows.events["a"]?.version, 1, "a wish is not an edit")
        XCTAssertEqual(rows.events(on: "2026-12-29").count, 1)
        XCTAssertEqual(rows.toWish(on: "2027-12-29").count, 1, "next year it asks again")
    }

    /// 31 Dec 2026, 02:07: a birthday that day was not on Today until 04:00, when his own day turns over.
    func testABirthdayBeginsAtMidnight() throws {
        var rows = PlannerRows()
        rows.events["a"] = event("a", "Maya Hill's Birthday", kind: "special", day: "2000-12-31", recur: "yearly")
        func names(_ time: String) throws -> [String] {
            rows.toWish(on: DayKey.dateKey(for: try XCTUnwrap(ISOTime.parse(time)))).map(\.name)
        }
        XCTAssertEqual(try names("2026-12-30T23:59:00Z"), [])
        XCTAssertEqual(try names("2026-12-31T00:00:00Z"), ["Maya Hill"])
        XCTAssertEqual(try names("2026-12-31T02:07:00Z"), ["Maya Hill"])
        XCTAssertEqual(try names("2026-12-31T23:59:00Z"), ["Maya Hill"])
        XCTAssertEqual(try names("2027-01-01T00:00:00Z"), [])
        let small = try XCTUnwrap(ISOTime.parse("2026-12-31T02:07:00Z"))
        XCTAssertEqual(DayKey.key(for: small), "2026-12-30", "his own day still runs to 04:00")
        // Summer time: 23:30 UTC is half past midnight in London.
        XCTAssertEqual(DayKey.dateKey(for: try XCTUnwrap(ISOTime.parse("2027-06-05T23:30:00Z"))), "2027-06-06")
    }

    func testDotsKeepAWeekApart() {
        let gap = 7.0 / 365
        let placed = SpecialDay.spread([0.5, 0.501, 0.502, 0.9])
        XCTAssertEqual(placed[1] - placed[0], gap, accuracy: 1e-6)
        XCTAssertEqual(placed[2] - placed[1], gap, accuracy: 1e-6)
        XCTAssertEqual(placed[1], 0.501, accuracy: 1e-6, "round their middle")
        XCTAssertEqual(placed[3], 0.9, accuracy: 1e-9, "one on its own stays")
        // Over the end of the year.
        let turn = SpecialDay.spread([0.999, 0.001])
        let apart = (turn[1] - turn[0] + 1).truncatingRemainder(dividingBy: 1)
        XCTAssertEqual(apart, gap, accuracy: 1e-6)
        XCTAssertTrue(turn.allSatisfy { $0 >= 0 && $0 < 1 })
    }

    func testAPressOnTheRingTakesTheNearestDot() {
        let middle = CGPoint(x: 100, y: 100)
        let top = YearRing.spot(0, radius: 80, middle: middle), right = YearRing.spot(0.25, radius: 80, middle: middle)
        XCTAssertEqual(top.y, 20, accuracy: 0.001)
        XCTAssertEqual(right.x, 180, accuracy: 0.001)
        XCTAssertEqual(YearRing.nearest(CGPoint(x: 170, y: 90), middle: middle, radius: 80, places: [0, 0.25]), 1)
        XCTAssertNil(YearRing.nearest(middle, middle: middle, radius: 80, places: [0, 0.25]))
        XCTAssertNil(YearRing.nearest(CGPoint(x: 20, y: 100), middle: middle, radius: 80, places: [0, 0.25]))
    }

    // MARK: Forms

    func testANewBirthdayIsYearlyWithNoYear() {
        var draft = EventDraft(day: "2027-01-06", kind: .birthday)
        XCTAssertNotNil(draft.problem)
        draft.title = " Leo Marsh "
        XCTAssertNil(draft.problem)
        XCTAssertEqual(draft.added, ["title": .text("Leo Marsh's Birthday"), "day": .text("2000-01-06"),
                                     "recur": .text("yearly"), "kind": .text("special")])
    }

    func testAnEditSendsOnlyWhatChangedAndUndoSendsItBack() {
        var one = event(day: "2027-01-05", recur: "weekly", until: "2027-03-02")
        one.startTime = "19:00"
        one.endTime = "21:00"
        var draft = EventDraft(one, on: "2027-01-19")
        XCTAssertTrue(draft.changes.isEmpty)
        XCTAssertFalse(draft.asksWhich)
        draft.start = "18:30"
        XCTAssertEqual(draft.changes, ["start_time": .text("18:30")])
        XCTAssertEqual(draft.dayChanges, ["start_time": .text("18:30")])
        XCTAssertEqual(draft.restoring, ["start_time": .text("19:00")])
        XCTAssertTrue(draft.asksWhich)
        // Moved to the day after: for all of them the first day moves along.
        draft.day = "2027-01-20"
        XCTAssertEqual(draft.changes["day"], .text("2027-01-06"))
        XCTAssertEqual(draft.dayChanges["to_day"], .text("2027-01-20"))
        // Once only: it loses its last day, and Undo gives that back.
        draft.recur = nil
        XCTAssertFalse(draft.asksWhich)
        XCTAssertEqual(draft.changes["recur"], .null)
        XCTAssertEqual(draft.restoring["until_day"], .text("2027-03-02"))
    }

    func testATimeThatRunsBackwardsIsRefused() {
        var draft = EventDraft(day: "2027-01-05")
        draft.title = "Film"
        draft.start = "22:00"
        draft.end = "01:00"
        XCTAssertNil(draft.problem, "past midnight")
        draft.end = "21:00"
        XCTAssertEqual(draft.problem, "It ends before it starts.")
    }

    func testAllDayDropsTheRemindersThatNeedATime() {
        var one = event(day: "2027-01-05")
        one.startTime = "10:00"
        one.remind = "min:30 days:1@18:00"
        var draft = EventDraft(one, on: "2027-01-05")
        draft.isAllDay = true
        XCTAssertEqual(draft.changes["remind"], .list(["days:1@18:00"]))
        XCTAssertEqual(draft.changes["start_time"], .null)
        XCTAssertEqual(Reminder.title("min:60"), "1 Hr Before")
        XCTAssertEqual(Reminder.title("days:7@09:00"), "7 Days Before, 09:00")
    }

    func testATaskMovedToAnotherDayLosesItsTime() {
        let task = PlannerTask(id: "t", list: "todo", title: "Post the Form", area: "Education", dueDay: "2027-01-05", anchor: "18:30")
        var draft = TaskDraft(task)
        XCTAssertTrue(draft.changes.isEmpty)
        draft.title = "Post the Signed Form"
        XCTAssertEqual(draft.changes, ["title": .text("Post the Signed Form")])
        draft.day = "2027-01-06"
        XCTAssertEqual(draft.changes["anchor"], .null)
        XCTAssertEqual(draft.restoring["anchor"], .text("18:30"))
    }

    func testRanksGoBeforeTheFirst() throws {
        for rank in ["i", "1", "01", "a5", "z"] {
            let before = try XCTUnwrap(PlannerRank.before(rank), rank)
            XCTAssertLessThan(before, rank)
            XCTAssertNotEqual(before.last, "0")
        }
        XCTAssertNil(PlannerRank.before("0"))
    }

    func testCalendarMarks() {
        var rows = PlannerRows()
        rows.events["a"] = event("a", day: "2027-01-05", recur: "weekly")
        rows.events["b"] = event("b", "Leo Marsh's Birthday", kind: "special", day: "2000-01-06", recur: "yearly")
        rows.deadlines["c"] = PlannerRows.Deadline(id: "c", title: "Coursework", dueDay: "2027-01-05")
        let marks = MonthGrid.marks(rows, from: CalendarDay(year: 2027, month: 1, day: 4), count: 7)
        XCTAssertEqual(marks, ["2027-01-05": [.event, .deadline], "2027-01-06": [.special]])
    }

    // MARK: Against the server

    @MainActor
    private struct Rig {
        let server: FixtureServer
        let container: ModelContainer
        let engine: SyncEngine
        var queue: ActionQueue { engine.queue }
        var rows: PlannerRows { engine.queue.planner.rows }
        var today: String { server.todayKey }

        func send(_ drafts: ActionDraft...) async throws -> [QueuedAction] {
            let sent = try drafts.map { try queue.enqueue($0) }
            await engine.syncNow()
            return sent
        }
    }

    private func rig(plan: Bool = true) async throws -> Rig {
        let server = FixtureServer(supportsPlan: plan)
        let token = server.issueToken()
        let container = try AppSchema.makeContainer(inMemory: true)
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let rig = Rig(server: server, container: container, engine: SyncEngine(container: container, api: api))
        await rig.engine.syncNow()
        return rig
    }

    func testAnOlderServerOffersNoPages() async throws {
        let rig = try await rig(plan: false)
        XCTAssertFalse(rig.queue.planner.isLoaded)
    }

    func testRowsArriveAndSurviveARelaunch() async throws {
        let rig = try await rig()
        XCTAssertTrue(rig.queue.planner.isLoaded)
        XCTAssertEqual(rig.rows.openBoards.map(\.title), ["Education", "Interests"])
        XCTAssertEqual(rig.rows.toWish(on: rig.today).map(\.name), ["Maya Hill"])
        let saved = try XCTUnwrap(try rig.container.mainContext.fetch(FetchDescriptor<SyncState>()).first?.plannerJSON)
        XCTAssertEqual(PlannerStore(cached: saved, waiting: []).rows, rig.rows)
    }

    func testAChangeShowsWithNoSignalAndIsSentLater() async throws {
        let rig = try await rig()
        rig.server.goOffline()
        let id = "new-deadline"
        _ = try await rig.send(.planner("add_deadline", id, ["title": "Lab Report", "due_day": rig.today]),
                               .planner("edit_deadline", id, ["title": "Lab Report 2"]))
        XCTAssertEqual(rig.rows.deadlines[id]?.title, "Lab Report 2")
        XCTAssertNil(rig.server.planRow("deadlines", id))
        rig.server.goOnline()
        // As the app does when the network comes back: no wait for the next try.
        await rig.engine.syncNow(force: true)
        XCTAssertEqual(rig.server.planRow("deadlines", id)?["title"] as? String, "Lab Report 2", "the edit named version 1")
        XCTAssertEqual(rig.rows.deadlines[id]?.version, 2)
        XCTAssertEqual(rig.queue.pendingCount, 0)
    }

    func testTwoEditsInARowBothLand() async throws {
        let rig = try await rig()
        _ = try await rig.send(.planner("edit_event", "event-dentist", ["title": "Dentist Check"]),
                               .planner("edit_event", "event-dentist", ["place": "Other Street"]))
        let row = rig.server.planRow("events", "event-dentist")
        XCTAssertEqual(row?["title"] as? String, "Dentist Check")
        XCTAssertEqual(row?["place"] as? String, "Other Street")
        XCTAssertEqual(rig.rows.events["event-dentist"]?.version, 3)
    }

    func testAnEditOfARowChangedElsewhereIsTakenBackAndSaid() async throws {
        let rig = try await rig()
        rig.server.changeElsewhere("events", "event-dentist", ["title": "Dentist, New Time"])
        _ = try await rig.send(.planner("edit_event", "event-dentist", ["title": "Mine"]))
        XCTAssertEqual(rig.rows.events["event-dentist"]?.title, "Dentist, New Time")
        XCTAssertEqual(rig.engine.notice?.contains("somewhere else"), true)
    }

    func testOneDayOfARepeatingEventChangesAndComesBack() async throws {
        let rig = try await rig()
        let sent = try await rig.send(.changeEventDay("event-band", day: rig.today, newId: "once", ["start_time": "18:00"]))
        XCTAssertEqual(rig.rows.events["once"]?.startTime, "18:00")
        XCTAssertEqual(rig.rows.events["event-band"]?.falls(on: rig.today), false)
        XCTAssertNotNil(rig.server.planRow("events", "once"))
        _ = try await rig.send(.undoEventDay(sent[0].id, eventId: "event-band", day: rig.today, newId: "once"))
        XCTAssertNil(rig.rows.events["once"])
        XCTAssertEqual(rig.rows.events["event-band"]?.falls(on: rig.today), true)
        XCTAssertNil(rig.server.planRow("events", "once"))
        // The version followed along, so the next edit still lands.
        _ = try await rig.send(.planner("edit_event", "event-band", ["place": "The Hall"]))
        XCTAssertEqual(rig.server.planRow("events", "event-band")?["place"] as? String, "The Hall")
    }

    func testAWishThatKeepsTheVersionStillArrives() async throws {
        let rig = try await rig()
        _ = try await rig.send(.wishEvent("event-maya", day: rig.today))
        XCTAssertTrue(rig.rows.toWish(on: rig.today).isEmpty)
        XCTAssertEqual(rig.server.planRow("events", "event-maya")?["wished_day"] as? String, rig.today)
        await rig.engine.syncNow()
        XCTAssertTrue(rig.rows.toWish(on: rig.today).isEmpty)
        _ = try await rig.send(.wishEvent("event-maya", day: rig.today, done: false))
        XCTAssertEqual(rig.rows.toWish(on: rig.today).count, 1)
    }

    func testCardsMoveFinishAndGetSteps() async throws {
        let rig = try await rig()
        let lane = try XCTUnwrap(rig.rows.groups(of: "education").first)
        XCTAssertEqual(lane.open.map(\.id), ["card-read", "card-notes", "card-quiz"], "started first")
        XCTAssertEqual(lane.done.map(\.id), ["card-plan"])
        let quiz = try XCTUnwrap(rig.rows.chunks["card-quiz"]), top = try XCTUnwrap(rig.rows.topRank(for: quiz))
        _ = try await rig.send(.planner("move_chunk", "card-quiz", ["rank": top]), .planner("finish_chunk", "card-read"),
                               .planner("add_step", "step-new", ["chunk_id": "card-quiz", "title": "Open it"]))
        XCTAssertEqual(rig.rows.groups(of: "education").first?.open.map(\.id), ["card-quiz", "card-notes"])
        XCTAssertEqual(rig.server.planRow("chunks", "card-read")?["col"] as? String, "done")
        XCTAssertEqual(rig.rows.steps(ofCard: "card-quiz").map(\.title), ["Open it"])
    }

    /// Ticked here, opened again on the laptop later: that stands, the row is put right and he is told.
    func testAStepTickOlderThanTheLaptopsIsPutRight() async throws {
        let rig = try await rig()
        _ = try await rig.send(.planner("add_step", "step-new", ["chunk_id": "card-quiz", "title": "Open it"]))
        rig.server.changeElsewhere("steps", "step-new", ["ticked_last": "2099-01-01T00:00:00.000Z"])
        try rig.queue.enqueue(.planner("tick_step", "step-new"))
        XCTAssertNotNil(rig.rows.steps["step-new"]?.doneAt)
        await rig.engine.syncNow()
        XCTAssertNil(rig.rows.steps["step-new"]?.doneAt)
        XCTAssertEqual(rig.rows.steps["step-new"]?.version, 2, "the server's own row came with it")
        XCTAssertEqual(rig.queue.pendingCount, 0)
        XCTAssertEqual(rig.engine.notice, "'Open it' was opened again somewhere else after you ticked it, so it's still open.")
        XCTAssertEqual(ActionQueue.noticeLine(type: "untick_step", title: "Open it", reason: "older than current state"),
                       "'Open it' was ticked somewhere else after you opened it again, so it's done.")
    }

    func testATaskIsRenamedAndGivenADay() async throws {
        let rig = try await rig()
        func task() throws -> PlannerTask? {
            try rig.container.mainContext.fetch(FetchDescriptor<PlannerTask>()).first { $0.id == "planner-email" }
        }
        _ = try await rig.send(.editTask("planner-email", ["title": "Email the Tutor", "due_day": rig.today]))
        XCTAssertEqual(try task()?.title, "Email the Tutor")
        XCTAssertEqual(try task()?.dueDay, rig.today)
        XCTAssertEqual(rig.server.planRow("tasks", "planner-email")?["due_day"] as? String, rig.today)
        _ = try await rig.send(.editTask("planner-email", ["due_day": NSNull()]))
        XCTAssertNil(try task()?.dueDay)
        XCTAssertNil(rig.server.planRow("tasks", "planner-email")?["due_day"] as? String)
    }

    func testDeletedThingsComeBack() async throws {
        let rig = try await rig()
        _ = try await rig.send(.planner("delete_event", "event-dentist"), .deleteTask("planner-email"))
        XCTAssertTrue(rig.rows.events(on: rig.today).allSatisfy { $0.id != "event-dentist" })
        let items = try await rig.engine.api.deletedItems()
        XCTAssertEqual(Set(items.map(\.rowId)), ["event-dentist", "planner-email"])
        for item in items { _ = try await rig.send(item.restore) }
        XCTAssertTrue(rig.rows.events(on: rig.today).contains { $0.id == "event-dentist" })
        let left = try await rig.engine.api.deletedItems()
        XCTAssertTrue(left.isEmpty)
    }
}
