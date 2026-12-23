import XCTest
@testable import Invictus

/// The rules of "Plan tomorrow": the hours, where one tap lands, the order of what waits.
final class NightPlanTests: XCTestCase {
    private let day = "2027-01-13"
    private var tonight: Date { DayKey.date(day: "2027-01-12", hour: 21, minute: 30)! }

    private func at(_ h: Int, _ m: Int = 0) -> Date { DayKey.date(day: day, hour: h, minute: m)! }
    private func span(_ a: (Int, Int), _ b: (Int, Int)) -> DayMoves.Span { (at(a.0, a.1), at(b.0, b.1)) }
    private func window(_ wake: String? = nil, _ sleep: String? = nil, now: Date? = nil) -> NightPlan.Window {
        NightPlan.window(day: day, wake: wake, sleep: sleep, now: now ?? tonight)
    }

    // MARK: - The hours

    func testTheDayRunsFromWakeToSleep() {
        XCTAssertEqual(window(), NightPlan.Window(start: at(8), end: at(23)))
        XCTAssertEqual(window("09:30", "22:15"), NightPlan.Window(start: at(9, 30), end: at(22, 15)))
        // 00:30 is late that night, not the start of the day.
        XCTAssertEqual(window("10:00", "00:30").end, at(23).addingTimeInterval(90 * 60))
    }

    func testTimesThatCannotBeReadFallBack() {
        XCTAssertEqual(window("late", "25:00"), window())
        XCTAssertEqual(window("03:00", nil), window(), "before 04:00 is still the day before")
        XCTAssertEqual(window("09:00", "08:00").end, at(23), "sleep before wake is not a day")
    }

    func testNeverStartsInThePast() {
        XCTAssertEqual(window(now: at(9, 2)).start, at(9, 5))
    }

    // MARK: - Where a tap lands

    func testATapTakesTheFirstFreeTimeThatFits() {
        let busy = [span((8, 0), (8, 15)), span((8, 40), (10, 0)), span((14, 0), (15, 0))]
        XCTAssertEqual(NightPlan.firstStart(minutes: 25, window: window(), busy: busy), at(8, 15))
        XCTAssertEqual(NightPlan.firstStart(minutes: 30, window: window(), busy: busy), at(10))
        XCTAssertEqual(NightPlan.firstStart(minutes: 300, window: window(), busy: busy), at(15))
        XCTAssertNil(NightPlan.firstStart(minutes: 600, window: window(), busy: busy))
    }

    func testTappingOneAfterAnotherFillsTheDayInOrder() {
        var busy = [span((8, 0), (8, 15)), span((10, 0), (11, 30))]
        var starts: [Date] = []
        for minutes in [30, 45, 30, 60] {
            let start = NightPlan.firstStart(minutes: minutes, window: window(), busy: busy)!
            starts.append(start)
            busy.append((start, start.addingTimeInterval(TimeInterval(minutes * 60))))
        }
        XCTAssertEqual(starts, [at(8, 15), at(8, 45), at(9, 30), at(11, 30)])
    }

    func testOpeningsAreTheFreeStretchesLongEnough() {
        // Overlapping blocks, one that began before he wakes and one that runs past the end.
        let busy = [span((7, 0), (8, 20)), span((9, 0), (10, 0)), span((9, 30), (11, 2)), span((22, 0), (23, 30))]
        XCTAssertEqual(NightPlan.openings(minutes: 45, window: window(), busy: busy).map(\.start), [at(11, 5)])
        let short = NightPlan.openings(minutes: 30, window: window(), busy: busy)
        XCTAssertEqual(short.map(\.start), [at(8, 20), at(11, 5)])
        XCTAssertEqual(short.map(\.end), [at(9), at(22)])
        XCTAssertEqual(NightPlan.openings(minutes: 30, window: window(), busy: []).map(\.end), [at(23)])
        XCTAssertTrue(NightPlan.openings(minutes: 30, window: window(), busy: [span((6, 0), (23, 0))]).isEmpty)
    }

    func testTheFirstOpeningIsWhereATapLands() {
        let busy = [span((8, 0), (9, 0)), span((9, 20), (12, 0))]
        for minutes in [15, 20, 30, 90] {
            XCTAssertEqual(NightPlan.openings(minutes: minutes, window: window(), busy: busy).first?.start,
                           NightPlan.firstStart(minutes: minutes, window: window(), busy: busy))
        }
    }

    // MARK: - Events

    func testOnlyEventsTheDayDoesNotHoldAreAdded() {
        let events = [(title: "Lab", start: "14:00", end: "15:00"), (title: "Dentist", start: "16:00", end: "16:00"),
                      (title: "Night bus", start: "00:30", end: "01:00"), (title: "Odd", start: "bad", end: "x")]
        let missing = NightPlan.missingEvents(events, day: day, held: [(title: "Lab", start: at(14))])
        XCTAssertEqual(missing.map(\.title), ["Dentist"])
        XCTAssertEqual(missing.first?.end, at(17), "with no end it is taken as an hour")
        XCTAssertEqual(NightPlan.missingEvents(events, day: day, held: [(title: "Lab", start: at(9))]).count, 2)
    }

    // MARK: - What waits

    func testToDosDueByThatDayComeFirstThenHisOrder() {
        let todos = [
            NightPlan.ToDo(id: "new", title: "Not synced", due: nil, rank: nil),
            NightPlan.ToDo(id: "b", title: "Second", due: "2027-02-01", rank: "b"),
            NightPlan.ToDo(id: "a", title: "First", due: nil, rank: "a"),
            NightPlan.ToDo(id: "due", title: "Due that day", due: day, rank: "z"),
            NightPlan.ToDo(id: "late", title: "Overdue", due: "2027-01-10", rank: "y"),
            NightPlan.ToDo(id: "placed", title: "Placed", due: day, rank: "a"),
        ]
        XCTAssertEqual(NightPlan.waiting(todos, placedTitles: ["Placed"], day: day).map(\.id),
                       ["late", "due", "a", "b", "new"])
    }

    // MARK: - Review

    func testReviewSplitsDoneFromLeftOver() {
        func past(_ id: String, _ state: String, _ kind: String = "study", chunk: Bool = false, back: Bool = false) -> NightPlan.Past {
            NightPlan.Past(id: id, title: id, state: state, kind: kind, hasChunk: chunk, comesBack: back)
        }
        let review = NightPlan.review([
            past("done", "done"), past("missed", "planned"), past("running", "started"), past("off", "not_needed"),
            past("shift", "planned", "fixed"), past("evening", "planned", "free"),
            past("guitar", "planned", "free", chunk: true), past("teeth", "planned", "life", back: true),
        ])
        XCTAssertEqual(review.done.map(\.id), ["done"])
        XCTAssertEqual(review.left.map(\.id), ["missed", "running", "guitar", "teeth"])
        XCTAssertEqual(review.left.filter(\.canCarry).map(\.id), ["missed", "guitar"])
    }

    // MARK: - What the server still needs

    func testOnlyPicksWithNoBlockWait() {
        XCTAssertTrue(NightPlan.hasWaitingPicks([(id: "1", type: "chunk")], blockIds: [], sent: true))
        XCTAssertFalse(NightPlan.hasWaitingPicks([(id: "1", type: "chunk")], blockIds: ["pick:1"], sent: false))
        XCTAssertTrue(NightPlan.hasWaitingPicks([(id: "2", type: "wish")], blockIds: [], sent: false))
        XCTAssertFalse(NightPlan.hasWaitingPicks([(id: "2", type: "wish")], blockIds: [], sent: true))
        XCTAssertFalse(NightPlan.hasWaitingPicks([(id: "3", type: "gym"), (id: "4", type: nil)], blockIds: [], sent: false))
    }
}
