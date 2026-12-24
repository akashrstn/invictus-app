import XCTest

/// Pairs against the in-process fixture server: an address, the code 12345678, Pair,
/// and the tab shell appears.
final class PairingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testPairsWithTheFixtureServer() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-unpaired"]
        app.launch()

        let address = app.textFields["pair.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 20))
        let pair = app.buttons["pair.button"]
        XCTAssertTrue(pair.exists)
        XCTAssertFalse(pair.isEnabled, "Pair stays dimmed until the code is complete")

        address.tap()
        address.typeText("example.invalid")

        let code = app.textFields["pair.code"]
        XCTAssertTrue(code.exists)
        code.tap()
        code.typeText("12345678")

        // The keyboard goes away by itself after the 8th digit; swipe if it is still in the way.
        if !pair.isHittable { app.swipeDown() }
        XCTAssertTrue(pair.isEnabled)
        pair.tap()

        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 20))
    }
}
