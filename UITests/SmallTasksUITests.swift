import XCTest

/// Small tasks on the fixture: open it from Today's foot line, add a task in Education, tick it,
/// drop another, and see the "5 days" chip on the task carried 5 days.
final class SmallTasksUITests: XCTestCase {
    /// The fixture's library book: carried 5 days.
    private let oldTaskId = "5d1f7c3e-8a2b-4c6d-9e0f-000000000101"
    /// The fixture's guitar: made today.
    private let guitarId = "5d1f7c3e-8a2b-4c6d-9e0f-000000000102"

    override func setUp() {
        continueAfterFailure = false
    }

    func testAddToShoppingAndTick() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-fixturePlannerTasks", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        let footer = app.buttons["today.footer"]
        XCTAssertTrue(footer.waitForExistence(timeout: 20))
        XCTAssertEqual(footer.label, "1 to-do")
        TodayUITests.scrollTo(footer, in: app)
        footer.tap()
        XCTAssertTrue(app.staticTexts["screen.tasks"].waitForExistence(timeout: 20))
        // The job (it has an anchor) is a block on Today, never a row here. Its title is still on the
        // Today screen under the sheet, so look for the row, not the text.
        XCTAssertFalse(app.descendants(matching: .any)["task.planner-job.tick"].exists)
        app.buttons["tasks.list.shopping"].tap()
        XCTAssertTrue(app.staticTexts["Oat milk"].exists)
        XCTAssertFalse(app.buttons["smalltasks.area.education"].exists)

        let add = app.buttons["smalltasks.add"]
        XCTAssertFalse(add.isEnabled)
        let field = app.textFields["smalltasks.title"]
        field.tap()
        field.typeText("Pears")
        XCTAssertTrue(add.isEnabled)
        add.tap()

        let tick = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'task.' AND identifier ENDSWITH '.tick' AND label == 'Pears'"
        )).firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 20))
        XCTAssertEqual(tick.value as? String, "open")
        tick.tap()
        expectation(for: NSPredicate(format: "value == 'done'"), evaluatedWith: tick)
        waitForExpectations(timeout: 20)
    }

    func testAddTickAndDrop() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        let footer = app.buttons["today.footer"]
        XCTAssertTrue(footer.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(footer, in: app)
        footer.tap()
        XCTAssertTrue(app.staticTexts["screen.smalltasks"].waitForExistence(timeout: 20))

        // The task carried 5 days shows the chip; the one made today does not.
        let flag = app.descendants(matching: .any)["smalltask.\(oldTaskId).flag"]
        XCTAssertTrue(flag.waitForExistence(timeout: 20))
        XCTAssertFalse(app.descendants(matching: .any)["smalltask.\(guitarId).flag"].exists)

        // Add stays dimmed until there is a title and an area.
        let add = app.buttons["smalltasks.add"]
        XCTAssertTrue(add.exists)
        XCTAssertFalse(add.isEnabled)
        let field = app.textFields["smalltasks.title"]
        XCTAssertTrue(field.exists)
        field.tap()
        field.typeText("Buy stamps")
        XCTAssertFalse(add.isEnabled)
        let education = app.buttons["smalltasks.area.education"]
        XCTAssertTrue(education.exists)
        education.tap()
        XCTAssertTrue(add.isEnabled)
        add.tap()

        // It is listed, open.
        let tick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'smalltask.' AND identifier ENDSWITH '.tick' AND label == 'Buy stamps'")).firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Buy stamps"].exists)
        XCTAssertEqual(tick.value as? String, "open")
        XCTAssertFalse(add.isEnabled)

        // Ticked, it stays on the list as done.
        if !tick.isHittable { app.swipeUp() }
        tick.tap()
        expectation(for: NSPredicate(format: "value == 'done'"), evaluatedWith: tick)
        waitForExpectations(timeout: 20)

        // Dropping the guitar takes it off the list.
        XCTAssertTrue(app.staticTexts["Restring the old guitar"].exists)
        let menu = app.buttons["smalltask.\(guitarId).menu"]
        XCTAssertTrue(menu.exists)
        menu.tap()
        let drop = app.buttons["Drop"]
        XCTAssertTrue(drop.waitForExistence(timeout: 20))
        drop.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.staticTexts["Restring the old guitar"])
        waitForExpectations(timeout: 20)

        // The ticked task and the flagged one are still there.
        XCTAssertTrue(app.staticTexts["Buy stamps"].exists)
        XCTAssertTrue(app.staticTexts["Return the library book"].exists)
    }
}
