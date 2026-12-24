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
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == 'shown' AND isHittable == true"), object: plus)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 15), .completed)
        TodayUITests.openAdd("thought", in: app)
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

        app.buttons["tab.money"].tap()
        XCTAssertTrue(app.staticTexts["screen.money"].waitForExistence(timeout: 5))

        today.tap()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 5))

        TodayUITests.openAdd("thought", in: app)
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
        TodayUITests.openAdd("thought", in: app)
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
        // Sooner than it would go by itself: the press did it.
        XCTAssertTrue(toast.waitForNonExistence(timeout: 2.5), "Undo did nothing")
    }

    /// The + is over the "Plan tomorrow" row at noon. A tap on it opens the menu, never the row
    /// (24 Dec: now and then the row took it, just after the app opened).
    func testATapOnThePlusNeverReachesWhatIsUnderIt() {
        continueAfterFailure = true
        for round in 1...6 {
            let app = XCUIApplication()
            app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "12:00"]
            app.launch()
            let plus = app.buttons["plus"]
            XCTAssertTrue(plus.waitForExistence(timeout: 30))
            let row = app.buttons["today.night"]
            let places = "+ \(plus.frame), row \(row.exists ? "\(row.frame)" : "none")"
            plus.tap()
            if !app.buttons["plus.eat"].waitForExistence(timeout: 20) {
                let night = app.staticTexts["screen.night"].exists
                let state = plus.exists ? "\(plus.label), \(plus.value as? String ?? "")" : "not there"
                TodayUITests.picture("plus-round-\(round)")
                XCTFail("round \(round): no menu; Plan tomorrow open: \(night); the + says: \(state); before: \(places)")
            } else {
                XCTAssertFalse(app.staticTexts["screen.night"].exists, "round \(round): the menu and Plan tomorrow both opened")
            }
            app.terminate()
        }
    }

    /// Swiped away before Save, the words are there when the sheet opens again.
    func testTypedTextIsThereWhenTheSheetOpensAgain() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()
        XCTAssertTrue(app.buttons["plus"].waitForExistence(timeout: 20))
        TodayUITests.openAdd("task", in: app)
        let text = app.textViews["capture.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Post the parcel")
        // A slow simulator may only bring the sheet down to half height at first.
        let header = app.staticTexts["screen.capture"]
        for _ in 0..<6 where header.exists {
            header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(text.waitForNonExistence(timeout: 10))

        TodayUITests.openAdd("thought", in: app)
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "Post the parcel")
        app.buttons["capture.save"].tap()
        XCTAssertTrue(text.waitForNonExistence(timeout: 10))
        TodayUITests.openAdd("thought", in: app)
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["capture.save"].isEnabled, "saved text does not come back")
    }
}
