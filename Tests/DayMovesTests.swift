import XCTest
@testable import Invictus

/// Where dragged blocks land, the next free time, and pushing the day back after a block ran over.
final class DayMovesTests: XCTestCase {
    private let day = "2027-01-12"

    private func at(_ h: Int, _ m: Int = 0) -> Date { DayKey.date(day: day, hour: h, minute: m)! }
    private func span(_ a: (Int, Int), _ b: (Int, Int)) -> DayMoves.Span { (at(a.0, a.1), at(b.0, b.1)) }
    private func item(_ id: String, _ a: (Int, Int), _ b: (Int, Int), movable: Bool = true) -> DayPush.Item {
        DayPush.Item(id: id, title: id, start: at(a.0, a.1), end: at(b.0, b.1), movable: movable)
    }

    // MARK: - Landing

    func testLandsOnTheNearestFiveMinutesWhenFree() {
        let start = DayMoves.landing(near: at(13, 12), length: 30 * 60, busy: [span((12, 0), (12, 30))],
                                     earliest: at(9), latest: at(23))
        XCTAssertEqual(start, at(13, 10))
    }

    func testLandsBesideABlockItWasDroppedOn() {
        let busy = [span((12, 0), (13, 0))]
        XCTAssertEqual(DayMoves.landing(near: at(12, 45), length: 1800, busy: busy, earliest: at(9), latest: at(23)), at(13))
        XCTAssertEqual(DayMoves.landing(near: at(11, 50), length: 1800, busy: busy, earliest: at(9), latest: at(23)), at(11, 30))
    }

    func testNeverLandsInThePastOrPastTheEnd() {
        XCTAssertEqual(DayMoves.landing(near: at(8), length: 1800, busy: [], earliest: at(10, 2), latest: at(23)), at(10, 5))
        XCTAssertEqual(DayMoves.landing(near: at(23), length: 3600, busy: [], earliest: at(10), latest: at(23)), at(22))
        XCTAssertNil(DayMoves.landing(near: at(12), length: 3600, busy: [span((9, 0), (23, 0))], earliest: at(9), latest: at(23)))
    }

    func testNextFreeSkipsGapsThatAreTooShort() {
        let busy = [span((10, 0), (11, 0)), span((11, 20), (12, 0))]
        XCTAssertEqual(DayMoves.nextFree(length: 1800, from: at(10, 30), busy: busy, latest: at(23)), at(12))
        XCTAssertEqual(DayMoves.nextFree(length: 1200, from: at(10, 30), busy: busy, latest: at(23)), at(11))
        XCTAssertNil(DayMoves.nextFree(length: 3600, from: at(22, 30), busy: [], latest: at(23)))
    }

    // MARK: - Heights to times

    func testTimeRunsEvenlyBetweenRowEdges() {
        let knots = [DayMoves.Knot(y: 0, time: at(9)), DayMoves.Knot(y: 100, time: at(10)),
                     DayMoves.Knot(y: 150, time: at(12))]
        XCTAssertEqual(DayMoves.time(at: 50, knots: knots), at(9, 30))
        XCTAssertEqual(DayMoves.time(at: 125, knots: knots), at(11))
        XCTAssertEqual(DayMoves.time(at: -20, knots: knots), at(8, 40), "a minute a point above the first row too")
        XCTAssertEqual(DayMoves.time(at: 180, knots: knots), at(12, 30))
        XCTAssertNil(DayMoves.time(at: 10, knots: []))
    }

    func testTimeNeverRunsBackwards() {
        let knots = [DayMoves.Knot(y: 0, time: at(9)), DayMoves.Knot(y: 40, time: at(11)),
                     DayMoves.Knot(y: 50, time: at(10)), DayMoves.Knot(y: 100, time: at(12))]
        XCTAssertGreaterThanOrEqual(DayMoves.time(at: 55, knots: knots)!, at(11))
    }

    // MARK: - Pushing the day back

    private var rest: [DayPush.Item] {
        [item("lunch", (12, 30), (13, 0)), item("dam", (15, 0), (16, 30)), item("shift", (17, 0), (18, 0), movable: false),
         item("dinner", (18, 30), (19, 0))]
    }

    func testRanIntoOnlyWhenTheNextOneShouldHaveBegun() {
        XCTAssertTrue(DayPush.ranInto(rest, endedStart: at(11), now: at(12, 40)))
        XCTAssertFalse(DayPush.ranInto(rest, endedStart: at(11), now: at(12, 20)), "it ran over into free time")
        XCTAssertFalse(DayPush.ranInto([item("early", (8, 0), (8, 30))], endedStart: at(11), now: at(12, 40)),
                       "a block missed earlier is not this one's doing")
    }

    /// Measured by when it really ran, not by its slot alone.
    func testItAsksAlsoWhenABlockRanAwayFromItsSlot() {
        let day = [item("essay", (9, 0), (10, 0)), item("lab", (11, 0), (12, 30)), item("lunch", (12, 30), (13, 0))]
        let slot = span((9, 0), (10, 0))
        // On time and 20 minutes over, into nothing; then over Lab.
        XCTAssertFalse(DayPush.shouldAsk(Array(day.dropFirst()), planned: slot, ran: slot, now: at(10, 20)))
        XCTAssertTrue(DayPush.shouldAsk(Array(day.dropFirst()), planned: slot, ran: slot, now: at(11, 5)))
        // The essay of 09:00 started at 11:00 and ended at 13:40: past its slot by more than 3 hours.
        XCTAssertTrue(DayPush.shouldAsk(Array(day.dropFirst()), planned: slot, ran: span((11, 0), (12, 0)), now: at(13, 40)))
        // Lab of 11:00 started at 08:45 and ended at 10:15, over the essay.
        let early = [day[0], day[2]]
        XCTAssertTrue(DayPush.shouldAsk(early, planned: span((11, 0), (12, 30)), ran: span((8, 45), (10, 15)), now: at(10, 15)))
        XCTAssertFalse(DayPush.shouldAsk(early, planned: span((11, 0), (12, 30)), ran: span((11, 0), (12, 30)), now: at(12, 20)))
        // The essay started at 11:20, in place of Lab that was due at 11:00; not over one missed before it.
        XCTAssertTrue(DayPush.shouldAsk(Array(day.dropFirst()), planned: slot, ran: span((11, 20), (11, 30)), now: at(11, 30)))
        XCTAssertEqual(DayPush.began(Array(day.dropFirst()), planned: slot, ran: span((11, 20), (11, 30))), at(11))
        XCTAssertFalse(DayPush.shouldAsk([day[1]], planned: slot, ran: span((14, 0), (14, 10)), now: at(14, 10)))
        // Forgotten, and ended in the evening.
        XCTAssertFalse(DayPush.shouldAsk(day, planned: slot, ran: slot, now: at(13, 1)))
    }

    @MainActor
    func testTheQuestionWritesLongTimesInHours() {
        let push = DayPush(minutes: 75, moves: [DayPush.Move(id: "lunch", title: "Lunch", start: at(13), end: at(14))], unplaced: [])
        XCTAssertEqual(RanOverSheet.detail(title: "Essay", push: push), "Essay went into Lunch, which is now 1 hr 15 min late.")
    }

    func testPushingEverythingMovesEachByTheSameTimeAroundFixedBlocks() {
        let push = DayPush.make(rest, endedStart: at(11), now: at(12, 48), latest: at(23, 59), reach: .everything)
        XCTAssertEqual(push.minutes, 20)
        XCTAssertEqual(push.moves.map(\.id), ["lunch", "dam", "dinner"])
        XCTAssertEqual(push.moves.map(\.start), [at(12, 50), at(15, 20), at(18, 50)])
        XCTAssertEqual(push.moves.first?.end, at(13, 20))
        XCTAssertEqual(push.sendOrder.map(\.id), ["dinner", "dam", "lunch"])
        XCTAssertTrue(push.unplaced.isEmpty)
    }

    func testAPushedBlockGoesAfterAFixedOneItWouldHit() {
        let items = [item("a", (12, 0), (13, 0)), item("lecture", (13, 0), (14, 0), movable: false), item("b", (14, 0), (14, 30))]
        let push = DayPush.make(items, endedStart: at(11), now: at(12, 30), latest: at(23), reach: .everything)
        XCTAssertEqual(push.moves.map(\.start), [at(14), at(15)])
    }

    /// The block that ended sat inside a long shift: the shift began first, but its time is taken.
    func testAPushGoesRoundAFixedBlockThatBeganEarlier() {
        let items = [item("shift", (9, 0), (17, 0), movable: false), item("early", (8, 0), (8, 30)), item("b", (12, 0), (12, 30))]
        for reach in [DayPush.Reach.everything, .overlapsOnly] {
            let push = DayPush.make(items, endedStart: at(11), now: at(12, 20), latest: at(23), reach: reach)
            XCTAssertEqual(push.moves.map(\.id), ["b"])
            XCTAssertEqual(push.moves.map(\.start), [at(17)])
        }
    }

    func testThePageScrollsOnlyNearItsEdges() {
        XCTAssertEqual(EdgeScroll.step(y: 400, top: 60, bottom: 700), 0)
        XCTAssertEqual(EdgeScroll.step(y: 60, top: 60, bottom: 700), -EdgeScroll.fastest)
        XCTAssertEqual(EdgeScroll.step(y: 105, top: 60, bottom: 700), -EdgeScroll.fastest / 2)
        XCTAssertEqual(EdgeScroll.step(y: 760, top: 60, bottom: 700), EdgeScroll.fastest, "past the edge it goes no faster")
        XCTAssertEqual(EdgeScroll.step(y: 100, top: 60, bottom: 200), 0, "no room to tell the edges apart")
    }

    func testOnlyWhatIsInTheWayMoves() {
        let push = DayPush.make(rest, endedStart: at(11), now: at(12, 48), latest: at(23), reach: .overlapsOnly)
        XCTAssertEqual(push.moves, [DayPush.Move(id: "lunch", title: "lunch", start: at(12, 50), end: at(13, 20))])
    }

    func testABlockThatNoLongerFitsIsNamed() {
        let push = DayPush.make([item("a", (21, 0), (22, 0)), item("b", (22, 0), (22, 50))], endedStart: at(20),
                                now: at(21, 30), latest: at(23), reach: .everything)
        XCTAssertEqual(push.moves.map(\.id), ["a"])
        XCTAssertEqual(push.unplaced, ["b"])
    }
}
