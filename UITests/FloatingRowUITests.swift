import XCTest

/// The floating row (the tabs and the +) is over the page, and at 11:00 "Plan tomorrow" lies right
/// under it. A tap on the row must never reach the page. It did now and then (24 Dec), on some
/// starts of the app and not others, so this starts it many times.
final class FloatingRowUITests: XCTestCase {
    func testTapsStayOnTheRow() { tapTheRow(rounds: 6) }
    func testManyA() { tapTheRow(rounds: 15) }
    func testManyB() { tapTheRow(rounds: 15) }
    func testManyC() { tapTheRow(rounds: 15) }

    /// Where does a tap on the + have to land? The middle, then just inside each corner of its square.
    func testPoints() {
        continueAfterFailure = true
        var seen: [String] = []
        let corners = [CGVector(dx: 0.06, dy: 0.06), CGVector(dx: 0.94, dy: 0.06), CGVector(dx: 0.06, dy: 0.85), CGVector(dx: 0.94, dy: 0.85)]
        for (round, at) in (Array(repeating: CGVector(dx: 0.5, dy: 0.5), count: 12) + corners).enumerated() {
            let app = XCUIApplication()
            app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
            app.launch()
            let plus = app.buttons["plus"]
            guard plus.waitForExistence(timeout: 30), app.buttons["today.night"].waitForExistence(timeout: 20) else { continue }
            let hittable = plus.isHittable
            plus.coordinate(withNormalizedOffset: at).tap()
            let menu = app.buttons["plus.task"].waitForExistence(timeout: 10)
            seen.append("\(round) at \(at.dx),\(at.dy) hittable \(hittable): " + (menu ? "menu" : what("+", round, in: app)))
            app.terminate()
        }
        XCTAssertEqual(seen, [])
    }

    private func tapTheRow(rounds: Int) {
        continueAfterFailure = true
        var missed: [String] = []
        for round in 1...rounds {
            let app = XCUIApplication()
            app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
            app.launch()
            let plus = app.buttons["plus"]
            guard plus.waitForExistence(timeout: 30), app.buttons["today.night"].waitForExistence(timeout: 20) else {
                XCTFail("round \(round): Today did not open")
                continue
            }
            plus.tap()
            if !app.buttons["plus.task"].waitForExistence(timeout: 10) {
                missed.append(what("+", round, in: app))
                // Does the same start of the app miss again?
                if app.buttons["night.close"].exists {
                    app.buttons["night.close"].tap()
                    _ = app.staticTexts["screen.night"].waitForNonExistence(timeout: 10)
                    plus.tap()
                    if !app.buttons["plus.task"].waitForExistence(timeout: 10) { missed.append(what("+ again", round, in: app)) }
                }
            } else {
                plus.tap()
                _ = app.buttons["plus.task"].waitForNonExistence(timeout: 10)
                app.buttons["tab.money"].tap()
                if !app.staticTexts["money.total"].waitForExistence(timeout: 15) { missed.append(what("Money", round, in: app)) }
            }
            app.terminate()
        }
        XCTAssertEqual(missed, [], "taps that missed the row, out of \(rounds) starts")
    }

    private func what(_ tap: String, _ round: Int, in app: XCUIApplication) -> String {
        "round \(round): \(tap) \(app.staticTexts["screen.night"].exists ? "opened Plan tomorrow" : "did nothing")"
    }
}
