import XCTest

/// Wake and sleep times on the fixture day (`-fixtureDayTimes`): the morning question, and an earlier
/// bedtime that leaves a block with nowhere to go.
final class DayTimesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(at clock: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-fixtureDayTimes", "-resetState", "-fixtureClock", clock]
        app.launch()
        return app
    }

    private func waitUntilGone(_ element: XCUIElement) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    private func waitFor(_ format: String, _ element: XCUIElement) {
        expectation(for: NSPredicate(format: format), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    func testOneTapWhenTheMorningIsAsPlanned() {
        let app = launch(at: "08:20")
        let yes = app.buttons["times.morning.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 30))
        yes.tap()
        waitUntilGone(yes)
        // The row to change them by stays.
        XCTAssertTrue(app.buttons["times.wake"].waitForExistence(timeout: 20))
        waitFor("value == '08:00'", app.buttons["times.wake"])
        let sleep = app.buttons["times.sleep"]
        waitFor("value BEGINSWITH '00:00, Early '", sleep)

        // Yes also saved tonight's bedtime: only a saved time has a way back to the usual one.
        TodayUITests.scrollTo(sleep, in: app)
        sleep.tap()
        let usual = app.buttons["dayTime.usual"]
        XCTAssertTrue(usual.waitForExistence(timeout: 20), "Yes saved no bedtime")
        usual.tap()
        waitFor("exists == true AND label ENDSWITH 'Back to the Usual Time'", app.staticTexts["undo.toast"])
    }

    func testUpLaterThanPlanned() {
        // The clock starts within half a minute of this, and the time given rounds down to 5 minutes:
        // 09:41 leaves the test the most time before 09:45 without starting before 09:40.
        let app = launch(at: "09:41")
        let upNow = app.buttons["times.morning.now"]
        XCTAssertTrue(upNow.waitForExistence(timeout: 30))
        upNow.tap()
        waitUntilGone(upNow)
        waitFor("exists == true AND value == '09:40'", app.buttons["times.wake"])
    }

    /// In the evening the sheet set this morning's waking, and tomorrow stayed as it was.
    func testInTheEveningWakeUpSetsTomorrow() {
        let app = launch(at: "18:29")
        let wake = app.buttons["times.wake"]
        XCTAssertTrue(wake.waitForExistence(timeout: 30))
        waitFor("value BEGINSWITH '08:00, '", wake)
        wake.tap()
        XCTAssertTrue(app.staticTexts["screen.dayTime"].waitForExistence(timeout: 20))
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "09")
        let set = app.buttons["dayTime.set"]
        waitFor("label ENDSWITH '09:00'", set)
        waitFor("label CONTAINS 'Tonight, 9 Hr'", app.staticTexts["dayTime.line"])
        set.tap()
        waitFor("value BEGINSWITH '09:00, '", wake)

        // This morning's can still be put right.
        wake.tap()
        let days = app.segmentedControls["dayTime.day"]
        XCTAssertTrue(days.waitForExistence(timeout: 20))
        days.buttons.element(boundBy: 0).tap()
        waitFor("label ENDSWITH '08:00'", set)
    }

    func testAnEarlierBedtimeAsksWhatGoes() {
        let app = launch(at: "13:00")
        let sleep = app.buttons["times.sleep"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["overflow.open"].exists)
        sleep.tap()
        XCTAssertTrue(app.staticTexts["screen.dayTime"].waitForExistence(timeout: 20))
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "21")
        let set = app.buttons["dayTime.set"]
        waitFor("label ENDSWITH '21:00'", set)
        set.tap()

        // The free evening runs to 21:30.
        let open = app.buttons["overflow.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        waitFor("value == '21:00'", sleep)
        TodayUITests.scrollTo(open, in: app)
        open.tap()
        let confirm = app.buttons["overflow.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 20))
        XCTAssertEqual(confirm.label, "Move 1 Block to Tomorrow")
        confirm.tap()
        waitUntilGone(open)
        waitFor("exists == true AND label CONTAINS[c] 'moved to '", app.staticTexts["undo.toast"])
        let evening = TodayUITests.blockRows(in: app).matching(NSPredicate(format: "label == 'Free evening'")).firstMatch
        waitUntilGone(evening)
    }
}
