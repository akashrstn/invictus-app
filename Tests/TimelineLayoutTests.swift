import XCTest
import SwiftData
import SwiftUI
@testable import Invictus

/// The pure maths behind Today: where each block sits on the rail, where "now" falls,
/// which block is current and which is opened with Start, and which deadlines are due.
@MainActor
final class TimelineLayoutTests: XCTestCase {
    private let day = "2027-01-12"

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        DayKey.date(day: day, hour: hour, minute: minute) ?? Date.distantPast
    }

    private func item(_ id: String, _ from: (Int, Int), _ to: (Int, Int), finished: Bool = false) -> TimelineLayout.Item {
        TimelineLayout.Item(id: id, start: at(from.0, from.1), end: at(to.0, to.1), finished: finished)
    }

    /// The fixture day's first three blocks.
    private var morning: [TimelineLayout.Item] {
        [
            item("porridge", (7, 0), (7, 30), finished: true),
            item("module-a", (8, 0), (9, 30)),
            item("shift", (10, 0), (15, 0)),
        ]
    }

    // MARK: - Titles and lengths

    func testAModuleCodeIsSplitFromTheTitle() {
        let split = TimelineLayout.splitModuleCode("MECH0026 Analyse the lecture notes for the CW")
        XCTAssertEqual(split.code, "MECH0026")
        XCTAssertEqual(split.rest, "Analyse the lecture notes for the CW")
        XCTAssertNil(TimelineLayout.splitModuleCode("Money Backup Check").code)
        XCTAssertEqual(TimelineLayout.splitModuleCode("Money Backup Check").rest, "Money Backup Check")
        XCTAssertNil(TimelineLayout.splitModuleCode("MECH0026").code)
        XCTAssertNil(TimelineLayout.splitModuleCode("Porridge 1234 oats").code)
        XCTAssertNil(TimelineLayout.splitModuleCode("mech0026 lower case").code)
    }

    func testABlockWaitingBehindOneThatRunsOverIsNotOnNow() {
        let ten = ISOTime.parse("2027-01-12T10:00:00Z")!
        func item(_ id: String, _ from: Int, _ to: Int) -> TimelineLayout.Item {
            TimelineLayout.Item(id: id, start: ten.addingTimeInterval(Double(from) * 60), end: ten.addingTimeInterval(Double(to) * 60))
        }
        let items = [item("a", 0, 60), item("b", 60, 120), item("c", 120, 180)]
        let now = ten.addingTimeInterval(70 * 60)
        let over = TimelineLayout.marks(items, onNow: "a", now: now)
        XCTAssertEqual(over.current, "a")
        XCTAssertEqual(over.firstOpen, "b")
        let usual = TimelineLayout.marks(items, onNow: nil, now: now)
        XCTAssertEqual(usual.current, "b")
        XCTAssertEqual(usual.firstOpen, "c")
    }

    func testDurationText() {
        XCTAssertEqual(TimelineLayout.durationText(minutes: 25), "25 Min")
        XCTAssertEqual(TimelineLayout.durationText(minutes: 60), "1 Hr")
        XCTAssertEqual(TimelineLayout.durationText(minutes: 90), "1 Hr 30 Min")
    }

    @MainActor
    func testAgendaRowsPlaceNowAndFreeTime() {
        func block(_ id: String, _ start: String, _ end: String) -> Block {
            Block(id: id, day: "2027-01-12", startAt: "2027-01-12T\(start):00Z", endAt: "2027-01-12T\(end):00Z",
                  title: id, kind: "study")
        }
        let blocks = [block("a", "09:00", "09:40"), block("b", "09:50", "11:20"),
                      block("c", "11:35", "12:00"), block("d", "13:15", "14:45")]
        let now = ISOTime.parse("2027-01-12T09:45:00Z")!
        let ids = AgendaList<EmptyView>.rows(blocks, now: now).map(\.id)
        // Under 45 minutes free is only space; Now still goes there. 75 minutes before d: a slot.
        XCTAssertEqual(ids, ["a", "now", "b", "c", "gap-d", "d"])
        // The block on the Now card is left out, but its time is still not free.
        let inB = ISOTime.parse("2027-01-12T10:00:00Z")!
        XCTAssertEqual(AgendaList<EmptyView>.rows(blocks, now: inB, hiddenId: "b").map(\.id), ["a", "now", "c", "gap-d", "d"])
        // Free time after the last block, only when asked for and only when long enough.
        let eleven = ISOTime.parse("2027-01-12T23:00:00Z")!
        XCTAssertEqual(AgendaList<EmptyView>.rows(blocks, now: now, freeUntil: eleven).last?.id, "gap-last")
        let quarterPastThree = ISOTime.parse("2027-01-12T15:15:00Z")!
        XCTAssertEqual(AgendaList<EmptyView>.rows(blocks, now: now, freeUntil: quarterPastThree).last?.id, "d")
        // After the last block has started: no Now line at all.
        let late = ISOTime.parse("2027-01-12T14:00:00Z")!
        XCTAssertFalse(AgendaList<EmptyView>.rows(blocks, now: late).map(\.id).contains("now"))
        // A day still ahead: its free time starts at its first block, and Now is not on it.
        let nightBefore = ISOTime.parse("2027-01-11T22:00:00Z")!
        XCTAssertEqual(AgendaList<EmptyView>.rows(blocks, now: nightBefore, freeFrom: blocks[0].start).map(\.id),
                       ["a", "b", "c", "gap-d", "d"])
        // The day before, planning this one: free from waking at 08:00, and no Now line.
        let evening = ISOTime.parse("2027-01-11T21:00:00Z")!
        let eight = ISOTime.parse("2027-01-12T08:00:00Z")!
        XCTAssertEqual(AgendaList<EmptyView>.rows(blocks, now: evening, freeFrom: eight, freeUntil: eleven).map(\.id),
                       ["gap-a", "a", "b", "c", "gap-d", "d", "gap-last"])
        XCTAssertEqual(AgendaList<EmptyView>.rows([], now: evening, freeFrom: eight, freeUntil: eleven).map(\.id), ["gap-last"])
    }

    /// A timer started at 12:05 runs to 12:40, away from its block's own time: free from there, not from now.
    @MainActor
    func testFreeTimeBeginsWhenTheTimerEnds() throws {
        func at(_ time: String) throws -> Date { try XCTUnwrap(ISOTime.parse("2027-01-12T\(time)Z")) }
        let gym = Block(id: "gym", day: "2027-01-12", startAt: "2027-01-12T14:00:00Z", endAt: "2027-01-12T15:00:00Z",
                        title: "gym", kind: "health")
        func gaps(_ timerEnd: Date?) throws -> [Date] {
            AgendaList<EmptyView>.rows([gym], now: try at("12:10:00"), freeUntil: try at("16:00:00"), timerEnd: timerEnd)
                .compactMap { row -> Date? in
                    if case .gap(_, let start, _) = row { return start }
                    return nil
                }
        }
        XCTAssertEqual(try gaps(nil), [try at("12:10:00"), try at("15:00:00")])
        XCTAssertEqual(try gaps(try at("12:38:20")), [try at("12:40:00"), try at("15:00:00")])
        XCTAssertEqual(try gaps(try at("12:05:00")), [try at("12:10:00"), try at("15:00:00")], "it is over")
        XCTAssertEqual(try gaps(try at("13:30:00")), [try at("15:00:00")], "half an hour is only space")
    }

    /// At 07:30 with a wake time of 08:00 the day before is still open: it goes by its name.
    @MainActor
    func testOnlyTheClocksDayIsCalledToday() {
        XCTAssertEqual(TodayView.heading(dayKey: "2027-01-12", clockDay: "2027-01-12"), "Today")
        XCTAssertEqual(TodayView.heading(dayKey: "2027-01-12", clockDay: "2027-01-13"), "Tuesday")
        XCTAssertEqual(TodayView.heading(dayKey: "2027-01-13", clockDay: "2027-01-12"), "Wednesday")
    }

    @MainActor
    func testATimeTakenOffTheDayIsFree() {
        func block(_ id: String, _ start: String, _ end: String, state: String = Block.statePlanned) -> Block {
            Block(id: id, day: "2027-01-12", startAt: "2027-01-12T\(start):00Z", endAt: "2027-01-12T\(end):00Z",
                  title: id, kind: "study", state: state)
        }
        let now = ISOTime.parse("2027-01-12T09:00:00Z")!
        let off = [block("a", "09:00", "10:00"), block("b", "10:00", "11:00", state: Block.stateNotNeeded),
                   block("c", "11:00", "12:00")]
        // One slot over the whole hour, before the next real block and not before the one taken off.
        XCTAssertEqual(AgendaList<EmptyView>.rows(off, now: now).map(\.id), ["a", "now", "b", "gap-c", "c"])
        // A finished block did take its time.
        let done = [off[0], block("b", "10:00", "11:00", state: Block.stateDone), off[2]]
        XCTAssertEqual(AgendaList<EmptyView>.rows(done, now: now).map(\.id), ["a", "now", "b", "c"])
    }

    // MARK: - Slots

    func testBlocksSitAtTrueScaleAndNeverUnder44() {
        let layout = TimelineLayout(items: morning, dayStart: at(7))
        XCTAssertEqual(layout.slots.map(\.id), ["porridge", "module-a", "shift"])
        // 30 minutes is 33 points at 1.1 a minute: raised to 44.
        XCTAssertEqual(layout.slots[0].y, 0, accuracy: 0.001)
        XCTAssertEqual(layout.slots[0].height, 44, accuracy: 0.001)
        // 08:00 is 60 minutes after the start of the rail.
        XCTAssertEqual(layout.slots[1].y, 66, accuracy: 0.001)
        XCTAssertEqual(layout.slots[1].height, 99, accuracy: 0.001)
        XCTAssertEqual(layout.slots[2].y, 198, accuracy: 0.001)
        XCTAssertEqual(layout.slots[2].height, 330, accuracy: 0.001)
    }

    func testScaleAndMinimumAreParameters() {
        let layout = TimelineLayout(items: morning, dayStart: at(7), scale: 2, minHeight: 80)
        XCTAssertEqual(layout.slots[0].height, 80, accuracy: 0.001)
        XCTAssertEqual(layout.slots[1].y, 120, accuracy: 0.001)
        XCTAssertEqual(layout.slots[1].height, 180, accuracy: 0.001)
    }

    func testARaisedBlockPushesTheNextOneDown() {
        let items = [item("rice", (15, 15), (15, 45)), item("walk", (15, 45), (16, 0))]
        let layout = TimelineLayout(items: items, dayStart: at(15))
        XCTAssertEqual(layout.slots[0].y, 16.5, accuracy: 0.001)
        XCTAssertEqual(layout.slots[0].height, 44, accuracy: 0.001)
        // True place 49.5, but the first one now ends at 60.5: the next starts after the spacing.
        XCTAssertEqual(layout.slots[1].y, 60.5 + TimelineLayout.defaultSpacing, accuracy: 0.001)
        XCTAssertEqual(layout.slots[1].height, 44, accuracy: 0.001)
    }

    func testGapsAndTail() {
        let layout = TimelineLayout(items: morning, dayStart: at(7))
        XCTAssertEqual(layout.gapHeight(before: 0), 0, accuracy: 0.001)
        XCTAssertEqual(layout.gapHeight(before: 1), 22, accuracy: 0.001)
        XCTAssertEqual(layout.gapHeight(before: 2), 33, accuracy: 0.001)
        // The rail runs to the next whole hour after the last block: 15:00 is already whole.
        XCTAssertEqual(layout.railEnd, at(15))
        XCTAssertEqual(layout.tailHeight, 0, accuracy: 0.001)
        XCTAssertEqual(layout.totalHeight, 528, accuracy: 0.001)
    }

    // MARK: - Positions on the rail

    func testPositionsInBlocksGapsAndOutside() {
        let layout = TimelineLayout(items: morning, dayStart: at(7))
        XCTAssertEqual(layout.position(of: at(8, 30)), TimelineLayout.Mark(segment: .block(1), offset: 33))
        // 07:45 is halfway through the gap 07:30 to 08:00, which is 22 points high.
        XCTAssertEqual(layout.position(of: at(7, 45)), TimelineLayout.Mark(segment: .gap(before: 1), offset: 11))
        XCTAssertEqual(layout.position(of: at(7, 0)), TimelineLayout.Mark(segment: .block(0), offset: 0))
        XCTAssertNil(layout.position(of: at(6, 59)))
        XCTAssertNil(layout.position(of: at(16, 0)))
    }

    func testHourMarksRunTheLengthOfTheRail() {
        let layout = TimelineLayout(items: morning, dayStart: at(7))
        let marks = layout.hourMarks()
        XCTAssertEqual(marks.map(\.label), ["07:00", "08:00", "09:00", "10:00", "11:00", "12:00",
                                            "13:00", "14:00", "15:00"])
        XCTAssertEqual(marks[1].mark, TimelineLayout.Mark(segment: .block(1), offset: 0))
        XCTAssertEqual(marks[2].mark, TimelineLayout.Mark(segment: .block(1), offset: 66))
    }

    func testRailStartAndEndAreWholeHoursInLondon() {
        XCTAssertEqual(TimelineLayout.railStart(firstStart: at(7, 20), day: day), at(7))
        XCTAssertEqual(TimelineLayout.railStart(firstStart: nil, day: day), at(4))
        XCTAssertEqual(TimelineLayout.railEnd(lastEnd: at(21, 30)), at(22))
        XCTAssertEqual(TimelineLayout.railEnd(lastEnd: at(22)), at(22))
        // Summer time: 07:20 in London is 06:20 UTC; the hour is still London's.
        let summer = DayKey.date(day: "2027-07-12", hour: 7, minute: 20) ?? Date()
        XCTAssertEqual(TimelineLayout.railStart(firstStart: summer, day: "2027-07-12"),
                       DayKey.date(day: "2027-07-12", hour: 7, minute: 0))
        XCTAssertEqual(TimelineLayout.clock(summer), "07:20")
    }

    // MARK: - Current and first open

    func testCurrentBlockAndTheNextOneToStart() {
        let items = morning
        XCTAssertEqual(TimelineLayout.currentIndex(items, now: at(8, 20)), 1)
        XCTAssertEqual(TimelineLayout.firstOpenIndex(items, now: at(8, 20)), 2)
    }

    func testBeforeTheDayStartsTheFirstNotDoneBlockIsOpen() {
        XCTAssertNil(TimelineLayout.currentIndex(morning, now: at(6)))
        XCTAssertEqual(TimelineLayout.firstOpenIndex(morning, now: at(6)), 1)
    }

    func testAFinishedBlockIsNeverCurrent() {
        XCTAssertNil(TimelineLayout.currentIndex(morning, now: at(7, 10)))
        XCTAssertEqual(TimelineLayout.firstOpenIndex(morning, now: at(7, 10)), 1)
    }

    func testLateInTheDayTheFirstMissedBlockIsOffered() {
        XCTAssertNil(TimelineLayout.currentIndex(morning, now: at(23)))
        XCTAssertEqual(TimelineLayout.firstOpenIndex(morning, now: at(23)), 1)
    }

    func testAllFinishedOpensNothing() {
        let done = morning.map { TimelineLayout.Item(id: $0.id, start: $0.start, end: $0.end, finished: true) }
        XCTAssertNil(TimelineLayout.currentIndex(done, now: at(8, 20)))
        XCTAssertNil(TimelineLayout.firstOpenIndex(done, now: at(8, 20)))
    }

    func testMinutesLeftAndUntil() {
        let block = morning[1]
        XCTAssertEqual(TimelineLayout.minutesLeft(block, now: at(8, 20)), 70)
        XCTAssertEqual(TimelineLayout.minutesLeft(block, now: at(9, 29)), 1)
        XCTAssertEqual(TimelineLayout.clock(block.end), "09:30")
    }

    func testFirstStepLineFrom45Minutes() {
        XCTAssertFalse(TimelineLayout.showsStep(minutes: 44))
        XCTAssertTrue(TimelineLayout.showsStep(minutes: 45))
        XCTAssertTrue(TimelineLayout.showsStep(minutes: 90))
    }

    // MARK: - Due, and the foot line

    func testDueListsTheNextThreeDaysAndWhatIsLate() {
        let deadlines = [
            Deadline(key: "later", title: "Module B quiz", due: "2027-01-16"),
            Deadline(key: "in-three", title: "Module C essay", due: "2027-01-15"),
            Deadline(key: "today", title: "Module A coursework 1", due: "2027-01-12"),
            Deadline(key: "past", title: "Module D lab", due: "2027-01-11"),
            Deadline(key: "ticked", title: "Module E reading", due: "2027-01-13", ticked: true),
        ]
        let due = TimelineLayout.dueSoon(deadlines, today: day)
        // One not ticked stays after its day.
        XCTAssertEqual(due.map(\.key), ["past", "today", "ticked", "in-three"])
        deadlines[3].ticked = true
        XCTAssertFalse(TimelineLayout.dueSoon(deadlines, today: day).map(\.key).contains("past"))
    }

    func testDueLabels() {
        XCTAssertEqual(TimelineLayout.dueLabel("2027-01-11", today: day), "Overdue by 1 Day")
        XCTAssertEqual(TimelineLayout.dueLabel("2027-01-05", today: day), "Overdue by 7 Days")
        XCTAssertEqual(TimelineLayout.dueLabel("2027-01-12", today: day), "Due Today")
        XCTAssertEqual(TimelineLayout.dueLabel("2027-01-13", today: day), "Due Tomorrow")
        XCTAssertEqual(TimelineLayout.dueLabel("2027-01-15", today: day), "Due in 3 Days")
    }

    func testFootLine() {
        XCTAssertEqual(TimelineLayout.footerLine(smallTasks: 2, stuck: 2), "2 Small Tasks, 2 Things Stuck")
        XCTAssertEqual(TimelineLayout.footerLine(smallTasks: 1, stuck: 0), "1 Small Task")
        XCTAssertEqual(TimelineLayout.footerLine(smallTasks: 0, stuck: 1), "1 Thing Stuck")
        XCTAssertNil(TimelineLayout.footerLine(smallTasks: 0, stuck: 0))
    }

    @MainActor
    func testCollapseAllAndOpenAll() {
        // Auto: the current and the first open block are open.
        XCTAssertTrue(TodayView.isOpen(role: .current, finished: false, mode: .auto, tapped: false))
        XCTAssertTrue(TodayView.isOpen(role: .firstOpen, finished: false, mode: .auto, tapped: false))
        XCTAssertFalse(TodayView.isOpen(role: .plain, finished: false, mode: .auto, tapped: false))
        // Collapse all: only the current one.
        XCTAssertTrue(TodayView.isOpen(role: .current, finished: false, mode: .collapsed, tapped: false))
        XCTAssertFalse(TodayView.isOpen(role: .firstOpen, finished: false, mode: .collapsed, tapped: false))
        XCTAssertFalse(TodayView.isOpen(role: .plain, finished: false, mode: .collapsed, tapped: false))
        // Open all: every block not ticked off, plus the current one; a ticked block closes.
        XCTAssertTrue(TodayView.isOpen(role: .plain, finished: false, mode: .open, tapped: false))
        XCTAssertFalse(TodayView.isOpen(role: .plain, finished: true, mode: .open, tapped: false))
        XCTAssertTrue(TodayView.isOpen(role: .current, finished: true, mode: .open, tapped: false))
        // A tap still flips one block.
        XCTAssertTrue(TodayView.isOpen(role: .plain, finished: false, mode: .collapsed, tapped: true))
        XCTAssertFalse(TodayView.isOpen(role: .plain, finished: false, mode: .open, tapped: true))
    }

    func testOnlyBlocksStillToComeCountAsLeft() {
        let missed = Block(id: "m", day: "2027-01-12", startAt: "2027-01-12T09:00:00Z", endAt: "2027-01-12T10:00:00Z",
                           title: "Missed", kind: "study")
        let done = Block(id: "d", day: "2027-01-12", startAt: "2027-01-12T15:00:00Z", endAt: "2027-01-12T16:00:00Z",
                         title: "Done", kind: "study")
        done.state = Block.stateDone
        let ahead = Block(id: "a", day: "2027-01-12", startAt: "2027-01-12T14:00:00Z", endAt: "2027-01-12T15:00:00Z",
                          title: "Ahead", kind: "study")
        let now = ISOTime.parse("2027-01-12T12:00:00Z")!
        XCTAssertEqual(TodayView.blocksAhead([missed, done, ahead], now: now).map(\.id), ["a"])
        let late = ISOTime.parse("2027-01-12T23:30:00Z")!
        XCTAssertTrue(TodayView.blocksAhead([missed, done, ahead], now: late).isEmpty)
    }

    func testPlanTomorrowStaysOnceTomorrowIsPlanned() {
        func offers(_ day: String, _ planned: Bool) -> Bool {
            TodayView.offersNight(dayKey: day, clockDay: "2027-01-12", nextPlanned: planned)
        }
        XCTAssertTrue(offers("2027-01-12", false))
        XCTAssertTrue(offers("2027-01-12", true), "he may still change it")
        XCTAssertFalse(offers("2027-01-13", false), "opened early")
        // Before his wake time the old day shows: today can still be planned, a planned one is opened.
        XCTAssertTrue(offers("2027-01-11", false))
        XCTAssertFalse(offers("2027-01-11", true))
    }

    func testDayDoneLineSaysWhetherTomorrowIsPlanned() {
        XCTAssertEqual(TodayView.dayDoneDetail(tomorrowPlanned: true, offersNight: false), "Nothing left to start. Tomorrow is planned.")
        XCTAssertEqual(TodayView.dayDoneDetail(tomorrowPlanned: false, offersNight: true), "Nothing left to start. Plan tomorrow below.")
        XCTAssertEqual(TodayView.dayDoneDetail(tomorrowPlanned: false, offersNight: false), "Nothing left to start.")
    }

    func testSwipesCountByDistanceOrAFlickTheSameWay() {
        XCTAssertEqual(SwipeRule.outcome(distance: 90, speed: 0, right: true, left: true), .right)
        XCTAssertEqual(SwipeRule.outcome(distance: -90, speed: 0, right: true, left: true), .left)
        XCTAssertEqual(SwipeRule.outcome(distance: 40, speed: 0, right: true, left: true), .none)
        XCTAssertEqual(SwipeRule.outcome(distance: 40, speed: 900, right: true, left: true), .right)
        // Pulled one way and thrown back: he changed his mind.
        XCTAssertEqual(SwipeRule.outcome(distance: 40, speed: -900, right: true, left: true), .none)
        // Nothing on that side.
        XCTAssertEqual(SwipeRule.outcome(distance: 200, speed: 0, right: false, left: true), .none)
        XCTAssertLessThan(SwipeRule.shown(100, right: false, left: true), 20)
        XCTAssertEqual(SwipeRule.shown(-50, right: true, left: true), -50)
    }
}
