import XCTest
@testable import Invictus

/// What Today leads with on the fixture day at different moments, and which blocks Replan asks about.
final class NowSummaryTests: XCTestCase {
    private let day = "2027-01-12"

    private func block(_ id: String, _ from: (Int, Int), _ to: (Int, Int), kind: String = "study",
                       state: String = Block.statePlanned) -> Block {
        Block(id: id, day: day,
              startAt: ISOTime.string(from: DayKey.date(day: day, hour: from.0, minute: from.1)!),
              endAt: ISOTime.string(from: DayKey.date(day: day, hour: to.0, minute: to.1)!),
              title: id, kind: kind, state: state)
    }

    private var blocks: [Block] {
        [block("porridge", (7, 0), (7, 30), kind: "health", state: Block.stateDone),
         block("moduleA", (8, 0), (9, 30)),
         block("shift", (10, 0), (15, 0), kind: "fixed"),
         block("lunch", (15, 15), (15, 45), kind: "health"),
         block("gym", (17, 0), (18, 0), kind: "health")]
    }

    private func at(_ h: Int, _ m: Int) -> Date { DayKey.date(day: day, hour: h, minute: m)! }

    func testTheBlockOnNowLeads() {
        let summary = NowSummary.make(blocks, now: at(8, 20))
        XCTAssertEqual(summary.lead, .current(id: "moduleA"))
        XCTAssertEqual(summary.missed, [], "the block on now is not missed")
        XCTAssertEqual(summary.featuredId, "moduleA")
    }

    func testInAGapTheNextBlockLeadsAndMissedOnesAreListed() {
        let summary = NowSummary.make(blocks, now: at(16, 10))
        XCTAssertEqual(summary.lead, .next(id: "gym"))
        XCTAssertEqual(summary.missed, ["moduleA", "lunch"])
    }

    func testAFixedBlockOnNowLeadsButIsNeverMissed() {
        let summary = NowSummary.make(blocks, now: at(11, 0))
        XCTAssertEqual(summary.lead, .current(id: "shift"))
        XCTAssertEqual(summary.missed, ["moduleA"])
    }

    func testEarlyMorningAndAfterTheLastBlock() {
        // Porridge is already done, so at 06:30 Module A is next.
        XCTAssertEqual(NowSummary.make(blocks, now: at(6, 30)).lead, .next(id: "moduleA"))
        let late = NowSummary.make(blocks, now: at(22, 0))
        XCTAssertEqual(late.lead, .dayDone)
        XCTAssertEqual(late.missed, ["moduleA", "lunch", "gym"])
        XCTAssertEqual(NowSummary.make([], now: at(9, 0)).lead, .noPlan)
    }

    @MainActor
    func testAStartedBlockLeadsWhileItRunsOver() {
        var day = blocks
        day[1] = block("moduleA", (8, 0), (9, 30), state: Block.stateStarted)
        day.insert(block("reading", (9, 30), (9, 55)), at: 2)
        // 20 minutes over: still the one on now, and the block behind it is waiting, not missed.
        let over = NowSummary.make(day, now: at(9, 50))
        XCTAssertEqual(over.lead, .current(id: "moduleA"))
        XCTAssertEqual(over.missed, [])
        // After its own end the block behind still waits, and counts as left like the one on now.
        let later = NowSummary.make(day, now: at(10, 5))
        XCTAssertEqual(later.missed, [])
        XCTAssertEqual(later.waiting, ["reading"])
        XCTAssertEqual(TodayView.blocksAhead(Array(day.prefix(3)), now: at(10, 5), summary: later).map(\.id), ["moduleA", "reading"])
        // Hours later he has most likely forgotten to end it.
        XCTAssertNotEqual(NowSummary.make(day, now: at(12, 31)).lead, .current(id: "moduleA"))
    }

    /// One word for a row, on the screen and in VoiceOver, and it is Today's.
    @MainActor
    func testAWaitingBlockIsNotMarkedMissed() {
        var day = blocks
        day[1] = block("moduleA", (8, 0), (9, 30), state: Block.stateStarted)
        day.insert(block("reading", (9, 30), (9, 55)), at: 2)
        let summary = NowSummary.make(day, now: at(10, 5))
        func row(_ block: Block, _ summary: NowSummary?) -> BlockCard {
            BlockCard(block: block, height: 0, role: .plain, expanded: false, now: at(10, 5), summary: summary)
        }
        let waiting = row(day[2], summary)
        XCTAssertFalse(waiting.isMissed)
        XCTAssertTrue(waiting.isWaiting)
        XCTAssertEqual(waiting.spokenState, "waiting")
        // He ends it: now it was missed.
        day[1] = block("moduleA", (8, 0), (9, 30), state: Block.stateDone)
        let missed = row(day[2], NowSummary.make(day, now: at(10, 5)))
        XCTAssertTrue(missed.isMissed)
        XCTAssertEqual(missed.spokenState, "missed")
        XCTAssertEqual(row(day[1], summary).spokenState, "done")
        XCTAssertTrue(row(day[2], nil).isMissed, "with no summary the clock decides")
    }

    /// Started late or early, a timer uses time its block was not planned for: that is not free either.
    func testTheTimeATimerUsesIsTaken() {
        var day = blocks
        day[1] = block("moduleA", (8, 0), (9, 30), state: Block.stateStarted)
        let late = timer("moduleA", from: at(15, 0), minutes: 60)
        func next(_ timer: FocusTimerState?) -> Date? {
            QuickWhen.next.start(minutes: 15, picked: at(15, 10), blocks: Array(day.prefix(3)), today: self.day,
                                 now: at(15, 10), timer: timer)
        }
        XCTAssertEqual(next(nil), at(15, 15))
        XCTAssertEqual(next(late), at(16, 0))
        // Gym at 17:00 started early: its planned hour is still held by the server.
        day[4] = block("gym", (17, 0), (18, 0), kind: "health", state: Block.stateStarted)
        let busy = QuickWhen.busy(day, day: self.day, except: "lunch", timer: timer("gym", from: at(15, 50), minutes: 60))
        XCTAssertFalse(DayMoves.isFree(at(16, 0), length: 900, busy: busy))
        XCTAssertFalse(DayMoves.isFree(at(17, 30), length: 900, busy: busy))
        XCTAssertTrue(DayMoves.isFree(at(18, 0), length: 900, busy: busy))
    }

    /// A shift he started (or its old timer) is over at its end: the next block leads, and is not kept waiting.
    func testAFixedBlockNeverRunsOver() {
        var day = blocks
        day[2] = block("shift", (10, 0), (15, 0), kind: "fixed", state: Block.stateStarted)
        XCTAssertEqual(NowSummary.make(day, now: at(14, 0)).lead, .current(id: "shift"))
        XCTAssertEqual(NowSummary.make(day, now: at(15, 20)).lead, .current(id: "lunch"))
        let after = NowSummary.make(day, now: at(16, 10), timer: timer("shift", from: at(10, 0), minutes: 300))
        XCTAssertEqual(after.lead, .next(id: "gym"))
        XCTAssertEqual(after.missed, ["moduleA", "lunch"])
    }

    private func timer(_ id: String, from start: Date, minutes: Int) -> FocusTimerState {
        FocusTimerState(id: "t", blockId: id, title: id, firstStep: nil, area: "education", areaHex: "#E3175B",
                        startedAt: start, plannedMinutes: minutes, extendedMinutes: 0)
    }

    /// Gym at 17:00, started at 16:10: it is on now by its timer, and nothing after that is missed.
    func testABlockStartedOutsideItsSlotIsOnNowWhileItsTimerRuns() throws {
        var day = blocks
        day[4] = block("gym", (17, 0), (18, 0), kind: "health", state: Block.stateStarted)
        day.append(block("reading", (16, 20), (16, 40)))
        let early = timer("gym", from: at(16, 10), minutes: 60)
        let summary = NowSummary.make(day, now: at(16, 50), timer: early)
        XCTAssertEqual(summary.lead, .current(id: "gym"))
        XCTAssertEqual(summary.missed, ["moduleA", "lunch"], "reading waits behind it")
        let span = try XCTUnwrap(NowSummary.span(day[4], timer: early))
        XCTAssertEqual(span.start, at(16, 10))
        XCTAssertEqual(span.end, at(17, 10))

        // Missed in the morning, started at 15:50 after its slot.
        day[4] = block("gym", (17, 0), (18, 0), kind: "health")
        day[1] = block("moduleA", (8, 0), (9, 30), state: Block.stateStarted)
        let late = timer("moduleA", from: at(15, 50), minutes: 90)
        XCTAssertEqual(NowSummary.make(day, now: at(17, 5), timer: late).lead, .current(id: "moduleA"))
        XCTAssertEqual(NowSummary.span(day[1], timer: late)?.start, at(15, 50))
        // Its time is up: still on now until he ends it, but not for ever.
        XCTAssertEqual(NowSummary.make(day, now: at(17, 40), timer: late).lead, .current(id: "moduleA"))
        XCTAssertNotEqual(NowSummary.make(day, now: at(20, 21), timer: late).lead, .current(id: "moduleA"))
        // Ended: the timer of a finished block counts for nothing.
        day[1] = block("moduleA", (8, 0), (9, 30), state: Block.stateDone)
        XCTAssertEqual(NowSummary.make(day, now: at(17, 5), timer: late).lead, .current(id: "gym"))
    }

    @MainActor
    func testTheCardCountsByTheTimer() {
        let gym = block("gym", (17, 0), (18, 0), kind: "health", state: Block.stateStarted)
        let card = NowCard(block: gym, isCurrent: true, now: at(16, 50), timer: timer("gym", from: at(16, 10), minutes: 60))
        XCTAssertEqual(card.kicker.when, "Now, Until 17:10")
        XCTAssertEqual(card.kicker.left, "20 Min Left")
        XCTAssertEqual(card.countNow, NowCard.Count(number: "20", unit: "Min Left"))
        XCTAssertEqual(NowCard(block: gym, isCurrent: true, now: at(17, 50)).kicker.when, "Now, Until 18:00")
    }

    func testAFixedBlockHasNoDoneBeforeItBegins() {
        let shift = blocks[2], gym = blocks[4]
        XCTAssertFalse(shift.canBeDone(at: at(8, 20)))
        XCTAssertTrue(shift.canBeDone(at: at(10, 0)))
        XCTAssertTrue(gym.canBeDone(at: at(8, 20)), "his own blocks can be done early")
    }

    @MainActor
    func testALengthIsWrittenOneWay() {
        let card = NowCard(block: blocks[1], isCurrent: true, now: at(8, 20))
        XCTAssertEqual(card.kicker.left, "1 Hr 10 Min Left")
        XCTAssertEqual(NowCard(block: blocks[1], isCurrent: false, now: at(6, 30)).kicker.left, "In 1 Hr 30 Min")
    }

    func testEarlierLineCountsDoneAndNotNeeded() {
        XCTAssertEqual(EarlierRow.count(done: 3, skipped: 0), "3 Done")
        XCTAssertEqual(EarlierRow.count(done: 3, skipped: 1), "3 Done, 1 Not Needed")
        XCTAssertEqual(EarlierRow.count(done: 0, skipped: 2), "2 Not Needed")
    }

    func testQuickAddTimes() {
        let now = at(9, 40)
        let day = blocks
        func start(_ when: QuickWhen, picked: Date? = nil) -> Date? {
            when.start(minutes: 30, picked: picked ?? now, blocks: day, today: self.day, now: now)
        }
        XCTAssertNil(start(.none))
        // 20 minutes before the shift and 15 before lunch are too short, so it goes after lunch.
        XCTAssertEqual(start(.next), at(15, 45))
        XCTAssertEqual(start(.later), at(18, 0))
        XCTAssertEqual(start(.tomorrow), DayKey.date(day: "2027-01-13", hour: 9, minute: 0))
        XCTAssertEqual(start(.pick, picked: at(20, 15)), at(20, 15))
    }

    @MainActor
    func testAFixedBlockIsNeverMissed() {
        let late = blocks[1]
        XCTAssertTrue(BlockCard.isMissed(late, now: at(9, 56)))
        XCTAssertFalse(BlockCard.isMissed(blocks[2], now: at(16, 0)), "a fixed block is never missed")
    }

    @MainActor
    func testTheRulerShowsTheDayTheClockIsIn() {
        XCTAssertEqual(TodayView.rulerDay(shown: "2027-01-12", clock: "2027-01-13"), "2027-01-13", "past midnight")
        XCTAssertEqual(TodayView.rulerDay(shown: "2027-01-13", clock: "2027-01-12"), "2027-01-13", "opened early")
    }

    @MainActor
    func testOnlyTheCardThatLeftComesBack() {
        let sight = LeadSight()
        sight.set("a", away: true)
        sight.set("b", away: false)
        XCTAssertEqual(sight.awayId, "a")
        sight.set("a", away: false)
        XCTAssertNil(sight.awayId)
    }

    func testALongSpinCoastsLonger() {
        XCTAssertEqual(StepDrag.coast(steps: 0), 0.28, accuracy: 0.001)
        XCTAssertEqual(StepDrag.coast(steps: -4), 0.84, accuracy: 0.001)
        XCTAssertEqual(StepDrag.coast(steps: 60), 1.7, accuracy: 0.001)
    }
}
