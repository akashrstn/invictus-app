import XCTest

/// The focus timer from the block on now (Module A at 08:20): Start shows it (the tab bar hides, the + stays),
/// +25 min adds 25 minutes, Done closes it and the block shows done on Today.
final class FocusTimerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testStartExtendAndDone() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "08:20"]
        app.launch()

        // The big card has Start: "block.<id>.start".
        let start = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'block.' AND identifier ENDSWITH '.start'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        let blockId = String(start.identifier.dropFirst("block.".count).dropLast(".start".count))
        // The block on now is on the card alone, not in the list as well.
        if app.buttons["block." + blockId].exists {
            print("screen missing: \(blockId) is on the card and in the list\n\(app.debugDescription)")
        }
        XCTAssertFalse(app.buttons["block." + blockId].exists)
        TodayUITests.scrollTo(start, in: app)
        start.tap()

        let screen = app.descendants(matching: .any)["timer.screen"]
        if !screen.waitForExistence(timeout: 10) {
            print("timer screen missing; start hittable: \(start.isHittable)\n\(app.debugDescription)")
            XCTFail("the timer screen did not open")
            return
        }
        XCTAssertTrue(app.buttons["plus"].exists)
        // The tab bar hides (faded out and not tappable); the + stays.
        let gone = NSPredicate(format: "exists == false")
        let tab = app.buttons["tab.today"]
        expectation(for: NSPredicate(format: "exists == false OR hittable == false"), evaluatedWith: tab)
        waitForExpectations(timeout: 20)

        // The clock reads its whole minutes left as its value.
        let remaining = app.descendants(matching: .any)["timer.clock"]
        XCTAssertTrue(remaining.exists)
        let before = Int(remaining.value as? String ?? "") ?? -1
        XCTAssertGreaterThan(before, 0)

        app.buttons["timer.plus25"].tap()
        // 25 more minutes (24 if a minute ticked over in between).
        var after = before
        for _ in 0..<10 {
            after = Int(remaining.value as? String ?? "") ?? 0
            if after >= before + 24 { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertGreaterThanOrEqual(after, before + 24)

        app.buttons["timer.done"].tap()
        expectation(for: gone, evaluatedWith: screen)
        waitForExpectations(timeout: 20)

        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 20))
        let row = app.buttons["block." + blockId]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        expectation(for: NSPredicate(format: "value == 'done'"), evaluatedWith: row)
        waitForExpectations(timeout: 20)
    }
}
