import XCTest

/// Performance runs on the fixture day, the same conditions before and after a change:
/// `-fixtureServer -resetState -fixtureClock 08:20` (Module A is the current block), Debug build,
/// the CI simulator. Skipped unless PERF=1 (CI's perf step sets it), so the normal UI test run
/// stays as fast as before. The numbers are XCTest's own: `measured [...] average: ...` lines.
///
/// Limits: an XCUITest clock includes the test runner's own querying of the screen (tens to
/// hundreds of ms), so a clock number is for comparing runs under the same conditions, not an
/// absolute frame time. The hitch metrics need a real scroll signpost and may read 0 on a simulator.
final class PerfUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PERF"] == "1", "PERF=1 runs the performance tests")
    }

    static let arguments = ["-fixtureServer", "-resetState", "-fixtureClock", "08:20"]

    private func launched() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = PerfUITests.arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 30))
        // The first sync fills the timeline.
        XCTAssertTrue(TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 30))
        return app
    }

    private var options: XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        return options
    }

    /// Cold launch until the process is responsive (XCTest's launch metric).
    func testColdLaunch() {
        let app = XCUIApplication()
        app.launchArguments = PerfUITests.arguments
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
            app.terminate()
        }
    }

    /// Launch until Today shows its blocks: what he waits for.
    func testLaunchToTimeline() {
        let app = XCUIApplication()
        app.launchArguments = PerfUITests.arguments
        let options = self.options
        options.invocationOptions = [.manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            app.launch()
            _ = TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 30)
            stopMeasuring()
            app.terminate()
        }
    }

    /// The everyday launch: the store already holds the day, so his blocks come from the phone
    /// itself. The two tests above wipe the store first, which happens once in the app's life.
    func testWarmLaunchToTimeline() {
        launched().terminate()
        let app = XCUIApplication()
        app.launchArguments = PerfUITests.arguments.filter { $0 != "-resetState" }
        let options = self.options
        options.iterationCount = 10
        options.invocationOptions = [.manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            app.launch()
            _ = TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 30)
            stopMeasuring()
            app.terminate()
        }
    }

    /// Scrolling Today up and down quickly.
    func testTodayScroll() {
        let app = launched()
        let scroll = app.scrollViews.firstMatch
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTClockMetric()], options: options) {
            scroll.swipeUp(velocity: .fast)
            scroll.swipeDown(velocity: .fast)
        }
    }

    /// Today to Money and back, until each tab reads as selected and Today is tappable again.
    func testTabSwitch() {
        let app = launched()
        let money = app.buttons["tab.money"]
        let today = app.buttons["tab.today"]
        let title = app.staticTexts["screen.today"]
        measure(metrics: [XCTClockMetric()], options: options) {
            money.tap()
            _ = money.wait(for: \.isSelected, toEqual: true, timeout: 10)
            today.tap()
            _ = today.wait(for: \.isSelected, toEqual: true, timeout: 10)
            _ = title.wait(for: \.isHittable, toEqual: true, timeout: 10)
        }
    }

    /// Open the timer from the current block and close it again.
    func testTimerOpenClose() {
        let app = launched()
        let open = PerfUITests.timerButton(in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        let screen = app.descendants(matching: .any)["timer.screen"]
        let close = app.buttons["timer.close"]
        measure(metrics: [XCTClockMetric()], options: options) {
            open.tap()
            _ = screen.waitForExistence(timeout: 10)
            close.tap()
            // Until it has faded out it still takes the next tap.
            _ = screen.wait(for: \.exists, toEqual: false, timeout: 10)
            _ = open.wait(for: \.isHittable, toEqual: true, timeout: 10)
        }
    }

    /// The current block's Open timer, or the Now card's Start (which becomes Open timer once the
    /// block is started). The query is read again at each use, so the same element follows.
    static func timerButton(in app: XCUIApplication) -> XCUIElement {
        // The Now card's own button first (the current block), else any block's.
        let predicate = NSPredicate(format: "identifier BEGINSWITH 'block.' AND (identifier ENDSWITH '.timer' OR identifier ENDSWITH '.start')")
        let onCard = app.otherElements["now.card"].buttons.matching(predicate).firstMatch
        return onCard.waitForExistence(timeout: 5) ? onCard : app.buttons.matching(predicate).firstMatch
    }

    /// Replan from the current block until Today shows the result (the fixture server's answer
    /// arrives with the next sync). On a redesigned Today this is the replan sheet's confirm.
    func testReplanSubmit() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "16:10"]
        app.launch()
        XCTAssertTrue(TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 30))
        let options = self.options
        options.iterationCount = 3
        options.invocationOptions = [.manuallyStop]
        measure(metrics: [XCTClockMetric()], options: options) {
            PerfUITests.replanOnce(in: app)
            stopMeasuring()
        }
    }

    /// One replan, whichever UI is there: the sheet (replan.confirm) or the old one-tap button.
    static func replanOnce(in app: XCUIApplication) {
        let entry = app.buttons["today.replan"]
        if entry.waitForExistence(timeout: 3) {
            TodayUITests.scrollTo(entry, in: app)
            entry.tap()
            let confirm = app.buttons["replan.confirm"]
            _ = confirm.waitForExistence(timeout: 10)
            confirm.tap()
            _ = confirm.wait(for: \.exists, toEqual: false, timeout: 15)
            _ = app.staticTexts["today.replanned"].waitForExistence(timeout: 15)
            return
        }
        let replan = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH '.replan'")).firstMatch
        guard replan.waitForExistence(timeout: 10) else { return }
        let rowId = String(replan.identifier.dropLast(".replan".count))
        let row = app.buttons[rowId]
        TodayUITests.scrollTo(replan, in: app)
        replan.tap()
        // The fixture replaces the plan: the old block row goes away once the sync brings it.
        _ = row.wait(for: \.exists, toEqual: false, timeout: 20)
    }
}
