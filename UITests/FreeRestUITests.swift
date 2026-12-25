import XCTest

/// "Free the rest of today" at 16:10, with the gym at 17:00 and a free evening after it.
final class FreeRestUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Slides the knob at the foot of the sheet across.
    static func slide(in app: XCUIApplication) {
        let slide = app.buttons["freeRest.confirm"]
        slide.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 30, dy: 0))
            .press(forDuration: 0.1, thenDragTo: slide.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)))
    }

    private func waitGone(_ element: XCUIElement, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 20), .completed, line: line)
    }

    /// The gym comes off, the daily routine and the evening stay, and the missed meal stops asking;
    /// one button brings the gym back.
    func testFreeTheRestAndBringItBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "16:10"]
        app.launch()

        let title = app.staticTexts["now.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        XCTAssertEqual(title.label, "Gym: upper body")
        XCTAssertTrue(app.buttons["today.replan"].exists, "the meal at 15:15 was missed")

        let button = app.buttons["today.freeRest"]
        TodayUITests.scrollTo(button, in: app)
        button.tap()
        XCTAssertTrue(app.staticTexts["screen.freeRest"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Keep Gym: upper body"].exists, "work comes off by itself")
        XCTAssertTrue(app.buttons["Take Off Free evening"].exists, "free time stays")
        Thread.sleep(forTimeInterval: 1.0)
        FreeRestUITests.slide(in: app)

        XCTAssertTrue(app.staticTexts["rest.title"].waitForExistence(timeout: 20))
        let seen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.staticTexts["rest.title"])
        XCTAssertEqual(XCTWaiter.wait(for: [seen], timeout: 20), .completed, "the page goes up to the card")
        // The laundry is part of a routine he does every day, so it stays.
        XCTAssertEqual(app.staticTexts["rest.next"].label, "Next is Laundry and tidy up at 18:30.")
        waitGone(title)
        waitGone(app.buttons["today.replan"])
        XCTAssertFalse(button.exists)

        let back = app.buttons["rest.back"]
        TodayUITests.scrollTo(back, in: app)
        back.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertEqual(title.label, "Gym: upper body")
        XCTAssertTrue(button.exists)
    }
}
