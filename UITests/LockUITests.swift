import XCTest

/// The 22:00 lock on fixtures, with the clock and the inputs injected (`-lockClock`,
/// `-lockInputs`) and the night switch on (`-nightLock on`). Every check waits for an element
/// by its accessibility identifier.
final class LockUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The lock-cases.json keys, all six, as one JSON object.
    private static func inputsJSON(planForTargetDay: Bool = false, skipLogged: Bool = false,
                                   timerOrGymRunning: Bool = false, sunday: Bool = false,
                                   weekDone: Bool = false, planForToday: Bool = true) -> String {
        "{\"plan_for_target_day\":\(planForTargetDay),\"skip_logged\":\(skipLogged)," +
            "\"timer_or_gym_running\":\(timerOrGymRunning),\"sunday\":\(sunday)," +
            "\"week_done\":\(weekDone),\"plan_for_today\":\(planForToday)}"
    }

    private func launch(clock: String, inputs: String, nightLock: String = "on") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState",
                               "-nightLock", nightLock, "-lockClock", clock, "-lockInputs", inputs]
        app.launch()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func waitUntilEnabled(_ element: XCUIElement, _ enabled: Bool, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "isEnabled == %@", NSNumber(value: enabled))
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [wait], timeout: timeout) == .completed
    }

    /// Row 2: 22:30, nothing planned. The night screen, no tab bar, the + stays. "Not tonight"
    /// keeps Unlock dim until the reason has 3 characters, then lifts the lock (row 5).
    func testRow2NightLockedAndNotTonight() {
        let app = launch(clock: "22:30", inputs: LockUITests.inputsJSON())

        XCTAssertTrue(element("lock.nightScreen", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["plus"].waitForExistence(timeout: 5))
        assertTabBarHidden(in: app, "the tab bar is hidden while locked")

        let notTonight = app.buttons["lock.notTonight"]
        XCTAssertTrue(notTonight.waitForExistence(timeout: 5))
        notTonight.tap()

        XCTAssertTrue(element("screen.notTonight", in: app).waitForExistence(timeout: 5))
        let reason = element("notTonight.reason", in: app)
        XCTAssertTrue(reason.waitForExistence(timeout: 5))
        let unlock = app.buttons["notTonight.unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5))
        XCTAssertFalse(unlock.isEnabled, "Unlock is off with no reason")

        reason.tap()
        reason.typeText("ab")
        XCTAssertTrue(waitUntilEnabled(unlock, false), "two characters are not enough")
        reason.typeText("c")
        XCTAssertTrue(waitUntilEnabled(unlock, true), "three characters unlock")
        unlock.tap()

        XCTAssertTrue(element("lock.skippedBanner", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("lock.nightScreen", in: app).exists)
    }

    /// Row 4: 22:30 with tomorrow planned. Normal tabs, tomorrow shown under today.
    func testRow4TomorrowPlanned() {
        let app = launch(clock: "22:30", inputs: LockUITests.inputsJSON(planForTargetDay: true))

        XCTAssertTrue(element("lock.tomorrowShown", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("lock.nightScreen", in: app).exists)
    }

    /// Row 5: 23:30 with a skip logged. Normal tabs; the morning opens on planning.
    func testRow5SkipLogged() {
        let app = launch(clock: "23:30", inputs: LockUITests.inputsJSON(skipLogged: true))

        XCTAssertTrue(element("lock.skippedBanner", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("lock.nightScreen", in: app).exists)
    }

    /// Row 6: 22:15 with a timer or gym session running. Only that, with "plan after this";
    /// no tab bar, the + stays.
    func testRow6RunningOnly() {
        let app = launch(clock: "22:15", inputs: LockUITests.inputsJSON(timerOrGymRunning: true))

        XCTAssertTrue(element("lock.runningOnly", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(element("lock.planAfterThis", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["plus"].waitForExistence(timeout: 5))
        assertTabBarHidden(in: app, "the tab bar is hidden")
        XCTAssertFalse(element("lock.nightScreen", in: app).exists)
    }

    /// The night switch off (as shipped): row 2's inputs at 22:30 give the normal tabs.
    func testSwitchOffIsNormal() {
        let app = launch(clock: "22:30", inputs: LockUITests.inputsJSON(), nightLock: "off")

        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 5))
        XCTAssertFalse(element("lock.nightScreen", in: app).exists)
    }

    /// Hidden as TabShell hides it (and as the focus timer test checks): faded out, not tappable
    /// and left out of accessibility, so the button is either gone or not hittable.
    private func assertTabBarHidden(in app: XCUIApplication, _ message: String) {
        let tab = app.buttons["tab.today"]
        let hidden = NSPredicate(format: "exists == false OR hittable == false")
        let wait = XCTNSPredicateExpectation(predicate: hidden, object: tab)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: 5), .completed, message)
    }
}
