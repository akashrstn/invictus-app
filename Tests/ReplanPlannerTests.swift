import XCTest
@testable import Invictus

/// New times for missed blocks: who gets one, where it lands, work out of the evening, another day, no room,
/// and what is sent.
final class ReplanPlannerTests: XCTestCase {
    private let day = "2027-01-12"
    private let next = "2027-01-13"

    private func time(_ h: Int, _ m: Int = 0, on date: String? = nil) -> Date { DayKey.date(day: date ?? day, hour: h, minute: m)! }

    private func item(_ id: String, _ from: (Int, Int), _ to: (Int, Int), state: String = Block.statePlanned,
                      fixed: Bool = false, work: Bool = true, returns: ReplanPlanner.Returns? = nil) -> ReplanPlanner.Item {
        let start = time(from.0, from.1), end = time(to.0, to.1)
        return ReplanPlanner.Item(id: id, title: id, start: start, end: end,
                                  startText: ISOTime.string(from: start), endText: ISOTime.string(from: end),
                                  state: state, isFixed: fixed, isWork: work, returns: returns)
    }

    /// Porridge done, Module A 08:00 to 09:30, a shift 10:00 to 15:00, lunch 15:15, gym 17:00, laundry 18:30, a free evening.
    private var fixtureDay: [ReplanPlanner.Item] {
        [item("porridge", (7, 0), (7, 30), state: Block.stateDone, work: false),
         item("moduleA", (8, 0), (9, 30)),
         item("shift", (10, 0), (15, 0), fixed: true),
         item("lunch", (15, 15), (15, 45), work: false, returns: .meal),
         item("gym", (17, 0), (18, 0), work: false),
         item("laundry", (18, 30), (19, 0), work: false, returns: .routine),
         item("evening", (20, 0), (21, 30), work: false)]
    }

    private func planner(at now: Date, _ items: [ReplanPlanner.Item]? = nil, asked: Set<String> = ["moduleA", "lunch"],
                         picksDays: Bool = true, busy: [DayMoves.Span] = []) -> ReplanPlanner {
        ReplanPlanner(day: day, items: items ?? fixtureDay, now: now, latestEnd: time(0), asked: asked, picksDays: picksDays, other: { date in
            ReplanPlanner.Day(hours: (start: self.time(8, on: date), end: self.time(23, on: date)), busy: date == self.next ? busy : [])
        })
    }

    private func slot(_ from: (Int, Int), _ to: (Int, Int), on date: String? = nil) -> ReplanPlanner.Destination {
        .slot(start: time(from.0, from.1, on: date), end: time(to.0, to.1, on: date))
    }

    func testLunchGoesTodayAndLongWorkWaitsForTomorrow() {
        let p = planner(at: time(16, 7))
        let entries = p.preview()
        XCTAssertEqual(entries.map(\.id), ["moduleA", "lunch"], "his order")
        // 90 minutes: 16:10 runs into the gym, and after it there is an hour and a half only in the evening.
        XCTAssertEqual(entries[0].destination, slot((8, 0), (9, 30), on: next))
        XCTAssertEqual(entries[1].destination, slot((16, 10), (16, 40)))
        XCTAssertEqual(p.reason(entries[0]), "It needs 1 Hr 30 Min, and no gap that long is left before your evening.")
        XCTAssertNil(p.reason(entries[1]))
        XCTAssertEqual(ReplanPlanner.doneLine(entries), "Moved 2 blocks.")
    }

    /// His evening starts at 19:00: work may end then, not after. The gym is not work.
    func testWorkStaysOutOfTheEvening() {
        let work = [item("essay", (9, 0), (10, 0))]
        XCTAssertEqual(planner(at: time(18, 0), work, asked: ["essay"]).preview()[0].destination, slot((18, 0), (19, 0)))
        XCTAssertEqual(planner(at: time(18, 1), work, asked: ["essay"]).preview()[0].destination, slot((8, 0), (9, 0), on: next))
        let gym = [item("gym", (9, 0), (10, 0), work: false)]
        XCTAssertEqual(planner(at: time(18, 1), gym, asked: ["gym"]).preview()[0].destination, slot((18, 5), (19, 5)))
        // Tomorrow is full until 18:30: an hour of work is not squeezed into that evening either.
        let full: [DayMoves.Span] = [(start: time(8, on: next), end: time(18, 30, on: next))]
        let p = planner(at: time(18, 1), work, asked: ["essay"], busy: full)
        XCTAssertEqual(p.preview()[0].destination, .noRoom)
        XCTAssertFalse(ReplanPlanner.canConfirm(p.preview()))
        XCTAssertTrue(p.drafts(p.preview()).isEmpty)
    }

    func testWhatIsWork() {
        func isWork(_ kind: String, link: String = "none", board: String? = nil, routine: Bool = false) -> Bool {
            Block(id: "b", day: day, startAt: "", endAt: "", title: "b", kind: kind, linkType: link, board: board).isWork(isRoutine: routine)
        }
        XCTAssertTrue(isWork("study"))
        XCTAssertTrue(isWork("life", link: "routine"), "a to-do")
        XCTAssertTrue(isWork("life", board: "applications"))
        XCTAssertFalse(isWork("health", link: "split"))
        XCTAssertFalse(isWork("life", link: "recipe"))
        XCTAssertFalse(isWork("life", link: "routine", routine: true))
        XCTAssertFalse(isWork("study", board: "interests"))
        XCTAssertFalse(isWork("free"))
    }

    func testMealsAndRoutinesNeverGoToAnotherDay() {
        let p = planner(at: time(23, 45), asked: ["lunch", "laundry", "moduleA"])
        let entries = p.preview()
        XCTAssertEqual(entries.map(\.destination), [slot((8, 0), (9, 30), on: next), .off, .off])
        XCTAssertEqual(ReplanPlanner.doneLine(entries), "Moved 1 block. 2 are for later.")
        XCTAssertFalse(p.canPick(p.items[3], on: next))
    }

    func testShorterBlocksFillTheGapsBeforeInHisOrder() {
        let items = [item("first", (9, 0), (9, 30)), item("second", (9, 30), (9, 45)), item("gym", (17, 0), (18, 0), work: false)]
        let p = planner(at: time(16, 0), items, asked: ["first", "second"])
        XCTAssertEqual(p.preview().map(\.destination), [slot((16, 0), (16, 30)), slot((16, 30), (16, 45))])
        let tight = [item("missed", (9, 0), (10, 0)), item("a", (12, 30), (13, 0)), item("b", (14, 0), (18, 30))]
        XCTAssertEqual(planner(at: time(12, 0), tight, asked: ["missed"]).preview()[0].destination, slot((13, 0), (14, 0)), "an exact fit")
    }

    func testTheClockCountsInWholeMinutes() {
        XCTAssertEqual(planner(at: time(16, 7)).earliest, time(16, 10))
        // 30 seconds on, Today still says 16:10 and the server still takes it, so a tap does too.
        XCTAssertEqual(planner(at: time(16, 10).addingTimeInterval(30)).earliest, time(16, 10))
    }

    func testAPickedTimeLandsClearOfWhatIsThere() {
        let p = planner(at: time(16, 7), busy: [(start: time(14, on: next), end: time(15, on: next))])
        let essay = p.items[1]
        XCTAssertEqual(p.landing(essay, near: time(9, on: next)), time(9, on: next))
        XCTAssertEqual(p.landing(essay, near: time(14, 30, on: next)), time(15, on: next))
        XCTAssertEqual(p.landing(essay, near: time(22, on: next)), time(17, 30, on: next), "work ends by the evening")
        XCTAssertNil(p.landing(essay, near: time(17)), "today has no gap that long left")
        XCTAssertFalse(p.canPick(essay, on: "2027-01-11"))
        XCTAssertTrue(p.canPick(essay, on: DayKey.key(day, addingDays: 60)))
        XCTAssertFalse(p.canPick(essay, on: DayKey.key(day, addingDays: 61)), "the server takes no day further on")
        // Only offered to lunch, so the gym may have it.
        XCTAssertEqual(p.landing(p.items[4], near: time(16, 10)), time(16, 10))
    }

    func testWhatIsSent() throws {
        let p = planner(at: time(16, 7))
        let drafts = p.drafts(p.preview(), newId: { "new" })
        XCTAssertEqual(drafts.map(\.type), ["missed_tomorrow", "replan_blocks"], "what leaves the day goes first")
        XCTAssertEqual(drafts[0].data["day"] as? String, next)
        XCTAssertEqual(drafts[0].data["start_at"] as? String, ISOTime.string(from: time(8, on: next)))
        XCTAssertEqual(drafts[0].data["new_block_id"] as? String, "new")
        let moves = try XCTUnwrap(drafts[1].data["moves"] as? [[String: Any]])
        XCTAssertEqual(moves.count, 1)
        XCTAssertEqual(moves[0]["choice"] as? String, "now")
        XCTAssertEqual(moves[0]["seen_start_at"] as? String, ISOTime.string(from: time(15, 15)))
        XCTAssertEqual(moves[0]["start_at"] as? String, ISOTime.string(from: time(16, 10)))
        // A server that takes no day is told none, and finds tomorrow's first gap itself.
        let old = planner(at: time(16, 7), picksDays: false)
        let sent = old.drafts(old.preview())[0]
        XCTAssertNil(sent.data["day"])
        XCTAssertNil(sent.data["start_at"])
        XCTAssertEqual(sent.data["shown_day"] as? String, next)
    }

    // MARK: From the day's blocks

    private func block(_ id: String, _ from: (Int, Int), _ to: (Int, Int), state: String = Block.statePlanned) -> Block {
        Block(id: id, day: day, startAt: ISOTime.string(from: time(from.0, from.1)), endAt: ISOTime.string(from: time(to.0, to.1)),
              title: id, kind: "study", state: state)
    }

    /// 11:05: the essay was missed; Lab is on now and not started, so it keeps its time.
    func testTheBlockOnNowKeepsItsTime() {
        let blocks = [block("essay", (9, 0), (10, 0)), block("lab", (11, 0), (12, 30))]
        XCTAssertEqual(ReplanPlanner.forDay(blocks, day: day, now: time(11, 5)).preview().map(\.destination), [slot((12, 30), (13, 30))])
        // Once it is over it was missed like any other.
        XCTAssertEqual(ReplanPlanner.forDay(blocks, day: day, now: time(12, 31)).preview().map(\.id), ["essay", "lab"])
    }

    /// The essay of 09:00 is started at 15:00: nothing is offered before its timer ends, and what waits
    /// behind it gets a time only when he asks.
    func testNewTimesGoAfterTheRunningTimer() {
        let blocks = [block("essay", (9, 0), (10, 0), state: Block.stateStarted), block("reading", (12, 0), (12, 30)),
                      block("email", (15, 0), (15, 20))]
        let timer = FocusTimerState(id: "t", blockId: "essay", title: "essay", firstStep: nil, area: "education", areaHex: "#E3175B",
                                    startedAt: time(15, 0).addingTimeInterval(-90), plannedMinutes: 60, extendedMinutes: 0)
        let p = ReplanPlanner.forDay(blocks, day: day, now: time(15, 10), timer: timer, withWaiting: true)
        XCTAssertEqual(p.preview().map(\.id), ["reading", "email"])
        XCTAssertEqual(p.preview().map(\.destination), [slot((16, 0), (16, 30)), slot((16, 30), (16, 50))])
        let missed = NowSummary.make(blocks, now: time(15, 10), timer: timer).missed
        XCTAssertEqual(ReplanPlanner.forDay(blocks, day: day, now: time(15, 10), timer: timer).preview().map(\.id), missed)
    }

    @MainActor
    func testTheDayShowsMissedBlocksAtTheirNewTimes() {
        let blocks = [block("essay", (9, 0), (10, 0)), block("lab", (11, 0), (12, 30)), block("late", (14, 0), (15, 0))]
        let p = ReplanPlanner.forDay(blocks, day: day, now: time(11, 5))
        let shown = TodayView.withNewTimes(blocks, p.preview(), day: day)
        XCTAssertEqual(shown.map(\.id), ["lab", "essay", "late"])
        XCTAssertEqual(shown[1].start, time(12, 30))
        XCTAssertEqual(blocks[0].start, time(9), "only for showing")
    }

    /// Keep These Times tapped twice, or after a change from the laptop: each block moves once.
    func testOnlyBlocksStillAsTheyWereAreMoved() {
        let blocks = [block("essay", (9, 0), (10, 0)), block("lab", (10, 0), (10, 30)), block("quiz", (10, 30), (11, 0))]
        let entries = ReplanPlanner.forDay(blocks, day: day, now: time(11, 5)).preview()
        XCTAssertEqual(ReplanPlanner.standing(entries, in: blocks), entries)
        blocks[0].startAt = ISOTime.string(from: time(11, 5))
        blocks[1].state = Block.stateDone
        XCTAssertEqual(ReplanPlanner.standing(entries, in: blocks).map(\.id), ["quiz"])
        XCTAssertEqual(ReplanPlanner.standing(entries, in: []), [])
        XCTAssertFalse(ReplanPlanner.canConfirm([]))
    }

    func testLengths() {
        XCTAssertEqual(ReplanPlanner.lengthText(minutes: 90), "1 Hr 30 Min")
        XCTAssertEqual(ReplanPlanner.lengthText(minutes: 50), "50 Min")
        XCTAssertEqual(ReplanPlanner.lengthText(minutes: 60), "1 Hr")
    }

    func testWhatALateStartSentOnIsSaid() throws {
        let answer = Data("""
        {"results": [{"id": "a", "result": "applied", "sent_on": [
          {"id": "later:1", "title": "Read Chapter 2", "day": "2027-01-06", "start_at": "2027-01-06T09:30:00.000Z"},
          {"id": "later:2", "title": "Lab Notes", "day": "2027-01-06", "start_at": "2027-01-06T11:00:00.000Z"}]}]}
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let sent = try XCTUnwrap(try decoder.decode(ActionsResponse.self, from: answer).results.first?.sentOn)
        XCTAssertEqual(SentOn.title(sent, today: "2027-01-05"), "2 Blocks Moved to Tomorrow")
        XCTAssertEqual(sent[0].when(today: "2027-01-05"), "Tomorrow, 09:30")
        XCTAssertEqual(SentOn.title([sent[0]], today: "2027-01-06"), "1 Block Moved to Today")
        let far = SentOn(id: "later:3", title: "Quiz", day: "2027-01-08", startAt: "2027-01-08T09:30:00.000Z")
        XCTAssertEqual(SentOn.title(sent + [far], today: "2027-01-05"), "3 Blocks Moved to Later Days")
        XCTAssertEqual(SentOn.read(try JSONEncoder().encode(sent)), sent)
    }
}
