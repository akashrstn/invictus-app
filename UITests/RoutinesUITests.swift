import XCTest

/// Night 11: a routine block on the timeline opens to its steps. A step ticks at once (queued as
/// tick_routine_step), the count is plain ("1 of 3 steps", no points), and "add a routine" is not
/// offered while one routine is still short of 80% for 14 days.
final class RoutinesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testARoutineBlockOpensToItsSteps() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "12:00"]
        app.launch()

        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        let rows = TodayUITests.blockRows(in: app)
        let routine = rows.matching(NSPredicate(format: "label == 'Laundry and tidy up'")).firstMatch
        XCTAssertTrue(routine.waitForExistence(timeout: 20))
        let id = routine.identifier
        TodayUITests.scrollTo(routine, in: app)
        routine.tap()

        let steps = app.buttons[id + ".steps"]
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        TodayUITests.scrollTo(steps, in: app)
        steps.tap()

        XCTAssertTrue(app.staticTexts["screen.routine"].waitForExistence(timeout: 5))
        let first = app.buttons["routine.step.1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertEqual(first.value as? String, "not ticked")
        first.tap()
        let ticked = NSPredicate(format: "value == 'ticked'")
        expectation(for: ticked, evaluatedWith: first)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(app.staticTexts["routine.stepcount"].label, "1 of 3 steps")
        XCTAssertTrue(app.staticTexts["routine.count"].label.hasPrefix("Done 12 of the last 14 days"))
        // Morning is 6 of 14 days in, so a new routine is not offered yet.
        let notYet = app.staticTexts["routine.add.notyet"]
        TodayUITests.scrollTo(notYet, in: app)
        XCTAssertTrue(notYet.exists)
        XCTAssertTrue(notYet.label.contains("Morning"))
        XCTAssertFalse(app.staticTexts["routine.add.offered"].exists)

        app.buttons["routine.close"].tap()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 5))
    }
}
