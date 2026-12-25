import XCTest

/// Night 10: the Gym tab against the fixture server's invented splits. Start the next exercise,
/// log a set with the thumb columns, see it ticked, then take a suggested target.
final class GymUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        // A fixed afternoon: before about 08:00 the morning planning sheet covers the tab.
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "16:10"]
        app.launch()
        let tab = app.buttons["tab.gym"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()
        XCTAssertTrue(app.staticTexts["screen.gym"].waitForExistence(timeout: 20))
        return app
    }

    /// Taps once the element can be hit. The tab shell keeps every tab built, and XCUITest's
    /// hittable check reads accessibility frames, which can still count a hidden tab as covering
    /// the shown one. So after 10 s it prints the screen ("screen missing" is what the CI summary
    /// shows) and taps the element's own point on screen; the next assertion checks it worked.
    private func press(_ element: XCUIElement, in app: XCUIApplication) {
        // Its own expectation, not the test's: a later waitForExpectations would wait on it again.
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)
        if XCTWaiter().wait(for: [hittable], timeout: 10) == .completed {
            element.tap()
            return
        }
        print("screen missing: \(element) reported covered; tapping its point\n\(app.debugDescription)")
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Waits for a screen. The CI simulator can take several seconds over one look at the screen, so
    /// 5 s sometimes ran out after one or two looks (23 Dec). If it never comes, the screen is
    /// printed, which tells a lost tap from a slow one.
    private func appears(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        if element.waitForExistence(timeout: 20) { return true }
        print("screen missing: \(element)\n\(app.debugDescription)")
        return false
    }

    private func waitForLabel(_ label: String, of element: XCUIElement) {
        expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    func testStartLogASetAndSeeItTicked() {
        let app = launch()
        let next = app.staticTexts["gym.next.name"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        XCTAssertEqual(next.label, "Barbell floor press")

        press(app.buttons["gym.next.start"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        let first = app.buttons["gym.set.1"]
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertEqual(first.value as? String, "to do")
        press(first, in: app)

        XCTAssertTrue(appears(app.staticTexts["screen.gym.log"], in: app))
        let reps = app.staticTexts["gym.reps.value"]
        XCTAssertEqual(reps.label, "5")
        XCTAssertEqual(app.staticTexts["gym.weight.value"].label, "60")
        press(app.buttons["gym.reps.plus"], in: app)
        waitForLabel("6", of: reps)
        press(app.buttons["gym.weight.plus"], in: app)
        let weight = app.staticTexts["gym.weight.value"]
        waitForLabel("62.5", of: weight)
        press(app.buttons["gym.saveSet"], in: app)

        // Saving moves on to set 2; back on the exercise, set 1 is ticked.
        let title = app.staticTexts["screen.gym.log"]
        let moved = expectation(for: NSPredicate(format: "label == %@", "Set 2 of 3"), evaluatedWith: title)
        wait(for: [moved], timeout: 20)
        press(app.buttons["gym.log.back"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        XCTAssertEqual(app.buttons["gym.set.1"].value as? String, "done")
        XCTAssertEqual(app.buttons["gym.set.2"].value as? String, "to do")

        // Opened again it has what was saved; the minus buttons go down a step, and Clear takes it off.
        press(app.buttons["gym.set.1"], in: app)
        XCTAssertTrue(appears(title, in: app))
        waitForLabel("6", of: reps)
        waitForLabel("62.5", of: weight)
        press(app.buttons["gym.reps.minus"], in: app)
        waitForLabel("5", of: reps)
        press(app.buttons["gym.weight.minus"], in: app)
        waitForLabel("60", of: weight)
        press(app.buttons["gym.clearSet"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        expectation(for: NSPredicate(format: "value == 'to do'"), evaluatedWith: app.buttons["gym.set.1"])
        waitForExpectations(timeout: 20)
    }

    /// Last time's sets on the list and by each set, and the rest that a saved set starts.
    func testLastTimeShowsAndSavingASetStartsTheRest() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["gym.week"].exists)
        press(app.buttons["gym.split.Pull"], in: app)
        let row = app.buttons["gym.row.Cable row"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        XCTAssertTrue(row.label.contains("Last time 10, 10, 10 at 50 kg"), row.label)
        press(row, in: app)
        let first = app.buttons["gym.set.1"]
        XCTAssertTrue(appears(first, in: app))
        XCTAssertTrue(first.label.contains("Last time 10 at 50 kg"), first.label)
        press(first, in: app)

        XCTAssertTrue(appears(app.staticTexts["screen.gym.log"], in: app))
        let any = app.descendants(matching: .any)
        let rest = any["gym.log.rest.time"]
        XCTAssertFalse(rest.exists)
        press(app.buttons["gym.saveSet"], in: app)
        XCTAssertTrue(appears(rest, in: app))
        XCTAssertTrue(rest.label.contains("Next: Set 2 of Cable row"), rest.label)
        XCTAssertTrue(app.buttons["gym.saveSet"].isHittable, "the rest leaves room for Save set")
        press(app.buttons["gym.log.rest.skip"], in: app)
        XCTAssertTrue(rest.waitForNonExistence(timeout: 20))
    }

    /// Testers, 5 Dec: sets saved on Push vanished once a set was logged on Pull.
    func testSetsStayAfterLoggingOnAnotherSplit() {
        let app = launch()
        press(app.buttons["gym.next.start"], in: app)
        XCTAssertTrue(app.buttons["gym.set.1"].waitForExistence(timeout: 20))
        press(app.buttons["gym.set.1"], in: app)
        let title = app.staticTexts["screen.gym.log"]
        XCTAssertTrue(appears(title, in: app))
        // Three sets of Barbell floor press; the third save returns to the exercise.
        for next in ["Set 2 of 3", "Set 3 of 3"] {
            press(app.buttons["gym.saveSet"], in: app)
            wait(for: [expectation(for: NSPredicate(format: "label == %@", next), evaluatedWith: title)], timeout: 20)
        }
        press(app.buttons["gym.saveSet"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        XCTAssertEqual(app.buttons["gym.set.3"].value as? String, "done")
        press(app.buttons["gym.back"], in: app)
        let progress = app.staticTexts["gym.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 20))
        XCTAssertEqual(progress.label, "1 of 3 done")

        // One set of Cable row on Pull.
        press(app.buttons["gym.split.Pull"], in: app)
        let row = app.buttons["gym.row.Cable row"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        press(row, in: app)
        XCTAssertTrue(app.buttons["gym.set.1"].waitForExistence(timeout: 20))
        press(app.buttons["gym.set.1"], in: app)
        XCTAssertTrue(appears(title, in: app))
        press(app.buttons["gym.saveSet"], in: app)
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "Set 2 of 3"), evaluatedWith: title)], timeout: 20)
        press(app.buttons["gym.log.back"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        press(app.buttons["gym.back"], in: app)

        // Back on Push: the exercise is still done, its sets still saved.
        press(app.buttons["gym.split.Push"], in: app)
        wait(for: [expectation(for: NSPredicate(format: "label == %@", "1 of 3 done"), evaluatedWith: progress)], timeout: 20)
        let press1 = app.buttons["gym.row.Barbell floor press"]
        XCTAssertTrue(press1.waitForExistence(timeout: 20))
        XCTAssertEqual(press1.value as? String, "done")
        press(press1, in: app)
        XCTAssertTrue(app.buttons["gym.set.1"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons["gym.set.1"].value as? String, "done")
        XCTAssertEqual(app.buttons["gym.set.3"].value as? String, "done")
    }

    /// A swipe from the left edge goes back one screen at a time; a short one stays.
    func testSwipeFromTheEdgeGoesBack() {
        let app = launch()
        press(app.buttons["gym.next.start"], in: app)
        XCTAssertTrue(app.buttons["gym.set.1"].waitForExistence(timeout: 20))
        press(app.buttons["gym.set.1"], in: app)
        let log = app.staticTexts["screen.gym.log"]
        XCTAssertTrue(appears(log, in: app))

        swipeFromEdge(app, to: 0.15)
        XCTAssertTrue(log.exists)

        swipeFromEdge(app, to: 0.9)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        XCTAssertTrue(log.waitForNonExistence(timeout: 20))

        swipeFromEdge(app, to: 0.9)
        XCTAssertTrue(app.staticTexts["gym.next.name"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["screen.gym.exercise"].waitForNonExistence(timeout: 20))
    }

    private func swipeFromEdge(_ app: XCUIApplication, to x: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.45))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.45))
        // Held at the end, so only the distance counts.
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.3)
    }

    func testUseTheSuggestedTarget() {
        let app = launch()
        press(app.buttons["gym.split.Pull"], in: app)
        let row = app.buttons["gym.row.Cable row"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        press(row, in: app)

        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        XCTAssertTrue(app.staticTexts["gym.suggestion"].waitForExistence(timeout: 20))
        let use = app.buttons["gym.useTarget"]
        XCTAssertTrue(use.exists)
        press(use, in: app)
        XCTAssertTrue(use.waitForNonExistence(timeout: 20))

        press(app.buttons["gym.set.1"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.log"], in: app))
        XCTAssertEqual(app.staticTexts["gym.weight.value"].label, "52.5")
        XCTAssertEqual(app.staticTexts["gym.reps.value"].label, "8")
    }
}
