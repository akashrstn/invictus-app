import XCTest
@testable import Invictus

@MainActor
final class UndoCenterTests: XCTestCase {
    func testAnOlderChangeCanStillBeUndone() {
        let center = UndoCenter(lasts: .seconds(60))
        var undone: [String] = []
        center.show("First moved", about: "First") { undone.append("first") }
        center.show("Second moved", about: "Second") { undone.append("second") }
        XCTAssertEqual(center.toasts.map(\.line), ["Second moved", "First moved"])

        center.undo(center.toasts[1].id)
        XCTAssertEqual(undone, ["first"])
        XCTAssertEqual(center.toast?.line, "Second moved")
        center.undo()
        XCTAssertEqual(undone, ["first", "second"])
        XCTAssertTrue(center.toasts.isEmpty)
    }

    func testASecondChangeToTheSameThingReplacesTheFirst() {
        let center = UndoCenter(lasts: .seconds(60))
        center.show("Reading moved to 09:00", about: "Reading") {}
        center.show("Gym moved to 11:00", about: "Gym") {}
        center.show("Gym moved to 12:00", about: "Gym") {}
        XCTAssertEqual(center.toasts.map(\.line), ["Gym moved to 12:00", "Reading moved to 09:00"])
        center.show("3 blocks moved")
        XCTAssertEqual(center.toasts.map(\.line), ["3 blocks moved"], "the whole day changed")
    }

    func testItKeepsThree() {
        let center = UndoCenter(lasts: .seconds(60))
        for line in ["1", "2", "3", "4"] { center.show(line, about: line) }
        XCTAssertEqual(center.toasts.map(\.line), ["4", "3", "2"])
    }

    func testFannedOutTheyStayAndThenGo() async throws {
        let center = UndoCenter(lasts: .milliseconds(150))
        center.show("1", about: "1")
        center.show("2", about: "2")
        center.open()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(center.toasts.count, 2, "he is reading them")
        center.close()
        try await Task.sleep(for: .milliseconds(1000))
        XCTAssertTrue(center.toasts.isEmpty)
    }

    /// A pile he had open when the whole day changed does not leave the next message up for good.
    func testAfterAFannedOutPileIsReplacedTheNextGoesByItself() async throws {
        let center = UndoCenter(lasts: .milliseconds(150))
        center.show("1", about: "1")
        center.show("2", about: "2")
        center.open()
        center.show("Whole day moved")
        XCTAssertFalse(center.isOpen)
        try await Task.sleep(for: .milliseconds(1000))
        XCTAssertTrue(center.toasts.isEmpty)
    }

    func testAnInfoLineTakesNoUndoAway() {
        let center = UndoCenter(lasts: .seconds(60))
        center.show("Gym moved", about: "b1") {}
        center.show("No room there", isInfo: true)
        center.show("Still no room", isInfo: true)
        XCTAssertEqual(center.toasts.map(\.line), ["Still no room", "Gym moved"])
        XCTAssertEqual(center.toasts.last?.canUndo, true)
    }

    func testTwoThingsWithOneTitleKeepAnUndoEach() {
        let center = UndoCenter(lasts: .seconds(60))
        center.show("Study moved to 09:00", about: "b1") {}
        center.show("Study moved to 14:00", about: "b2") {}
        XCTAssertEqual(center.toasts.count, 2)
    }

    func testADoubleTapUndoesOne() {
        let center = UndoCenter(lasts: .seconds(60))
        var undone: [String] = []
        center.show("1", about: "1") { undone.append("1") }
        center.show("2", about: "2") { undone.append("2") }
        center.press(center.toasts[0].id)
        center.press(center.toasts[0].id)
        XCTAssertEqual(undone, ["2"])
    }
}
