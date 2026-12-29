import XCTest

/// The focus timer from the block on now (Module A at 08:20): Start shows it (the tab bar hides, the + stays),
/// +25 min adds 25 minutes, the dial adds more, Done closes it and the block shows done on Today. And
/// the question that comes when a block is ended late.
final class FocusTimerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testStartExtendAndDone() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "08:20", "-timerScene", "dial"]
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

        // The dial: a quarter turn on from the top, about 15 minutes more. Its middle does not turn.
        remaining.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))
            .press(forDuration: 0.1, thenDragTo: remaining.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        var turned = after
        for _ in 0..<15 {
            turned = Int(remaining.value as? String ?? "") ?? 0
            if turned >= after + 8 { break }
            Thread.sleep(forTimeInterval: 1.0)
        }
        XCTAssertGreaterThanOrEqual(turned, after + 8, "the dial gave no more time")

        // Closed, it runs on; the card opens it again with the time it had.
        app.buttons["timer.close"].tap()
        XCTAssertTrue(screen.waitForNonExistence(timeout: 20))
        let reopen = app.buttons["block." + blockId + ".timer"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(reopen, in: app)
        reopen.tap()
        XCTAssertTrue(screen.waitForExistence(timeout: 20))
        XCTAssertGreaterThan(Int(remaining.value as? String ?? "") ?? 0, before + 24)

        app.buttons["timer.done"].tap()
        expectation(for: gone, evaluatedWith: screen)
        waitForExpectations(timeout: 20)

        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 20))
        let row = app.buttons["block." + blockId]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        expectation(for: NSPredicate(format: "value == 'done'"), evaluatedWith: row)
        waitForExpectations(timeout: 20)

        // Not needed, from the timer's menu: lunch leaves the day.
        let lunch = startTimer(on: "Rice and beans", in: app)
        app.buttons["timer.more"].tap()
        let notNeeded = app.buttons["Not Needed"].firstMatch
        XCTAssertTrue(notNeeded.waitForExistence(timeout: 20))
        notNeeded.tap()
        XCTAssertTrue(screen.waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.buttons[lunch].waitForNonExistence(timeout: 20), "lunch is still on the day")
    }

    /// The moving picture in place of the dial: the time left is read out, +25 adds, and its menu changes
    /// it to the dial and back.
    func testMovingPicture() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "15:16"]
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        _ = startTimer(on: "Rice and beans", in: app)

        let clock = app.descendants(matching: .any)["timer.clock"]
        XCTAssertTrue(clock.waitForExistence(timeout: 20))
        let before = Int(clock.value as? String ?? "") ?? -1
        XCTAssertGreaterThan(before, 0)
        app.buttons["timer.plus25"].tap()
        let more = NSPredicate { _, _ in (Int(clock.value as? String ?? "") ?? 0) >= before + 24 }
        expectation(for: more, evaluatedWith: clock)
        waitForExpectations(timeout: 20)

        app.buttons["timer.more"].tap()
        let look = app.buttons["Timer Look"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 20))
        look.tap()
        let dial = app.buttons["Dial"].firstMatch
        XCTAssertTrue(dial.waitForExistence(timeout: 20))
        dial.tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer.clock"].waitForExistence(timeout: 20))
        app.buttons["timer.close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer.screen"].waitForNonExistence(timeout: 20))
    }

    /// Lunch (15:15 to 15:45) ended at 17:10, into the gym at 17:00: pushing everything back moves the
    /// gym, the laundry and the free evening.
    func testRanOverPushesTheRestBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "17:10"]
        app.launch()

        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        let afterTheEvening = app.buttons["today.free.21:30"]
        XCTAssertTrue(afterTheEvening.waitForExistence(timeout: 20))
        _ = startTimer(on: "Rice and beans", in: app)
        app.buttons["timer.done"].tap()

        let sheet = app.staticTexts["screen.ranOver"]
        if !sheet.waitForExistence(timeout: 20) {
            TodayUITests.report("nothing asked about the overrun", in: app)
            XCTFail("nothing asked about the overrun")
        }
        app.buttons["ranOver.everything"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 20))
        let moved = NSPredicate(format: "exists == true AND label == '3 Blocks Moved'")
        expectation(for: moved, evaluatedWith: app.staticTexts["undo.toast"])
        waitForExpectations(timeout: 20)
        XCTAssertTrue(afterTheEvening.waitForNonExistence(timeout: 20), "the free evening still ends at 21:30")
    }

    /// Opens a block in the list, if it is shut, and starts its timer. Answers with the row's id.
    private func startTimer(on title: String, in app: XCUIApplication) -> String {
        let row = TodayUITests.blockRows(in: app).matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        let id = row.identifier
        TodayUITests.scrollTo(row, in: app)
        let start = app.buttons[id + ".start"]
        if !start.waitForExistence(timeout: 3) { row.tap() }
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(start, in: app)
        start.tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer.screen"].waitForExistence(timeout: 20))
        return id
    }
}
