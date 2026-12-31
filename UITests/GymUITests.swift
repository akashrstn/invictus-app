import XCTest

/// The Gym tab against the fixture server's invented splits: a workout from Start to Finish.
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

    private func waitForValue(_ value: String, of element: XCUIElement) {
        expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    /// Saves the set showing and, when a rest follows, ends it.
    private func save(in app: XCUIApplication, rests: Bool = true) {
        press(app.buttons["gym.saveSet"], in: app)
        if rests { press(app.buttons["gym.log.rest.skip"], in: app) }
    }

    /// One workout from Start to the first rest: buttons, any weight typed, saved, put right, cleared.
    func testStartLogASetAndPutItRight() {
        let app = launch()
        let next = app.staticTexts["gym.next.name"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        XCTAssertEqual(next.label, "First: Barbell floor press")
        press(app.buttons["gym.start"], in: app)

        let title = app.staticTexts["screen.gym.log"]
        XCTAssertTrue(appears(title, in: app))
        XCTAssertEqual(title.label, "Set 1 of 3")
        XCTAssertTrue(app.staticTexts["gym.clock"].exists, "the workout's own clock runs")
        XCTAssertFalse(app.buttons["plus"].isHittable, "the + leaves the corner to Save Set")
        let reps = app.buttons["gym.reps.value"], weight = app.buttons["gym.weight.value"]
        waitForValue("5", of: reps)
        waitForValue("60", of: weight)
        press(app.buttons["gym.reps.plus"], in: app)
        waitForValue("6", of: reps)
        press(app.buttons["gym.weight.plus"], in: app)
        waitForValue("62.5", of: weight)
        press(app.buttons["gym.weight.minus"], in: app)
        waitForValue("60", of: weight)

        // Any weight at all, typed.
        press(weight, in: app)
        for key in ["6", "1", ".", "2", "5"] { press(app.buttons["gym.key.\(key)"], in: app) }
        press(app.buttons["gym.keypad.use"], in: app)
        waitForValue("61.25", of: weight)
        press(app.buttons["gym.saveSet"], in: app)

        // The rest comes by itself and leads to set 2, on the weight just lifted.
        let rest = app.descendants(matching: .any)["gym.log.rest.time"]
        XCTAssertTrue(appears(rest, in: app))
        XCTAssertTrue(rest.label.contains("Next: Set 2 of Barbell floor press"), rest.label)
        press(app.buttons["gym.log.change"], in: app)
        waitForLabel("Set 1 of 3", of: title)
        waitForValue("6", of: reps)
        press(app.buttons["gym.reps.minus"], in: app)
        waitForValue("5", of: reps)
        press(app.buttons["gym.saveSet"], in: app)
        XCTAssertTrue(appears(rest, in: app), "back to the rest under way")
        press(app.buttons["gym.log.rest.skip"], in: app)
        waitForLabel("Set 2 of 3", of: title)
        waitForValue("61.25", of: weight)

        // Any set is one tap away, and shows what was lifted.
        XCTAssertTrue(app.buttons["gym.chip.1"].label.contains("5 × 61.25"), app.buttons["gym.chip.1"].label)
        press(app.buttons["gym.chip.3"], in: app)
        waitForLabel("Set 3 of 3", of: title)

        press(app.buttons["gym.log.back"], in: app)
        let progress = app.staticTexts["gym.progress"]
        XCTAssertTrue(appears(progress, in: app))
        waitForLabel("1 of 9 Sets Done", of: progress)
        press(app.buttons["gym.row.Barbell floor press"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.exercise"], in: app))
        let first = app.buttons["gym.set.1"]
        XCTAssertEqual(first.value as? String, "done")
        XCTAssertTrue(first.label.contains("5 Reps at 61.25 kg"), first.label)
        press(first, in: app)
        XCTAssertTrue(appears(title, in: app))
        press(app.buttons["gym.clearSet"], in: app)
        XCTAssertTrue(app.buttons["gym.log.swap"].waitForExistence(timeout: 20), "a set to do again")
        press(app.buttons["gym.log.back"], in: app)
        waitForValue("to do", of: first)
    }

    /// A pair goes in turns: straight to the other exercise, then the rest his plan gives.
    func testAPairGoesInTurns() {
        let app = launch()
        press(app.buttons["gym.split.Arms and core"], in: app)
        press(app.buttons["gym.start"], in: app)
        let name = app.buttons["gym.log.name"]
        XCTAssertTrue(appears(name, in: app))
        XCTAssertTrue(name.label.contains("Cable curl"), name.label)
        XCTAssertTrue(app.staticTexts["gym.log.cues"].label.contains("Half Reps · Pulley at 2"))
        press(app.buttons["gym.warmup"], in: app)
        waitForValue("done", of: app.buttons["gym.warmup"])
        save(in: app, rests: false)
        expectation(for: NSPredicate(format: "label CONTAINS 'Cable pushdown'"), evaluatedWith: name)
        waitForExpectations(timeout: 20)
        XCTAssertFalse(app.buttons["gym.log.rest.skip"].exists, "no rest inside the pair")
        save(in: app)
        expectation(for: NSPredicate(format: "label CONTAINS 'Cable curl'"), evaluatedWith: name)
        waitForExpectations(timeout: 20)
        XCTAssertEqual(app.staticTexts["screen.gym.log"].label, "Set 2 of 2")
    }

    /// Testers, 5 Dec: sets saved on Push vanished once a set was logged on Pull.
    func testSetsStayAfterLoggingOnAnotherSplit() {
        let app = launch()
        press(app.buttons["gym.start"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.log"], in: app))
        for _ in 1...3 { save(in: app) }
        press(app.buttons["gym.log.back"], in: app)
        let progress = app.staticTexts["gym.progress"]
        waitForLabel("3 of 9 Sets Done", of: progress)

        press(app.buttons["gym.split.Pull"], in: app)
        let row = app.buttons["gym.row.Cable row"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        XCTAssertTrue(row.label.contains("Last Time 10, 10, 10 at 50 kg"), row.label)
        press(app.buttons["gym.start"], in: app)
        // Push is still running: he is asked once.
        press(app.buttons["Finish and Start"].firstMatch, in: app)
        waitForValue("52.5", of: app.buttons["gym.weight.value"])
        save(in: app)
        press(app.buttons["gym.log.back"], in: app)

        press(app.buttons["gym.split.Push"], in: app)
        waitForLabel("3 of 9 Sets Done", of: progress)
        waitForValue("done", of: app.buttons["gym.row.Barbell floor press"])
    }

    /// Finishing early from the list: what is left is said, and the next weight is saved on the way out.
    func testFinishSavesTheNextWeight() {
        let app = launch()
        press(app.buttons["gym.start"], in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.log"], in: app))
        for _ in 1...3 { save(in: app) }
        press(app.buttons["gym.log.day"], in: app)
        XCTAssertTrue(appears(app.staticTexts["gym.day.sheet"], in: app))
        let end = app.buttons["gym.sheet.finish"]
        app.swipeUp()
        press(end, in: app)
        XCTAssertTrue(appears(app.staticTexts["screen.gym.recap"], in: app))
        XCTAssertTrue(app.staticTexts["gym.recap.left"].label.contains("Cable pushdown"))
        let next = app.buttons["gym.recap.next.Barbell floor press"]
        XCTAssertTrue(next.label.contains("62.5 kg"), next.label)
        press(app.buttons["gym.recap.finish"], in: app)
        XCTAssertTrue(app.staticTexts["screen.gym.recap"].waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.buttons["gym.start"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["gym.finish"].exists, "the workout is over")
    }

    /// The machine is taken: another exercise for the same muscle, or none.
    func testSwapAndSkip() {
        let app = launch()
        press(app.buttons["gym.start"], in: app)
        let name = app.buttons["gym.log.name"]
        XCTAssertTrue(appears(name, in: app))
        press(app.buttons["gym.log.swap"], in: app)
        press(app.buttons["gym.skip"], in: app)
        expectation(for: NSPredicate(format: "label CONTAINS 'Machine incline press'"), evaluatedWith: name)
        waitForExpectations(timeout: 20)
        press(app.buttons["gym.log.swap"], in: app)
        press(app.buttons["gym.swap.Dumbbell incline press"], in: app)
        expectation(for: NSPredicate(format: "label CONTAINS 'Dumbbell incline press'"), evaluatedWith: name)
        waitForExpectations(timeout: 20)
        waitForValue("22.5", of: app.buttons["gym.weight.value"])
    }

    /// A swipe from the left edge goes back one screen at a time; a short one stays.
    func testSwipeFromTheEdgeGoesBack() {
        let app = launch()
        press(app.buttons["gym.row.Barbell floor press"], in: app)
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
}
