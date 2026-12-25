import XCTest
@testable import Invictus

/// The per-block replan's arithmetic: who is asked, where Now lands, Later and Keep, no room,
/// exact fits and gaps too short, and the action it sends.
final class ReplanPlannerTests: XCTestCase {
    private let day = "2027-01-12"

    private func time(_ h: Int, _ m: Int) -> Date { DayKey.date(day: day, hour: h, minute: m)! }

    private func item(_ id: String, _ from: (Int, Int), _ to: (Int, Int), state: String = Block.statePlanned,
                      fixed: Bool = false, board: Bool = false) -> ReplanPlanner.Item {
        let start = time(from.0, from.1), end = time(to.0, to.1)
        return ReplanPlanner.Item(id: id, title: id, start: start, end: end,
                                  startText: ISOTime.string(from: start), endText: ISOTime.string(from: end),
                                  state: state, isFixed: fixed, onBoard: board)
    }

    /// The fixture day: porridge done, Module A 08:00-09:30 (board), shift 10:00-15:00 (fixed),
    /// lunch 15:15-15:45, gym 17:00-18:00, laundry 18:30-19:00, free evening 20:00-21:30.
    private var fixtureDay: [ReplanPlanner.Item] {
        [item("porridge", (7, 0), (7, 30), state: Block.stateDone),
         item("moduleA", (8, 0), (9, 30), board: true),
         item("shift", (10, 0), (15, 0), fixed: true),
         item("lunch", (15, 15), (15, 45)),
         item("gym", (17, 0), (18, 0)),
         item("laundry", (18, 30), (19, 0)),
         item("evening", (20, 0), (21, 30))]
    }

    private func planner(at now: Date, items: [ReplanPlanner.Item]? = nil) -> ReplanPlanner {
        ReplanPlanner(items: items ?? fixtureDay, now: now, latestEnd: time(0, 0))
    }

    func testOnlyMissedPlannedUnfixedBlocksAreAsked() {
        let p = planner(at: time(16, 10))
        XCTAssertEqual(p.affected.map(\.id), ["moduleA", "lunch"])
        // At 10:20 the shift is under way, but it is fixed: never asked.
        XCTAssertEqual(planner(at: time(10, 20)).affected.map(\.id), ["moduleA"])
        // A started block is under way: not asked.
        var day = fixtureDay
        day[1].state = Block.stateStarted
        XCTAssertEqual(planner(at: time(9, 0), items: day).affected.map(\.id), [])
    }

    func testNowFillsTheNextFreeTimeInHisOrderAndLeavesOthersAlone() {
        let p = planner(at: time(16, 7))
        let entries = p.preview(p.defaultChoices())
        // Earliest 16:10. Module A is 90 min: 16:10-17:40 hits gym at 17:00, 18:00-19:30 hits
        // laundry, 19:00-20:30 hits the evening, so 21:30-23:00.
        XCTAssertEqual(entries[0].destination, .slot(start: time(21, 30), end: time(23, 0)))
        // Lunch (30 min) fits the gap before the gym, which Module A did not.
        XCTAssertEqual(entries[1].destination, .slot(start: time(16, 10), end: time(16, 40)))
    }

    func testNowKeepsHisOrderWhereBothFit() {
        let items = [item("first", (9, 0), (9, 30)), item("second", (9, 30), (9, 45)), item("gym", (17, 0), (18, 0))]
        let p = planner(at: time(16, 0), items: items)
        XCTAssertEqual(p.preview(p.defaultChoices()).map(\.destination),
                       [.slot(start: time(16, 0), end: time(16, 30)), .slot(start: time(16, 30), end: time(16, 45))])
    }

    func testLaterAndKeepFreeOrHoldTime() {
        let p = planner(at: time(16, 7))
        let entries = p.preview(["moduleA": .later, "lunch": .now])
        XCTAssertEqual(entries[0].destination, .off(onBoard: true))
        // With Module A gone, lunch takes the first free 30 minutes: 16:10-16:40.
        XCTAssertEqual(entries[1].destination, .slot(start: time(16, 10), end: time(16, 40)))
        let kept = p.preview(["moduleA": .keep, "lunch": .later])
        XCTAssertEqual(kept[0].destination, .stays)
        XCTAssertEqual(kept[1].destination, .off(onBoard: false))
        XCTAssertEqual(ReplanPlanner.destinationText(kept[0]), "Stays at 08:00")
        XCTAssertEqual(ReplanPlanner.destinationText(kept[1]), "Comes Off Today, 30 Min")
        XCTAssertEqual(ReplanPlanner.destinationText(entries[0]), "Back to Its Board, 1 Hr 30 Min")
        XCTAssertEqual(ReplanPlanner.destinationText(entries[1]), "Today 16:10 to 16:40, 30 Min")
        XCTAssertEqual(p.reasonText(entries[0], in: entries), "Off today. Its board offers it again tonight.")
        XCTAssertEqual(p.reasonText(entries[1], in: entries), "Starts at the next free time.")
        XCTAssertEqual(p.reasonText(kept[0], in: kept), "Shown as missed. Nothing moves.")
    }

    func testAnExactFitIsUsedAndAShortGapIsSkipped() {
        // Now 12:00; a 60 min block missed at 09:00; free gaps 12:00-12:30 (too short) and
        // 13:00-14:00 (exact).
        let items = [item("missed", (9, 0), (10, 0)),
                     item("a", (12, 30), (13, 0)),
                     item("b", (14, 0), (23, 30))]
        let p = planner(at: time(12, 0), items: items)
        let entries = p.preview(p.defaultChoices())
        XCTAssertEqual(entries[0].destination, .slot(start: time(13, 0), end: time(14, 0)))
        XCTAssertEqual(p.reasonText(entries[0], in: entries), "Fits exactly between a and b.")
    }

    func testSuggestionsUseNowWhereItFitsElseLaterOrKeep() {
        // Now 12:10: only 12:10-12:30 is free. The 20 min block fits; the 60 min board block
        // goes Later; the 60 min block with no board stays.
        let items = [item("short", (9, 0), (9, 20)),
                     item("board", (9, 30), (10, 30), board: true),
                     item("plain", (10, 30), (11, 30)),
                     item("rest", (12, 30), (23, 59))]
        let p = planner(at: time(12, 10), items: items)
        let choices = p.suggestedChoices()
        XCTAssertEqual(choices, ["short": .now, "board": .later, "plain": .keep])
        let entries = p.preview(choices)
        XCTAssertTrue(ReplanPlanner.canConfirm(entries))
        XCTAssertEqual(p.reasonText(entries[0], in: entries), "Fits the gap before rest.")
    }

    func testNoRoomBlocksConfirmUntilChanged() {
        let items = [item("missed", (9, 0), (10, 0)), item("rest", (12, 30), (23, 59))]
        let p = planner(at: time(12, 10), items: items)
        let entries = p.preview(p.defaultChoices())
        XCTAssertEqual(entries[0].destination, .noRoom)
        XCTAssertFalse(ReplanPlanner.canConfirm(entries))
        XCTAssertEqual(ReplanPlanner.destinationText(entries[0]), "No Room Left Today")
        let later = p.preview(["missed": .later])
        XCTAssertTrue(ReplanPlanner.canConfirm(later))
        XCTAssertFalse(ReplanPlanner.canConfirm(p.preview(["missed": .keep])), "nothing would change")
    }

    func testEarliestRoundsUpToFiveMinutes() {
        XCTAssertEqual(planner(at: time(16, 7)).earliest, time(16, 10))
        XCTAssertEqual(planner(at: time(16, 10)).earliest, time(16, 10))
        // 30 seconds on, the sheet still says 16:10 and the server still takes it, so a tap does too.
        XCTAssertEqual(planner(at: time(16, 10).addingTimeInterval(30)).earliest, time(16, 10))
    }

    private func block(_ id: String, _ from: (Int, Int), _ to: (Int, Int), state: String = Block.statePlanned) -> Block {
        Block(id: id, day: day, startAt: ISOTime.string(from: time(from.0, from.1)), endAt: ISOTime.string(from: time(to.0, to.1)),
              title: id, kind: "study", state: state)
    }

    /// 11:05: the essay was missed, Lab is on now and not started. Lab is asked about and stays put.
    func testTheBlockOnNowStaysUnlessHeMovesIt() {
        let blocks = [block("essay", (9, 0), (10, 0)), block("lab", (11, 0), (12, 30))]
        let p = ReplanPlanner.forDay(blocks, day: day, now: time(11, 5))
        let choices = p.suggestedChoices()
        XCTAssertEqual(choices, ["essay": .now, "lab": .keep])
        let entries = p.preview(choices)
        XCTAssertEqual(entries.map(\.destination), [.slot(start: time(12, 30), end: time(13, 30)), .stays])
        XCTAssertEqual(p.reasonText(entries[1], in: entries), "Not missed yet. Nothing moves.")
        // Not chosen yet, as when it begins while the sheet is open.
        XCTAssertEqual(p.preview([:]), entries)
        XCTAssertEqual(p.preview(["essay": .now, "lab": .now]).map(\.destination),
                       [.slot(start: time(11, 5), end: time(12, 5)), .slot(start: time(12, 5), end: time(13, 35))])
        // Once it is over it was missed like any other.
        XCTAssertEqual(ReplanPlanner.forDay(blocks, day: day, now: time(12, 31)).suggestedChoices(), ["essay": .now, "lab": .now])
    }

    /// The essay of 09:00 is started at 15:00: Replan from its timer offers nothing before 16:00.
    func testNowGoesAfterTheRunningTimer() {
        let blocks = [block("essay", (9, 0), (10, 0), state: Block.stateStarted), block("reading", (12, 0), (12, 30)),
                      block("email", (15, 0), (15, 20))]
        let timer = FocusTimerState(id: "t", blockId: "essay", title: "essay", firstStep: nil, area: "education", areaHex: "#E3175B",
                                    startedAt: time(15, 0).addingTimeInterval(-90), plannedMinutes: 60, extendedMinutes: 0)
        let p = ReplanPlanner.forDay(blocks, day: day, now: time(15, 10), timer: timer)
        let entries = p.preview(p.suggestedChoices())
        XCTAssertEqual(entries.map(\.id), ["reading", "email"])
        XCTAssertEqual(entries.map(\.destination), [.slot(start: time(16, 0), end: time(16, 30)), .slot(start: time(16, 30), end: time(16, 50))])
        XCTAssertEqual(p.reasonText(entries[0], in: entries), "Right after essay.")
    }

    func testOnlyHisOwnChoicesComeBackWhenTheSheetOpensAgain() {
        // At 11:05 Lab was on now and suggested to stay; he put the essay on Later and cancelled.
        let then: [String: ReplanChoice] = ["essay": .now, "lab": .keep]
        let left: [String: ReplanChoice] = ["essay": .later, "lab": .keep]
        XCTAssertEqual(ReplanPlanner.reopened(["essay": .now, "lab": .now], earlier: left, suggestedThen: then),
                       ["essay": .later, "lab": .now])
        XCTAssertEqual(ReplanPlanner.reopened(["lab": .now], earlier: left, suggestedThen: then), ["lab": .now], "the essay is done")
    }

    func testMovesCarryWhatThePhoneSawAndTheNewSlot() throws {
        let p = planner(at: time(16, 7))
        let moves = ReplanPlanner.moves(p.preview(["moduleA": .later, "lunch": .now]))
        XCTAssertEqual(moves.count, 2)
        XCTAssertEqual(moves[0]["choice"] as? String, "later")
        XCTAssertNil(moves[0]["start_at"])
        XCTAssertEqual(moves[0]["seen_start_at"] as? String, ISOTime.string(from: time(8, 0)))
        XCTAssertEqual(moves[1]["choice"] as? String, "now")
        XCTAssertEqual(moves[1]["start_at"] as? String, ISOTime.string(from: time(16, 10)))
        XCTAssertEqual(moves[1]["end_at"] as? String, ISOTime.string(from: time(16, 40)))
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: moves))
    }

    func testWords() {
        let p = planner(at: time(16, 7))
        XCTAssertEqual(ReplanPlanner.confirmTitle(p.preview(p.defaultChoices())), "Move 2 Blocks")
        XCTAssertEqual(ReplanPlanner.confirmTitle(p.preview(["moduleA": .later, "lunch": .keep])), "Take 1 Block Off Today")
        XCTAssertEqual(ReplanPlanner.confirmTitle(p.preview(["moduleA": .later, "lunch": .now])), "Move 1, Take 1 Off")
        XCTAssertEqual(ReplanPlanner.lengthText(minutes: 90), "1 Hr 30 Min")
        XCTAssertEqual(ReplanPlanner.lengthText(minutes: 50), "50 Min")
        XCTAssertEqual(ReplanPlanner.lengthText(minutes: 60), "1 Hr")
    }
}
