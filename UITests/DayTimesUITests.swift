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

    func testOneTapWhenTheMorningIsAsPlanned() {
        let app = launch(at: "08:20")
        let yes = app.buttons["times.morning.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 30))
        yes.tap()
        waitUntilGone(yes)
        // The row to change them by stays.
        XCTAssertTrue(app.buttons["times.wake"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons["times.wake"].value as? String, "08:00")
        XCTAssertEqual(app.buttons["times.sleep"].value as? String, "00:00")
    }

    func testUpLaterThanPlanned() {
        let app = launch(at: "09:42")
        let upNow = app.buttons["times.morning.now"]
        XCTAssertTrue(upNow.waitForExistence(timeout: 30))
        upNow.tap()
        waitUntilGone(upNow)
        // The minute may turn while the test runs, but not past the next 5 minute mark.
        XCTAssertEqual(app.buttons["times.wake"].value as? String, "09:40")
    }

    func testAnEarlierBedtimeAsksWhatGoes() {
        let app = launch(at: "13:00")
        let sleep = app.buttons["times.sleep"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["overflow.open"].exists)
        sleep.tap()
        XCTAssertTrue(app.staticTexts["screen.dayTime"].waitForExistence(timeout: 20))
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "21")
        app.buttons["dayTime.set"].tap()

        // The free evening runs to 21:30.
        let open = app.buttons["overflow.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        XCTAssertEqual(sleep.value as? String, "21:00")
        TodayUITests.scrollTo(open, in: app)
        open.tap()
        let confirm = app.buttons["overflow.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 20))
        XCTAssertEqual(confirm.label, "Move 1 block to tomorrow")
        confirm.tap()
        waitUntilGone(open)
    }
}
