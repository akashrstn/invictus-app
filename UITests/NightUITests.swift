import XCTest

/// The night screen on the fixture server, opened from "Plan tomorrow" on Today (shown in fixture
/// mode at any hour while the night lock is off). One test per step, then the plan coming back
/// accepted or refused after "Send to Claude" and a return to the front (`-fixturePlan`).
final class NightUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"] + extra
        app.launch()
        return app
    }

    /// Today, then "Plan tomorrow", then waits for the night screen and its first sync.
    private func openNight(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        let entry = app.buttons["today.night"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.staticTexts["screen.night"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["night.step.review"].waitForExistence(timeout: 10))
    }

    private func openStep(_ key: String, in app: XCUIApplication) {
        let step = app.buttons["night.step.\(key)"]
        XCTAssertTrue(step.waitForExistence(timeout: 10))
        TodayUITests.scrollTo(step, in: app)
        step.tap()
        expectation(for: NSPredicate(format: "value == 'open'"), evaluatedWith: step)
        waitForExpectations(timeout: 5)
    }

    private func element(_ app: XCUIApplication, prefix: String, label: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", prefix, label))
            .firstMatch
    }

    private func waitValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 10) {
        expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    // MARK: - The four steps

    func testReviewOfToday() {
        let app = launch()
        openNight(app)
        XCTAssertEqual(app.buttons["night.step.review"].value as? String, "open", "step 1 is open first")
        XCTAssertTrue(app.staticTexts["night.review.done"].waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, prefix: "night.review.done.", label: "Porridge").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["night.review.notneeded"].exists)
        XCTAssertTrue(element(app, prefix: "night.review.carried.", label: "Return the library book").exists)
        // One step open at a time.
        openStep("chunks", in: app)
        XCTAssertEqual(app.buttons["night.step.review"].value as? String, "closed")
        XCTAssertFalse(app.staticTexts["night.review.done"].exists)
    }

    func testChunksAndPlacingOne() {
        let app = launch()
        openNight(app)
        openStep("chunks", in: app)

        let placed = app.buttons["night.chunk.cmoda-03"]
        XCTAssertTrue(placed.waitForExistence(timeout: 10))
        XCTAssertEqual(placed.value as? String, "picked")
        let chunk = app.buttons["night.chunk.cmodb-01"]
        XCTAssertTrue(chunk.exists)
        XCTAssertEqual(chunk.value as? String, "not picked")

        TodayUITests.scrollTo(chunk, in: app)
        chunk.tap()
        XCTAssertTrue(app.staticTexts["screen.place"].waitForExistence(timeout: 10))
        // The fixture day has Module A placed at 10:00 and a lab at 14:00: 08:00 is a free gap.
        let gap = app.buttons["place.gap.08:00"]
        XCTAssertTrue(gap.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["place.busy.event-0"].exists)
        XCTAssertFalse(app.buttons["place.confirm"].isEnabled, "nothing chosen yet")
        gap.tap()
        XCTAssertTrue(app.descendants(matching: .any)["place.here"].waitForExistence(timeout: 5))
        let confirm = app.buttons["place.confirm"]
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()

        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.staticTexts["screen.place"])
        waitForExpectations(timeout: 10)
        waitValue(chunk, "picked")

        // Tapping a picked chunk takes it off.
        chunk.tap()
        waitValue(chunk, "not picked")
    }

    func testMealsGymAndWishes() {
        let app = launch()
        openNight(app)
        openStep("extras", in: app)

        let soup = app.buttons["night.meal.Lentil soup"]
        XCTAssertTrue(soup.waitForExistence(timeout: 10))
        XCTAssertEqual(soup.value as? String, "not picked")
        TodayUITests.scrollTo(soup, in: app)
        soup.tap()
        waitValue(soup, "picked")

        let upper = app.buttons["night.gym.upper-a"]
        let lower = app.buttons["night.gym.lower-a"]
        TodayUITests.scrollTo(upper, in: app)
        upper.tap()
        waitValue(upper, "picked")
        TodayUITests.scrollTo(lower, in: app)
        lower.tap()
        waitValue(lower, "picked")
        waitValue(upper, "not picked")

        let field = app.textFields["night.wish.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        TodayUITests.scrollTo(field, in: app)
        field.tap()
        field.typeText("A long walk")
        XCTAssertTrue(app.buttons["night.wish.add"].isEnabled)
        // Return adds it (the keyboard may cover the Add button).
        field.typeText("\n")
        let wish = element(app, prefix: "night.wish.", label: "A long walk")
        XCTAssertTrue(wish.waitForExistence(timeout: 10))
    }

    func testInboxAndSendToClaude() {
        let app = launch()
        openNight(app)
        openStep("inbox", in: app)

        XCTAssertTrue(app.staticTexts["night.inbox"].waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, prefix: "night.inbox.", label: "Module A: practice set 3 at 10:00")
            .waitForExistence(timeout: 10))
        let path = app.staticTexts["night.inbox.path"]
        XCTAssertTrue(path.exists)
        XCTAssertTrue(path.label.contains("inbox.md"))

        let send = app.buttons["night.send"]
        TodayUITests.scrollTo(send, in: app)
        send.tap()
        let toast = app.staticTexts["night.toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 10))
        XCTAssertTrue(toast.label.hasPrefix("Pasted to your clipboard"))
    }

    /// N6 and N8 task 4: the review inbox at the top of the inbox step. A draft is approved, a
    /// next step with no area is binned, and each leaves the list once the server has it.
    func testReviewInboxApproveAndBin() {
        let app = launch()
        openNight(app)
        openStep("inbox", in: app)

        let draft = app.descendants(matching: .any)["night.review.item.draft-cmoda-04"]
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["night.review.item.rvc-cap-seed-1"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["night.review.sorted.cap-seed-2"].exists)
        // N7: a summarised link shows its summary, folded until opened.
        let summary = app.descendants(matching: .any)["night.review.rvc-cap-seed-3.summary"]
        TodayUITests.scrollTo(summary, in: app)
        XCTAssertTrue(summary.exists)
        XCTAssertFalse(app.staticTexts["5. Practise five minutes a day."].exists, "folded")
        let toggle = app.buttons["night.review.rvc-cap-seed-3.summary.toggle"]
        TodayUITests.scrollTo(toggle, in: app)
        toggle.tap()
        XCTAssertTrue(app.staticTexts["5. Practise five minutes a day."].waitForExistence(timeout: 5))

        let approve = app.buttons["night.review.draft-cmoda-04.approve"]
        TodayUITests.scrollTo(approve, in: app)
        approve.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: draft)
        waitForExpectations(timeout: 15)

        let loft = app.descendants(matching: .any)["night.review.item.rv-seed-ns"]
        let bin = app.buttons["night.review.rv-seed-ns.bin"]
        XCTAssertTrue(bin.waitForExistence(timeout: 5))
        TodayUITests.scrollTo(bin, in: app)
        bin.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: loft)
        waitForExpectations(timeout: 15)
    }

    // MARK: - Back to the front (task 6)

    /// Sends, leaves the app, comes back: the sync on return reads the plan's new state.
    private func sendThenLeaveAndReturn(_ app: XCUIApplication) {
        openNight(app)
        openStep("inbox", in: app)
        let send = app.buttons["night.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        TodayUITests.scrollTo(send, in: app)
        send.tap()
        XCTAssertTrue(app.staticTexts["night.toast"].waitForExistence(timeout: 10))
        // The fixture server answers 8 seconds after the inbox arrives (FixtureServer.planDelay),
        // so the sync that sends the action, however slow the simulator, still reads no plan.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(app.staticTexts["night.planned"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["night.refused"].exists)

        XCUIDevice.shared.press(.home)
        // Away long enough that the answer is ready when the app comes back (3 + 6 > 8 seconds).
        Thread.sleep(forTimeInterval: 6)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    }

    func testAcceptedPlanLiftsTheNightScreen() {
        let app = launch(["-fixturePlan", "accepted"])
        sendThenLeaveAndReturn(app)
        let planned = app.staticTexts["night.planned"]
        XCTAssertTrue(planned.waitForExistence(timeout: 20))
        XCTAssertEqual(planned.label, "Tomorrow is planned")
        XCTAssertFalse(app.buttons["night.step.review"].exists, "the steps are gone")
        let done = app.buttons["night.planned.done"]
        XCTAssertTrue(done.exists)
        done.tap()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 10))
    }

    func testRefusedPlanShowsTheReasons() {
        let app = launch(["-fixturePlan", "refused"])
        sendThenLeaveAndReturn(app)
        let refused = app.descendants(matching: .any)["night.refused"]
        XCTAssertTrue(refused.waitForExistence(timeout: 20))
        let reason = app.staticTexts["night.refused.0"]
        XCTAssertTrue(reason.exists)
        XCTAssertEqual(reason.label, "Module A: practice set 3 overlaps the 10:00 lecture")
        XCTAssertTrue(app.staticTexts["night.refused.1"].exists)
        XCTAssertTrue(app.buttons["night.step.inbox"].exists, "the steps stay, to change and send again")
    }
}
