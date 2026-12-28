import XCTest

/// "Free the rest of today" at 08:20, on a study block, with a shift, the gym and a free evening to come.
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

    /// The study block he is on comes off while the gym and the evening stay. One tap starts something from
    /// his interests; once it is done the day is calm again, and the study block can come back.
    func testFreeTheRestAndBringItBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "08:20"]
        app.launch()

        let title = app.staticTexts["now.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        XCTAssertEqual(title.label, "Module A: read chapter 2")

        let button = app.buttons["today.freeRest"]
        TodayUITests.scrollTo(button, in: app)
        button.tap()
        XCTAssertTrue(app.staticTexts["screen.freeRest"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Keep Module A: read chapter 2"].exists, "work comes off by itself")
        XCTAssertTrue(app.buttons["Take Off Gym: upper body"].exists, "hobbies stay")
        XCTAssertTrue(app.buttons["Take Off Free evening"].exists, "free time stays")
        Thread.sleep(forTimeInterval: 1.0)
        FreeRestUITests.slide(in: app)

        XCTAssertTrue(app.staticTexts["rest.title"].waitForExistence(timeout: 20))
        let seen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.staticTexts["rest.title"])
        XCTAssertEqual(XCTWaiter.wait(for: [seen], timeout: 20), .completed, "the page goes up to the card")
        let next = app.staticTexts["rest.next"]
        XCTAssertEqual(next.label, "Next is Shift at Example Cafe at 10:00.")
        waitGone(title)
        XCTAssertFalse(button.exists)

        // Akash paused When You Feel Like It on 28 Dec (FeelLikeItList.isShown): it must not be offered.
        // The steps that started something from it are in this file's history, for when it comes back.
        XCTAssertFalse(app.buttons["feel.start.guitar-02"].exists, "the paused list stays away")

        let back = app.buttons["rest.back"]
        TodayUITests.scrollTo(back, in: app)
        back.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertEqual(title.label, "Module A: read chapter 2")
        XCTAssertTrue(button.exists)
    }
}
