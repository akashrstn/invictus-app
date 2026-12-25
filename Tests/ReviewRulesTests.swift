import XCTest
@testable import Invictus

/// Rules the review of the joined build asked for (23 Dec 2026).
final class ReviewRulesTests: XCTestCase {
    private func block(_ id: String, _ start: String, _ end: String) -> Block {
        Block(id: id, day: "2027-01-12", startAt: start, endAt: end, title: id, kind: "study", state: Block.statePlanned)
    }

    func testABlockAtTheSameTimeAsTheOneOnNowIsNotMissed() {
        let blocks = [block("lecture", "2027-01-12T10:00:00Z", "2027-01-12T12:00:00Z"),
                      block("reading", "2027-01-12T11:00:00Z", "2027-01-12T11:30:00Z")]
        XCTAssertEqual(NowSummary.make(blocks, now: ISOTime.parse("2027-01-12T11:10:00Z")!).missed, [])
        XCTAssertEqual(NowSummary.make(blocks, now: ISOTime.parse("2027-01-12T11:40:00Z")!).missed, ["reading"])
    }

    func testReplanGoesOnToBedtimeAndNeverPastTheDay() {
        func end(_ now: String, bedtime: String?) -> Date {
            ReplanPlanner.forDay([], day: "2027-01-12", now: ISOTime.parse(now)!, bedtime: bedtime.flatMap { ISOTime.parse($0) }).latestEnd
        }
        let midnight = ISOTime.parse("2027-01-13T00:00:00Z")!, half = ISOTime.parse("2027-01-13T01:30:00Z")!
        let four = ISOTime.parse("2027-01-13T04:00:00Z")!
        XCTAssertEqual(end("2027-01-12T20:00:00Z", bedtime: nil), midnight)
        XCTAssertEqual(end("2027-01-12T20:00:00Z", bedtime: "2027-01-12T22:30:00Z"), midnight)
        XCTAssertEqual(end("2027-01-12T23:30:00Z", bedtime: "2027-01-13T01:30:00Z"), half)
        // Still up after that: the day itself ends at 04:00.
        XCTAssertEqual(end("2027-01-13T02:00:00Z", bedtime: "2027-01-13T01:30:00Z"), four)
    }

    func testTheOverflowLinesNameTheDay() {
        XCTAssertEqual(OverflowChoice.tomorrow.title(nextDay: "Friday"), "Friday")
        XCTAssertEqual(OverflowChoice.tomorrow.title(), "Tomorrow")
        XCTAssertEqual(OverflowChoice.confirmTitle([.tomorrow], nextDay: "Friday"), "Move 1 block to Friday")
        XCTAssertEqual(OverflowChoice.doneLine([.tomorrow, .tomorrow], nextDay: "Friday"), "2 Blocks Moved to Friday")
    }

    func testANewDayThatWouldNotOpenIsSaidPlainly() {
        XCTAssertEqual(ActionQueue.noticeLine(type: "set_setting", title: "open_day", reason: "too far ahead"),
                       "The new day couldn't be opened, so this one stays.")
        // Pressed offline and sent after midnight: the day has turned by itself, so nothing is said.
        XCTAssertTrue(ActionQueue.alreadyOver(type: "set_setting", title: "open_day", reason: "day is past"))
        XCTAssertFalse(ActionQueue.alreadyOver(type: "set_setting", title: "open_day", reason: "too far ahead"))
        XCTAssertFalse(ActionQueue.alreadyOver(type: "move_block", title: "Gym", reason: "day is past"))
    }

    func testAWeeklyRoutineIsNotDaily() throws {
        func routine(_ json: String) throws -> RoutineInfo { try JSONDecoder().decode(RoutineInfo.self, from: Data(json.utf8)) }
        let week = #"["mon","tue","wed","thu","fri","sat","sun"]"#
        XCTAssertTrue(try routine(#"{"name":"Teeth","days":\#(week)}"#).isDaily)
        XCTAssertFalse(try routine(#"{"name":"Hair","days":\#(week),"every":7}"#).isDaily)
        XCTAssertFalse(try routine(#"{"name":"Laundry","days":["sun"]}"#).isDaily)
    }
}
