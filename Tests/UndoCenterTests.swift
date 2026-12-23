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
}
