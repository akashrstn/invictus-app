import XCTest

/// Screenshots of the three journeys (start a task, replan a missed block, return to the current
/// task) and the main states, light and dark, written to SNAPSHOT_DIR for the before/after
/// contact sheet. Skipped unless PERF=1, like the performance runs.
final class EvidenceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PERF"] == "1", "PERF=1 takes the evidence screenshots")
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let directory = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("ui", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent(name + ".png"))
    }

    private func launch(clock: String, scheme: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", clock, "-scheme", scheme] + extra
        app.launch()
        _ = TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    /// Journey 1 and 3: Today at 08:20, open the timer for the current block, back to Today.
    func testStartAndReturn() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "08:20", scheme: scheme)
            shot("j1-today-\(scheme)")
            let open = PerfUITests.timerButton(in: app)
            if open.waitForExistence(timeout: 10) {
                open.tap()
                _ = app.descendants(matching: .any)["timer.screen"].waitForExistence(timeout: 10)
                Thread.sleep(forTimeInterval: 1.0)
                shot("j1-timer-\(scheme)")
                app.buttons["timer.close"].tap()
                Thread.sleep(forTimeInterval: 1.0)
                shot("j3-back-\(scheme)")
            }
            app.buttons["you"].tap()
            _ = app.descendants(matching: .any)["goals.row.today.0"].waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 1.0)
            shot("you-\(scheme)")
            app.terminate()
        }
    }

    /// Journey 2: at 16:10 Module A and lunch were missed; replan.
    func testReplanMissed() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "16:10", scheme: scheme)
            shot("j2-missed-\(scheme)")
            let entry = app.buttons["today.replan"]
            if entry.waitForExistence(timeout: 5) {
                TodayUITests.scrollTo(entry, in: app)
                entry.tap()
                _ = app.buttons["replan.confirm"].waitForExistence(timeout: 10)
                Thread.sleep(forTimeInterval: 1.0)
                shot("j2-sheet-\(scheme)")
                app.buttons["replan.confirm"].tap()
                Thread.sleep(forTimeInterval: 3.0)
                shot("j2-after-\(scheme)")
            }
            app.terminate()
        }
    }

    /// Large text (accessibility XXXL), early morning, and the evening.
    func testStates() {
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        for scheme in ["light", "dark"] {
            var app = launch(clock: "08:20", scheme: scheme, extra: big)
            shot("s-axxxl-\(scheme)")
            app.terminate()
            app = launch(clock: "06:30", scheme: scheme)
            shot("s-early-\(scheme)")
            app.terminate()
        }
        let app = launch(clock: "08:20", scheme: "dark", extra: ["-fixtureOffline"])
        Thread.sleep(forTimeInterval: 2)
        shot("s-offline-dark")
        app.terminate()
    }
}
