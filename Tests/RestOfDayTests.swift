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
