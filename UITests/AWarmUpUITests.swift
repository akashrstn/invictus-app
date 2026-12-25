import XCTest

/// Runs before the others on every Mac (scripts/ui-shards.py). For its first minutes a fresh simulator
/// is busy with itself: a touch took 11 to 13 s and the keyboard up to 33 s (24 and 25 Dec), and a tap
/// that long is not a tap to the app. So this types into the + sheet until it is quick twice in a row.
/// It checks nothing about the app, and never fails.
final class AWarmUpUITests: XCTestCase {
    func testFirstTouch() {
        continueAfterFailure = true
        let mayFail = XCTExpectedFailure.Options()
        mayFail.isStrict = false
        XCTExpectFailure("a cold simulator", options: mayFail)

        let end = Date().addingTimeInterval(300)
        var quick = 0
        while quick < 2 && Date() < end {
            let app = XCUIApplication()
            app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
            app.launch()
            app.swipeUp()
            app.swipeDown()
            app.buttons["plus"].tap()
            let row = app.buttons["plus.task"]
            guard row.waitForExistence(timeout: 20) else { quick = 0; continue }
            row.tap()
            let text = app.textViews["capture.text"]
            guard text.waitForExistence(timeout: 20) else { quick = 0; continue }
            let start = Date()
            text.tap()
            text.typeText("a")
            let seconds = Date().timeIntervalSince(start)
            print("warm-up: the keyboard took \(Int(seconds.rounded())) s")
            quick = seconds < 6 ? quick + 1 : 0
        }
    }
}
