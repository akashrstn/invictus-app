import XCTest

/// A timer that begins on the laptop, played by the fixture server (`-fixtureLaptopTimer`: it starts 6
/// seconds after the first sync, is paused at 25 and ends at 45), and Pause and Resume on the phone.
final class LaptopTimerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "08:20", extra]
        app.launch()
        return app
    }

    func testTheLaptopsTimerComesAndPausesAndGoes() {
        let app = launch("-fixtureLaptopTimer")
        let screen = app.descendants(matching: .any)["timer.screen"]
        if !screen.waitForExistence(timeout: 60) {
            TodayUITests.report("the laptop's timer did not open", in: app)
            return XCTFail("the laptop's timer did not open")
        }
        XCTAssertTrue(app.buttons["timer.resume"].waitForExistence(timeout: 60), "it is not shown paused")
        XCTAssertTrue(screen.waitForNonExistence(timeout: 60), "it stays after its end")
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
    }

    func testPauseAndResumeOnThePhone() {
        let app = launch("-fixtureTimer")
        let start = PerfUITests.timerButton(in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(start, in: app)
        start.tap()

        let pause = app.buttons["timer.pause"], resume = app.buttons["timer.resume"]
        XCTAssertTrue(pause.waitForExistence(timeout: 20))
        pause.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["timer.plus25"].exists)
        // Over at least one look at the server, it stays paused.
        Thread.sleep(forTimeInterval: 6)
        XCTAssertTrue(resume.exists)
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 6)
        XCTAssertTrue(pause.exists, "the server's answer paused it again")
    }
}
