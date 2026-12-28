import SwiftData
import XCTest
@testable import Invictus

/// Free the rest of today: what comes off, what stays, and what can come back.
@MainActor
final class RestOfDayTests: XCTestCase {
    private let day = "2027-01-12"

    private func at(_ h: Int, _ m: Int = 0) -> Date { DayKey.date(day: day, hour: h, minute: m)! }

    private func block(_ id: String, _ from: Date, _ to: Date, kind: String = "study", chunk: String? = nil, link: String? = nil,
                       linkType: String? = nil, state: String = Block.statePlanned) -> Block {
        Block(id: id, day: day, startAt: ISOTime.string(from: from), endAt: ISOTime.string(from: to), title: id, kind: kind,
              chunkId: chunk, linkType: linkType ?? (link == nil ? "none" : "routine"), link: link, state: state)
    }

    private var routines: RoutinesPayload {
        var payload = RoutinesPayload.empty
        payload.routines = [RoutineInfo(name: "Night Teeth"), RoutineInfo(name: "Laundry", days: ["sat"]),
                            RoutineInfo(name: "Post parcel", status: "task")]
        return payload
    }

    private func make(_ blocks: [Block], now: Date) -> RestOfDay? {
        RestOfDay.make(blocks, day: day, now: now, summary: NowSummary.make(blocks, now: now), routines: routines)
    }

    func testWorkComesOffAndDailyRoutinesStay() throws {
        let rest = try XCTUnwrap(make([
            block("done", at(9), at(10), state: Block.stateDone),
            block("essay", at(12), at(15), chunk: "c1"),
            block("parcel", at(16), at(16, 30), kind: "life", link: "Post parcel"),
            block("wash", at(17), at(18), kind: "life", link: "Laundry"),
            block("shift", at(18), at(19), kind: "fixed"),
            block("dinner", at(19), at(20), kind: "health", linkType: "recipe"),
            block("teeth", at(23), at(23, 7), kind: "health", link: "Night Teeth"),
        ], now: at(12, 52)))
        XCTAssertEqual(rest.off([]).map(\.id), ["essay", "parcel", "wash"], "the one on now too")
        XCTAssertEqual(rest.off([]).map(\.goes), ["Goes Back to Its Board", "Stays in Your To-Dos", "Off Today"])
        XCTAssertEqual(rest.staying([]).map(\.id), ["shift", "dinner", "teeth"])
    }

    func testInterestsAndHobbiesStay() throws {
        let blocks = [block("essay", at(12), at(15), chunk: "c1"), block("reading", at(16), at(17), kind: "free", chunk: "c2"),
                      block("gym", at(17), at(18), kind: "health", link: "Day A", linkType: "split"),
                      block("guitar", at(18), at(19), kind: "life", link: "Restring the guitar"),
                      block("parcel", at(19), at(20), kind: "life", link: "Post parcel")]
        let rest = try XCTUnwrap(RestOfDay.make(blocks, day: day, now: at(11), summary: NowSummary.make(blocks, now: at(11)),
                                                routines: routines, hobbies: ["Restring the guitar"]))
        XCTAssertEqual(rest.off([]).map(\.id), ["essay", "parcel"])
        XCTAssertEqual(rest.staying([]).map(\.id), ["reading", "gym", "guitar"])
    }

    func testIdeasAreHisInterestsNotOnADayYet() {
        func chunk(_ id: String, _ kind: String) -> NightChunk {
            NightChunk(id: id, board: "Reading", code: "", title: id, min: 0, first: "", kind: kind)
        }
        let chunks = [chunk("essay", "study"), chunk("book", "life"), chunk("climb", "life"), chunk("taken", "life")]
        let blocks = [block("a", at(16), at(17), kind: "free", chunk: "taken"),
                      block("b", at(18), at(19), kind: "free", chunk: "climb", state: Block.stateNotNeeded)]
        XCTAssertEqual(RestOfDay.ideas(chunks, blocks: blocks, day: day).map(\.id), ["book", "climb"])
        let done = [block("c", at(9), at(10), kind: "free", chunk: "book", state: Block.stateDone)]
        XCTAssertFalse(RestOfDay.ideas(chunks, blocks: done, day: day).contains { $0.id == "book" }, "done today")
    }

    func testFreeTimeRunsFromNowToTheNextBlock() throws {
        let gym = block("gym", at(17), at(18))
        let free = try XCTUnwrap(FreeTime.now([block("lunch", at(12), at(13), state: Block.stateDone), gym], now: at(16, 12), until: at(23)))
        XCTAssertEqual(free, FreeTime(start: at(16, 10), end: at(17)))
        func idea(_ min: Int) -> NightChunk { NightChunk(id: "i", board: "Reading", code: "", title: "i", min: min, first: "", kind: "life") }
        XCTAssertEqual(free.minutes(for: idea(45)), 45)
        XCTAssertEqual(free.minutes(for: idea(90)), 50, "cut to what fits before the gym")
        XCTAssertEqual(free.minutes(for: idea(0)), 30, "a card with no length")
        XCTAssertEqual(FreeTime.now([block("gone", at(16), at(17), state: Block.stateNotNeeded), gym], now: at(16, 12), until: at(23)), free)
        XCTAssertEqual(FreeTime.now([block("just over", at(15), at(16, 11)), gym], now: at(16, 12), until: at(23))?.start, at(16, 11))
        XCTAssertEqual(FreeTime.now([block("done early", at(16), at(16, 30), state: Block.stateDone), gym], now: at(16, 12), until: at(23)),
                       FreeTime(start: at(16, 30), end: at(17)), "never over a ticked block, which the server refuses")
        XCTAssertNil(FreeTime.now([gym], now: at(16, 50), until: at(23)), "too short")
        XCTAssertNil(FreeTime.now([gym], now: at(17, 30), until: at(23)), "something is on")
        XCTAssertNil(FreeTime.now([], now: at(23, 10), until: at(23)), "past his bedtime")
    }

    func testHeCanSwitchAnyButAFixedOne() throws {
        let rest = try XCTUnwrap(make([block("essay", at(12), at(15)), block("shift", at(18), at(19), kind: "fixed"),
                                       block("teeth", at(23), at(23, 7), link: "Night Teeth")], now: at(11)))
        let switched: Set = ["essay", "shift", "teeth"]
        XCTAssertEqual(rest.off(switched).map(\.id), ["teeth"])
        XCTAssertEqual(rest.staying(switched).map(\.id), ["essay", "shift"])
    }

    func testMissedWorkGoesTooButAMissedRoutineIsNotAskedAbout() throws {
        let rest = try XCTUnwrap(make([block("early", at(8), at(9)), block("water", at(9), at(9, 5), link: "Night Teeth"),
                                       block("essay", at(12), at(15))], now: at(11)))
        XCTAssertEqual(rest.items.map(\.id), ["early", "essay"])
        XCTAssertEqual(rest.off([]).map(\.id), ["early", "essay"])
    }

    func testNotOfferedWithNothingToTakeOff() {
        XCTAssertNil(make([], now: at(11)))
        XCTAssertNil(make([block("teeth", at(23), at(23, 7), link: "Night Teeth")], now: at(11)))
        XCTAssertNil(make([block("early", at(8), at(9))], now: at(11)), "only missed: that is what Replan is for")
        XCTAssertNil(make([block("gone", at(12), at(15), state: Block.stateNotNeeded)], now: at(11)))
    }

    func testOnlyWhatStillFitsComesBack() {
        let off = Block.stateNotNeeded
        let blocks = [block("over", at(8), at(9), state: off), block("on", at(10), at(12), state: off),
                      block("filled", at(13), at(14), state: off), block("film", at(13, 30), at(15), kind: "free"),
                      block("shift", at(16), at(20), kind: "fixed"), block("under", at(17), at(18), state: off),
                      block("other", at(21), at(22), state: off)]
        let freed = FreedDay(day: day, ids: ["over", "on", "filled", "under"])
        XCTAssertEqual(freed.canReturn(blocks, now: at(11)).map(\.id), ["on", "under"],
                       "not one that is over, one with something new in its place, or one he took off himself")
    }

    func testKeptAsText() {
        let freed = FreedDay(day: day, ids: ["a", "b"])
        XCTAssertEqual(FreedDay(text: freed.text), freed)
        XCTAssertEqual(FreedDay(text: day)?.ids, [])
        XCTAssertNil(FreedDay(text: ""))
    }
}
