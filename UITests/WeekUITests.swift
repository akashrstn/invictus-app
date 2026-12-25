import XCTest

/// Night 9: the Sunday week screen on the fixture server, with the lock forced to row 3
/// (Sunday 22:30, week not done) by `-lockClock` and `-lockInputs`. Every check waits for an
/// element by its accessibility identifier.
final class WeekUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private static let sundayInputs = "{\"plan_for_target_day\":false,\"skip_logged\":false," +
        "\"timer_or_gym_running\":false,\"sunday\":true,\"week_done\":false,\"plan_for_today\":true}"

    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "22:30", "-nightLock", "on",
                               "-lockClock", "22:30", "-lockInputs", WeekUITests.sundayInputs] + extra
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func waitUntilEnabled(_ element: XCUIElement, _ enabled: Bool, timeout: TimeInterval = 20) -> Bool {
        let predicate = NSPredicate(format: "isEnabled == %@", NSNumber(value: enabled))
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [wait], timeout: timeout) == .completed
    }

    /// Row 3: the week screen comes first, with no tab bar and the + kept. Both carried tasks get
    /// a decision behind the one button; then "Plan tomorrow" leads to the night screen (row 2).
    func testWeekFirstThenDecideThenNightScreen() {
        let app = launch()
        XCTAssertTrue(element("screen.week", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(element("week.board.cd1", in: app).waitForExistence(timeout: 20), "boards show once synced")
        XCTAssertTrue(app.buttons["plus"].waitForExistence(timeout: 20), "capture still works")
        let tab = app.buttons["tab.today"]
        XCTAssertTrue(!tab.exists || !tab.isHittable, "the tab bar is hidden on the week screen")
        XCTAssertFalse(app.buttons["week.done"].exists, "no way on until the carried tasks are decided")

        let carried = app.buttons["week.carried"]
        XCTAssertTrue(carried.waitForExistence(timeout: 20))
        XCTAssertEqual(carried.label, "Decide 2 carried tasks")
        carried.tap()
        XCTAssertTrue(element("screen.weekCarried", in: app).waitForExistence(timeout: 20))
        app.buttons["weekCarried.do.wt-1"].tap()
        app.buttons["weekCarried.drop.wt-2"].tap()

        // The sheet closes by itself once all are decided; the primary button takes its place.
        let done = app.buttons["week.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        done.tap()
        XCTAssertTrue(element("lock.nightScreen", in: app).waitForExistence(timeout: 20))
    }

    /// A chunk picked for next week shows its tick and a day menu.
    func testPickANextWeekChunk() {
        let app = launch()
        XCTAssertTrue(element("screen.week", in: app).waitForExistence(timeout: 20))
        let chunk = app.buttons["week.chunk.cd1-06"]
        XCTAssertTrue(chunk.waitForExistence(timeout: 20))
        chunk.tap()
        XCTAssertTrue(element("week.chunk.day.cd1-06", in: app).waitForExistence(timeout: 20))
        XCTAssertEqual(chunk.value as? String, "Picked for next week")
        chunk.tap()
        XCTAssertTrue(waitGone(element("week.chunk.day.cd1-06", in: app)))
    }

    /// "Later" needs a reason of 3 characters, then passes the week over to the night screen.
    func testLaterNeedsAReason() {
        let app = launch()
        XCTAssertTrue(element("screen.week", in: app).waitForExistence(timeout: 20))
        app.buttons["week.later"].tap()
        XCTAssertTrue(element("screen.weekLater", in: app).waitForExistence(timeout: 20))
        let skip = app.buttons["weekLater.skip"]
        XCTAssertFalse(skip.isEnabled)
        let reason = element("weekLater.reason", in: app)
        reason.tap()
        reason.typeText("ab")
        XCTAssertTrue(waitUntilEnabled(skip, false))
        reason.typeText("c")
        XCTAssertTrue(waitUntilEnabled(skip, true))
        skip.tap()
        XCTAssertTrue(element("lock.nightScreen", in: app).waitForExistence(timeout: 20))
    }

    /// Testers, 6 Dec: at the largest text size the sheet stayed at half height with no
    /// "Skip the week" button to reach, so the app could not be got past on a Sunday.
    func testLargestTextLaterCanBeSkipped() {
        let app = launch(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(element("screen.week", in: app).waitForExistence(timeout: 20))
        app.buttons["week.later"].tap()
        XCTAssertTrue(element("screen.weekLater", in: app).waitForExistence(timeout: 20))
        let reason = element("weekLater.reason", in: app)
        XCTAssertTrue(reason.waitForExistence(timeout: 20))
        reason.tap()
        reason.typeText("tired")
        let skip = app.buttons["weekLater.skip"]
        for _ in 0..<4 where !skip.isHittable { app.swipeUp() }
        XCTAssertTrue(skip.isHittable, "Skip the week cannot be reached at the largest text size")
        skip.tap()
        XCTAssertTrue(element("lock.nightScreen", in: app).waitForExistence(timeout: 20))
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval = 20) -> Bool {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [wait], timeout: timeout) == .completed
    }
}
