import XCTest

/// A screenshot tour of every main screen on the fixture day, for design reviews: Today (top and
/// scrolled), the Steps sheet, search, Goals, Gym and an exercise, Money and Accounts, the + sheet,
/// "What should I eat", the night screen and the Sunday week screen. Best effort: a missing screen
/// is skipped, never failed. Skipped unless PERF=1, like EvidenceUITests.
final class TourUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PERF"] == "1", "PERF=1 takes the tour screenshots")
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.2)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let directory = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("tour", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent(name + ".png"))
    }

    private func launch(_ scheme: String, clock: String = "08:20", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", clock, "-scheme", scheme] + extra
        app.launch()
        _ = app.staticTexts["screen.today"].waitForExistence(timeout: 30)
        _ = TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 20)
        return app
    }

    @discardableResult
    private func press(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        guard element.waitForExistence(timeout: timeout) else { return false }
        if element.isHittable { element.tap() } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        return true
    }

    private func any(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// The tabs and their inner pages, dark and light.
    func testTabs() {
        for scheme in ["dark", "light"] {
            let app = launch(scheme)
            shot("01-today-top-\(scheme)")
            app.swipeUp()
            shot("02-today-scrolled-\(scheme)")
            app.swipeUp()
            shot("03-today-scrolled-more-\(scheme)")

            if press(app.buttons["tab.goals"]) {
                _ = any("goals.row.today.0", in: app).waitForExistence(timeout: 15)
                shot("10-goals-\(scheme)")
                app.swipeUp()
                shot("11-goals-scrolled-\(scheme)")
            }
            if press(app.buttons["tab.gym"]) {
                _ = app.staticTexts["screen.gym"].waitForExistence(timeout: 10)
                shot("20-gym-\(scheme)")
                if press(app.buttons["gym.next.start"], timeout: 5) {
                    _ = app.staticTexts["screen.gym.exercise"].waitForExistence(timeout: 5)
                    shot("21-gym-exercise-\(scheme)")
                    press(app.buttons["gym.back"], timeout: 3)
                }
            }
            if press(app.buttons["tab.money"]) {
                _ = app.staticTexts["money.total"].waitForExistence(timeout: 10)
                shot("30-money-\(scheme)")
                app.swipeUp()
                shot("31-money-scrolled-\(scheme)")
                if press(app.buttons["money.accounts"], timeout: 5) {
                    _ = app.staticTexts["screen.money.accounts"].waitForExistence(timeout: 5)
                    shot("32-money-accounts-\(scheme)")
                    press(app.buttons["money.back"], timeout: 3)
                }
            }
            press(app.buttons["tab.today"])
            if press(app.buttons["plus"]) {
                _ = app.staticTexts["screen.capture"].waitForExistence(timeout: 5)
                shot("40-capture-\(scheme)")
                if press(app.buttons["capture.whattoeat"], timeout: 5) {
                    _ = app.staticTexts["screen.whattoeat"].waitForExistence(timeout: 10)
                    shot("41-what-to-eat-\(scheme)")
                }
            }
            app.terminate()
        }
    }

    /// The Steps sheet on a routine block, search results and the night screen (dark).
    func testSheets() {
        let scheme = "dark"
        var app = launch(scheme, clock: "12:00")
        let routine = TodayUITests.blockRows(in: app)
            .matching(NSPredicate(format: "label == 'Laundry and tidy up'")).firstMatch
        if routine.waitForExistence(timeout: 15) {
            let id = routine.identifier
            TodayUITests.scrollTo(routine, in: app)
            routine.tap()
            shot("04-today-block-open-\(scheme)")
            let steps = app.buttons[id + ".steps"]
            if steps.waitForExistence(timeout: 5) {
                TodayUITests.scrollTo(steps, in: app)
                steps.tap()
                _ = app.staticTexts["screen.routine"].waitForExistence(timeout: 5)
                shot("50-steps-sheet-\(scheme)")
            }
        }
        app.terminate()

        app = launch(scheme)
        let field = SearchUITests.openSearch(in: app)
        if field.exists {
            field.tap()
            field.typeText("heat pump\n")
            _ = app.staticTexts["search.captures"].waitForExistence(timeout: 10)
            shot("60-search-\(scheme)")
        }
        app.terminate()

        app = launch(scheme, clock: "21:00")
        if press(app.buttons["today.night"], timeout: 10) {
            _ = app.staticTexts["screen.night"].waitForExistence(timeout: 10)
            shot("70-night-\(scheme)")
        }
        app.terminate()
    }

    /// The Sunday week screen (lock forced to Sunday 22:30), dark and light.
    func testWeek() {
        let inputs = "{\"plan_for_target_day\":false,\"skip_logged\":false," +
            "\"timer_or_gym_running\":false,\"sunday\":true,\"week_done\":false,\"plan_for_today\":true}"
        for scheme in ["dark", "light"] {
            let app = XCUIApplication()
            app.launchArguments = ["-fixtureServer", "-resetState", "-scheme", scheme, "-nightLock", "on",
                                   "-lockClock", "22:30", "-lockInputs", inputs]
            app.launch()
            _ = any("screen.week", in: app).waitForExistence(timeout: 30)
            shot("80-week-\(scheme)")
            app.terminate()
        }
    }
}
