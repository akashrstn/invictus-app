import XCTest

/// N7 tasks 5 and 6: Settings > Autonomy sets a level per capture type, and Settings > Activity
/// lists what was done, newest first, with Undo where it exists (fixture server, invented rows).
final class AutonomyActivityUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func openSettings() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()
        TodayUITests.openSettings(in: app)
        return app
    }

    func testActivityIsNewestFirstAndUndoes() {
        let app = openSettings()
        let open = app.buttons["settings.activity"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.tap()
        XCTAssertTrue(app.staticTexts["screen.activity"].waitForExistence(timeout: 20))

        let newest = app.descendants(matching: .any)["activity.audit-seed-3"]
        let filed = app.descendants(matching: .any)["activity.audit-seed-2"]
        let oldest = app.descendants(matching: .any)["activity.audit-seed-1"]
        XCTAssertTrue(filed.waitForExistence(timeout: 20))
        XCTAssertTrue(newest.exists && oldest.exists)
        XCTAssertLessThan(newest.frame.minY, filed.frame.minY, "newest first")
        XCTAssertLessThan(filed.frame.minY, oldest.frame.minY)
        XCTAssertFalse(app.buttons["activity.audit-seed-1.undo"].exists, "no undo where none exists")

        let undo = app.buttons["activity.audit-seed-2.undo"]
        XCTAssertTrue(undo.exists)
        undo.tap()
        XCTAssertTrue(app.staticTexts["activity.audit-seed-2.undone"].waitForExistence(timeout: 20))

        // Reopened, the server's log has the undo on top and no second Undo. The queued undo can take
        // a moment to reach the server, and the page asks for the log as it opens.
        let logged = app.descendants(matching: .any)["activity.audit-undo-seed-2"]
        for _ in 0..<5 where !logged.exists {
            app.buttons["activity.done"].tap()
            XCTAssertTrue(app.staticTexts["screen.activity"].waitForNonExistence(timeout: 20))
            open.tap()
            XCTAssertTrue(app.staticTexts["screen.activity"].waitForExistence(timeout: 20))
            _ = logged.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(logged.exists, "the log does not have the undo")
        XCTAssertFalse(app.buttons["activity.audit-seed-2.undo"].exists)
    }

    func testAutonomyChoiceIsSelectedAndKept() {
        let app = openSettings()
        let open = app.buttons["settings.autonomy"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        open.tap()
        XCTAssertTrue(app.staticTexts["screen.autonomy"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["autonomy.link.line"].label, "Default: ask first")

        let quiet = app.buttons["autonomy.link.quiet"]
        XCTAssertTrue(quiet.exists)
        XCTAssertEqual(quiet.value as? String, "not selected")
        quiet.tap()
        expectation(for: NSPredicate(format: "value == 'selected'"), evaluatedWith: quiet)
        waitForExpectations(timeout: 20)
        XCTAssertTrue(app.staticTexts["autonomy.link.line"].label.hasPrefix("It is filed at once with no toast"))

        // Closed and opened again, the choice is still there (the synced setting).
        app.buttons["autonomy.done"].tap()
        XCTAssertTrue(app.staticTexts["screen.autonomy"].waitForNonExistence(timeout: 20))
        open.tap()
        XCTAssertTrue(app.staticTexts["screen.autonomy"].waitForExistence(timeout: 20))
        expectation(for: NSPredicate(format: "exists == true AND value == 'selected'"), evaluatedWith: quiet)
        waitForExpectations(timeout: 20)
    }
}
