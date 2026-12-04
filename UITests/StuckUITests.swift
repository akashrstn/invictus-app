import XCTest

/// N16 task 3: the Stuck list from Settings, each item with what, where and since when, and
/// "Cleared" taking one off. Invented fixture data only.
final class StuckUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testStuckListShowsWhatWhereSinceAndClears() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        let gear = app.buttons["gear"]
        XCTAssertTrue(gear.waitForExistence(timeout: 20))
        gear.tap()
        let row = app.buttons["settings.stuck"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts["screen.stuck"].waitForExistence(timeout: 5))

        // Oldest first: the board (3 Dec) above the plan file (4 Dec).
        let what = app.staticTexts["stuck.what.stuck-fixture-2"]
        XCTAssertTrue(what.waitForExistence(timeout: 10))
        XCTAssertEqual(what.label, "Board would not parse")
        XCTAssertEqual(app.staticTexts["stuck.where.stuck-fixture-2"].label, "AI OS/6 Data/Boards/DEMO0001 board.md")
        XCTAssertTrue(app.staticTexts["stuck.since.stuck-fixture-2"].label.hasPrefix("Since Thu 3 Dec"))
        let plan = app.staticTexts["stuck.what.stuck-fixture-1"]
        XCTAssertTrue(plan.exists)
        XCTAssertLessThan(what.frame.minY, plan.frame.minY)

        app.buttons["stuck.clear.stuck-fixture-2"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: what)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(plan.exists)

        app.buttons["stuck.clear.stuck-fixture-1"].tap()
        XCTAssertTrue(app.staticTexts["stuck.empty"].waitForExistence(timeout: 10))
    }
}
