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
        XCTAssertTrue(steps.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(steps, in: app)
        steps.tap()

        XCTAssertTrue(app.staticTexts["screen.routine"].waitForExistence(timeout: 20))
        let first = app.buttons["routine.step.1"]
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertEqual(first.value as? String, "not ticked")
        first.tap()
        let ticked = NSPredicate(format: "value == 'ticked'")
        expectation(for: ticked, evaluatedWith: first)
        waitForExpectations(timeout: 20)
        expectation(for: NSPredicate(format: "label == '1 of 3 steps'"), evaluatedWith: app.staticTexts["routine.stepcount"])
        waitForExpectations(timeout: 20)
        XCTAssertTrue(app.staticTexts["routine.count"].label.hasPrefix("Done 12 of the last 14 days"))
        // Morning is 6 of 14 days in, so a new routine is not offered yet.
        let notYet = app.staticTexts["routine.add.notyet"]
        TodayUITests.scrollTo(notYet, in: app)
        XCTAssertTrue(notYet.exists)
        XCTAssertTrue(notYet.label.contains("Morning"))
        XCTAssertFalse(app.staticTexts["routine.add.offered"].exists)

        app.buttons["routine.close"].tap()
        XCTAssertTrue(app.staticTexts["screen.routine"].waitForNonExistence(timeout: 20))
    }

    /// 6 Dec: an ordinary block (a meal) opens to its own steps from the same Steps button, and
    /// ticking the last step, "Eat it", marks the block done (Ate it), with no routine counts shown.
    func testAMealBlockOpensToItsStepsAndEatingMarksItDone() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "12:00"]
        app.launch()

        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        let rows = TodayUITests.blockRows(in: app)
        let meal = rows.matching(NSPredicate(format: "label == 'Rice and beans'")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 20))
        let id = meal.identifier
        TodayUITests.scrollTo(meal, in: app)
        // The next open block starts opened, so tap it only when its buttons are not showing.
        let steps = app.buttons[id + ".steps"]
        if !steps.waitForExistence(timeout: 3) { meal.tap() }
        XCTAssertTrue(steps.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(steps, in: app)
        steps.tap()

        XCTAssertTrue(app.staticTexts["screen.routine"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["screen.routine"].label, "Rice and beans")
        XCTAssertEqual(app.buttons["routine.done"].label, "Ate it")
        XCTAssertFalse(app.staticTexts["routine.count"].exists)
        XCTAssertFalse(app.staticTexts["routine.add.notyet"].exists)
        app.buttons["routine.step.1"].tap()
        expectation(for: NSPredicate(format: "label == '1 of 4 steps'"), evaluatedWith: app.staticTexts["routine.stepcount"])
        waitForExpectations(timeout: 20)
        let eat = app.buttons["routine.step.4"]
        XCTAssertTrue(eat.waitForExistence(timeout: 20))
        eat.tap()
        // The Done step did the block's Done: the button now offers the way back.
        let notDone = NSPredicate(format: "label == 'Not done'")
        expectation(for: notDone, evaluatedWith: app.buttons["routine.done"])
        waitForExpectations(timeout: 20)
        app.buttons["routine.close"].tap()
        XCTAssertTrue(app.staticTexts["screen.routine"].waitForNonExistence(timeout: 20))
        expectation(for: NSPredicate(format: "value == 'done'"), evaluatedWith: app.buttons[id])
        waitForExpectations(timeout: 20)
    }
}
