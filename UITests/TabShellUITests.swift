import XCTest

/// The tab shell: Gym, Today, Goals and Money each show their screen; + opens the capture sheet.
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
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == 'shown' AND isHittable == true"), object: plus)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 15), .completed)
        plus.tap()
        let opened = app.staticTexts["screen.capture"].waitForExistence(timeout: 15)
        if !opened {
            // What the screen holds when the sheet did not come up ("screen missing" is what the CI
            // summary greps for).
            // The tail of the tree first: sheets and overlays sit last, and the CI log keeps 100 lines.
            let tree = app.debugDescription.split(separator: "\n").filter { !$0.contains("StaticText") }
            let plusState = plus.exists ? (plus.value as? String ?? "unknown") : "absent"
            print("screen missing: capture after a scroll; plus \(plusState), frame \(plus.frame), hittable \(plus.isHittable), windows \(app.windows.count)\n\(tree.suffix(90).joined(separator: "\n"))")
        }
        XCTAssertTrue(opened)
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

        app.buttons["tab.goals"].tap()
        XCTAssertTrue(app.staticTexts["screen.goals"].waitForExistence(timeout: 5))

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
