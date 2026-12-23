import XCTest
import SwiftUI
@testable import Invictus

final class SwipeBackTests: XCTestCase {
    func testPastHalfWayGoesBack() {
        XCTAssertTrue(SwipeBackRule.goesBack(distance: 220, velocity: 0, width: 400))
        XCTAssertFalse(SwipeBackRule.goesBack(distance: 180, velocity: 0, width: 400))
    }

    func testAQuickFlickGoesBackAndAFlickLeftStays() {
        XCTAssertTrue(SwipeBackRule.goesBack(distance: 60, velocity: 900, width: 400))
        XCTAssertFalse(SwipeBackRule.goesBack(distance: 260, velocity: -900, width: 400))
    }

    func testACancelledSwipeStays() {
        XCTAssertFalse(SwipeBackRule.goesBack(distance: 0, velocity: 0, width: 0))
        XCTAssertFalse(SwipeBackRule.goesBack(distance: 0, velocity: 5000, width: 400))
    }

    func testRouteKnowsItsExerciseAndSet() {
        XCTAssertNil(GymRoute.split.slotKey)
        XCTAssertEqual(GymRoute.exercise(slot: "a").slotKey, "a")
        XCTAssertNil(GymRoute.exercise(slot: "a").setNo)
        XCTAssertEqual(GymRoute.log(slot: "a", setNo: 2).slotKey, "a")
        XCTAssertEqual(GymRoute.log(slot: "a", setNo: 2).setNo, 2)
    }

    /// Read twice, the second time from what was kept: the same text and the same links.
    func testReaderTextIsTheSameWhenReadAgain() {
        let text = "**bold** and [x](invictus-note:X)"
        XCTAssertEqual(NoteText.inline(text), NoteText.inline(text))
        XCTAssertEqual(String(NoteText.inline(text).characters), "bold and x")
        XCTAssertEqual(String(NoteText.inline(nil).characters), "")
    }
}
