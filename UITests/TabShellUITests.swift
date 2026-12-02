import XCTest

/// The tab shell: Gym, Today and Money each show their screen; + opens the capture sheet.
final class TabShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testTabsAndPlus() {
        let app = XCUIApplication()
        // Fixture mode is paired at launch.
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        let today = app.buttons["tab.today"]
        XCTAssertTrue(today.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 5))

        app.buttons["tab.gym"].tap()
        XCTAssertTrue(app.staticTexts["screen.gym"].waitForExistence(timeout: 5))

        app.buttons["tab.money"].tap()
        XCTAssertTrue(app.staticTexts["screen.money"].waitForExistence(timeout: 5))

        today.tap()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 5))

        app.buttons["plus"].tap()
        XCTAssertTrue(app.staticTexts["screen.capture"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Capture comes in a later update"].exists)
        XCTAssertFalse(app.buttons["capture.thought"].isEnabled)
    }

    func testGearOpensSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        let gear = app.buttons["gear"]
        XCTAssertTrue(gear.waitForExistence(timeout: 20))
        gear.tap()
        XCTAssertTrue(app.staticTexts["screen.settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["settings.version"].exists)
    }
}
