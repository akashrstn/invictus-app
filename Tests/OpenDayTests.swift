import XCTest
@testable import Invictus

/// Which day Today shows, and when "Start new day" is offered.
final class OpenDayTests: XCTestCase {
    private func at(_ day: String, _ h: Int, _ m: Int = 0) -> Date { DayKey.date(day: day, hour: h, minute: m)! }

    func testFollowsTheClockWithNoPressAndNoWakeTime() {
        XCTAssertEqual(OpenDay.shown(setting: nil, now: at("2027-01-12", 9)), "2027-01-12")
        // 03:59 still belongs to the 12th; at 04:00 the 13th begins.
        XCTAssertEqual(OpenDay.shown(setting: "2027-01-12", now: at("2027-01-12", 3, 59)), "2027-01-12")
        XCTAssertEqual(OpenDay.shown(setting: "2027-01-12", now: at("2027-01-13", 4)), "2027-01-13")
        XCTAssertEqual(OpenDay.shown(setting: "soon", now: at("2027-01-12", 9)), "2027-01-12")
        XCTAssertEqual(OpenDay.shown(setting: "2027-01-20", now: at("2027-01-12", 9)), "2027-01-12")
    }

    func testAPressOpensTomorrowAtOnce() {
        XCTAssertEqual(OpenDay.shown(setting: "2027-01-13", now: at("2027-01-12", 23, 30)), "2027-01-13")
        XCTAssertEqual(OpenDay.shown(setting: "2027-01-13", wake: "09:30", now: at("2027-01-13", 8)), "2027-01-13")
    }

    func testWithoutAPressItTurnsOverAtTheWakeTime() {
        XCTAssertEqual(OpenDay.shown(setting: nil, wake: "09:30", now: at("2027-01-13", 9, 29)), "2027-01-12")
        XCTAssertEqual(OpenDay.shown(setting: "2027-01-12", wake: "09:30", now: at("2027-01-13", 9, 30)), "2027-01-13")
        XCTAssertEqual(OpenDay.shown(setting: nil, wake: "03:00", now: at("2027-01-13", 5)), "2027-01-13")
        XCTAssertEqual(OpenDay.shown(setting: nil, wake: "late", now: at("2027-01-13", 5)), "2027-01-13")
    }

    func testOpensTheNextDay() {
        XCTAssertEqual(OpenDay.following("2027-01-12", now: at("2027-01-12", 23)), "2027-01-13")
        XCTAssertEqual(OpenDay.following("2027-01-12", now: at("2027-01-13", 8)), "2027-01-13")
        XCTAssertEqual(OpenDay.following("2027-01-31", now: at("2027-01-31", 23)), "2027-02-01")
    }

    func testOfferedWhenTheDayIsOverAndTheNextIsPlanned() {
        let night = at("2027-01-12", 23)
        func offered(left: Bool, planned: Bool) -> Bool {
            OpenDay.canStartNew(shown: "2027-01-12", now: night, anythingLeft: left, nextIsPlanned: planned)
        }
        XCTAssertTrue(offered(left: false, planned: true))
        XCTAssertFalse(offered(left: true, planned: true))
        XCTAssertFalse(offered(left: false, planned: false))
    }

    func testOfferedBeforeTheWakeTimeAndNeverTwoDaysAhead() {
        XCTAssertTrue(OpenDay.canStartNew(shown: "2027-01-12", now: at("2027-01-13", 8), anythingLeft: true, nextIsPlanned: false))
        XCTAssertFalse(OpenDay.canStartNew(shown: "2027-01-13", now: at("2027-01-12", 23), anythingLeft: false, nextIsPlanned: true))
    }
}
