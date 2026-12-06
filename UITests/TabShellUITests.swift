import XCTest

/// The tab shell: Gym, Today and Money each show their screen; + opens the capture sheet.
final class TabShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The + slides away while Today scrolls down, and is back and usable once scrolling stops.
    func testPlusIsBackAfterAScroll() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        app.swipeUp()
        let plus = app.buttons["plus"]
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: plus)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 15), .completed)
        // Hittable comes true as soon as the + starts sliding back in; on a busy runner the slide
        // can still be under way, and a tap aimed at a moving button lands beside it. Wait until
        // it has stopped moving (same frame twice, half a second apart) before tapping.
        var last = plus.frame
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.5)
            let now = plus.frame
            if now == last { break }
            last = now
        }
        plus.tap()
        XCTAssertTrue(app.staticTexts["screen.capture"].waitForExistence(timeout: 15))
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
        XCTAssertTrue(app.buttons["capture.kind.thought"].exists)
        XCTAssertFalse(app.buttons["capture.save"].isEnabled, "Save waits for some text")
    }

    /// N6: a thought typed in the + sheet is saved, sorted by the server, and Undo is offered.
    func testPlusSavesAThoughtAndOffersUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        let plus = app.buttons["plus"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        plus.tap()
        let text = app.textViews["capture.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Try the new bus route")
        let save = app.buttons["capture.save"]
        XCTAssertTrue(save.isEnabled)
        save.tap()

        let toast = app.descendants(matching: .any)["capture.toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 20))
        let undo = app.buttons["capture.toast.action"]
        XCTAssertTrue(undo.exists)
        undo.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: toast)
        waitForExpectations(timeout: 10)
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
