import XCTest

/// A task typed in the + sheet goes straight onto a day: the words set the chips, Add leaves the
/// sheet ready for the next one, and Undo takes it back.
final class QuickAddUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func openTask(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"] + arguments
        app.launch()
        let plus = app.buttons["plus"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        // The first sync says whether the server has the planner's tasks.
        XCTAssertTrue(TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 20))
        TodayUITests.openAdd("thought", in: app)
        let task = app.buttons["capture.kind.task"]
        XCTAssertTrue(task.waitForExistence(timeout: 20))
        task.tap()
        XCTAssertTrue(task.wait(for: \.isSelected, toEqual: true, timeout: 20))
        return app
    }

    private func type(_ words: String, in app: XCUIApplication) {
        let text = app.textViews["capture.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        text.tap()
        text.typeText(words)
    }

    private func waitForLabel(_ label: String, of element: XCUIElement) {
        expectation(for: NSPredicate(format: "exists == true AND label == %@", label), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    func testTypedTasksGoOntoTheirDays() {
        let app = openTask(["-fixturePlannerTasks"])
        let line = app.staticTexts["capture.when.line"]
        let add = app.buttons["capture.save"]
        let none = app.buttons["when.none"]
        if !none.waitForExistence(timeout: 20) { TodayUITests.report("the day row is not there", in: app) }
        XCTAssertTrue(none.exists)
        XCTAssertTrue(none.isSelected)
        XCTAssertFalse(line.exists)

        type("Call mum tomorrow 14:30 20 min", in: app)
        waitForLabel("Tomorrow, 14:30 to 14:50", of: line)
        XCTAssertTrue(app.buttons["when.pick"].isSelected)
        XCTAssertTrue(app.buttons["length.20"].isSelected)
        XCTAssertTrue(add.isHittable, "Add sits above the keyboard")
        add.tap()

        // The sheet stays, empty, with Undo.
        let toast = app.staticTexts["capture.added"]
        XCTAssertTrue(toast.waitForExistence(timeout: 20))
        XCTAssertEqual(toast.label, "Call mum is on tomorrow at 14:30.")
        app.buttons["capture.added.action"].tap()
        // The time is free again: another one can have it. (Taken, it would land after it.)
        type("Post a letter tomorrow 14:30 20 min", in: app)
        waitForLabel("Tomorrow, 14:30 to 14:50", of: line)
        add.tap()
        waitForLabel("Post a letter is on tomorrow at 14:30.", of: toast)

        // The next one, without closing the sheet.
        type("Post a parcel 19:15", in: app)
        waitForLabel("Today, 19:15 to 19:45", of: line)
        add.tap()
        let done = app.buttons["capture.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        done.tap()
        let row = TodayUITests.blockRows(in: app).matching(NSPredicate(format: "label == 'Post a parcel'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
    }

    func testAnOldServerHasNoWhenRow() {
        let app = openTask([])
        type("Call mum tomorrow", in: app)
        XCTAssertFalse(app.buttons["when.none"].exists)
        XCTAssertFalse(app.staticTexts["capture.when.line"].exists)
        XCTAssertEqual(app.buttons["capture.save"].label, "Save")
        XCTAssertTrue(app.buttons["capture.save"].isEnabled)
    }
}
