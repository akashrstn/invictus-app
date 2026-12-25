import XCTest

/// What he can do to a block on Today: Done with the server gone, and the touches (swipe either
/// way, hold and drag, tap a free slot).
final class BlockActionsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// `-fixtureOffline` lets the first sync through, then the fixture server stops answering. Done
    /// shows the block done at once, from the queue. At 07:45 the block with Done is the next one,
    /// which is on the big card and in the list (the one on now would be on the card alone).
    func testDoneOfflineShowsTheBlockDone() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureOffline", "-fixtureClock", "07:45"]
        app.launch()

        // The next block's card has Done: "block.<id>.done".
        let done = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'block.' AND identifier ENDSWITH '.done'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        let identifier = done.identifier
        let blockId = String(identifier.dropFirst("block.".count).dropLast(".done".count))
        let row = app.buttons["block." + blockId]
        XCTAssertTrue(row.exists)
        XCTAssertNotEqual(row.value as? String, "done")

        TodayUITests.scrollTo(done, in: app)
        done.tap()

        let shownDone = NSPredicate(format: "value == 'done'")
        expectation(for: shownDone, evaluatedWith: row)
        waitForExpectations(timeout: 20)
        // Really offline: the Done waits on the phone.
        let status = app.descendants(matching: .any)["today.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        waitFor("label BEGINSWITH 'Offline. 1 change'", status)
    }

    /// The gym block (17:00 to 18:00, free time from 15:45 before it), one touch after another in
    /// one launch: each is undone, so the next starts from the same day. The free slot's label is
    /// how the test reads the block's start, as its times are not read out on their own.
    func testSwipeHoldAndFill() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-fixturePlannerTasks", "-resetState", "-fixtureClock", "07:45"]
        app.launch()

        let gym = TodayUITests.blockRows(in: app)
            .matching(NSPredicate(format: "label == 'Gym: upper body'")).firstMatch
        XCTAssertTrue(gym.waitForExistence(timeout: 30))
        let slot = app.buttons["today.free.15:45"]
        let untouched = "Free from 15:45 to 17:00"
        XCTAssertTrue(slot.waitForExistence(timeout: 20))
        XCTAssertEqual(slot.label, untouched)
        TodayUITests.scrollTo(gym, in: app)

        // Right: the reschedule sheet; "Next free time" moves it, Undo puts it back.
        swipe(gym, from: 0.2, to: 0.8)
        XCTAssertTrue(app.staticTexts["screen.reschedule"].waitForExistence(timeout: 20))
        let next = app.buttons["reschedule.next"]
        XCTAssertTrue(next.isEnabled)
        next.tap()
        expectToast("Gym: upper body moved to 17:05.", in: app)
        waitFor("exists == true AND label == 'Free from 15:45 to 17:05'", slot)
        undo(in: app)
        waitFor("exists == true AND label == '\(untouched)'", slot)

        // The ruler: pulled left, a later time (11 points for 5 minutes; it opens on 17:05). Laundry
        // at 18:30 leaves room up to 17:30.
        TodayUITests.scrollTo(gym, in: app)
        swipe(gym, from: 0.2, to: 0.8)
        XCTAssertTrue(app.staticTexts["screen.reschedule"].waitForExistence(timeout: 20))
        let ruler = app.descendants(matching: .any)["reschedule.picker"].firstMatch
        XCTAssertTrue(ruler.waitForExistence(timeout: 20))
        // The sheet is still coming up when its parts first exist.
        Thread.sleep(forTimeInterval: 1.0)
        let grip = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4))
        grip.press(forDuration: 0.05, thenDragTo: grip.withOffset(CGVector(dx: -44, dy: 0)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        let moveTo = app.buttons["reschedule.move"]
        waitFor("exists == true AND label BEGINSWITH 'Move to ' AND label != 'Move to 17:05'", moveTo)
        // Let the ruler come to rest before its time is read.
        Thread.sleep(forTimeInterval: 1.0)
        let time = String(moveTo.label.suffix(5))
        XCTAssertGreaterThan(time, "17:05")
        moveTo.tap()
        expectToast("Gym: upper body moved to \(time).", in: app)
        waitFor("exists == true AND label == 'Free from 15:45 to \(time)'", slot)
        undo(in: app)
        waitFor("exists == true AND label == '\(untouched)'", slot)

        // Left: off the day; Undo brings it back.
        TodayUITests.scrollTo(gym, in: app)
        swipe(gym, from: 0.8, to: 0.2)
        expectToast("Gym: upper body is off the day.", in: app)
        waitFor("exists == false", gym)
        undo(in: app)
        XCTAssertTrue(gym.waitForExistence(timeout: 20))
        waitFor("exists == true AND label == '\(untouched)'", slot)

        // Held and dragged up into the free slot above it: an earlier time.
        TodayUITests.scrollTo(gym, in: app)
        let held = gym.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        held.press(forDuration: 1.0, thenDragTo: held.withOffset(CGVector(dx: 0, dy: -40)),
                   withVelocity: .slow, thenHoldForDuration: 0.5)
        if !app.staticTexts["undo.toast"].waitForExistence(timeout: 10) {
            print("screen missing: the drag did nothing; card at \(gym.frame), slot \(slot.label)\n\(app.debugDescription)")
        }
        expectToast("Gym: upper body moved to 1", in: app)
        XCTAssertLessThan(String(app.staticTexts["undo.toast"].label.suffix(6)), "17:00.", "dragged up is earlier")
        waitFor("exists == false OR label != '\(untouched)'", slot)
        undo(in: app)
        waitFor("exists == true AND label == '\(untouched)'", slot)

        // The free slot: something new goes in where it starts, 30 minutes long.
        TodayUITests.scrollTo(slot, in: app)
        slot.tap()
        XCTAssertTrue(app.staticTexts["screen.fill"].waitForExistence(timeout: 20))
        let text = app.textFields["fill.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        text.tap()
        text.typeText("Water the plants")
        let add = app.buttons["fill.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        add.tap()
        let placed = TodayUITests.blockRows(in: app)
            .matching(NSPredicate(format: "label == 'Water the plants'")).firstMatch
        XCTAssertTrue(placed.waitForExistence(timeout: 20))
        let rest = app.buttons["today.free.16:15"]
        XCTAssertTrue(rest.waitForExistence(timeout: 20))
        XCTAssertEqual(rest.label, "Free from 16:15 to 17:00")

        // What is left of it takes a to-do from the list.
        TodayUITests.scrollTo(rest, in: app)
        rest.tap()
        XCTAssertTrue(app.staticTexts["screen.fill"].waitForExistence(timeout: 20))
        let book = app.buttons["fill.task.planner-book"]
        XCTAssertTrue(book.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(book, in: app, above: 300)
        book.tap()
        let placedBook = TodayUITests.blockRows(in: app)
            .matching(NSPredicate(format: "label == 'Return the library book'")).firstMatch
        XCTAssertTrue(placedBook.waitForExistence(timeout: 20))
        waitFor("exists == false", app.staticTexts["screen.fill"])

        // To tomorrow: off today, and on the day that Plan tomorrow shows.
        TodayUITests.scrollTo(gym, in: app)
        swipe(gym, from: 0.2, to: 0.8)
        let tomorrow = app.buttons["reschedule.tomorrow"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 20))
        tomorrow.tap()
        waitFor("exists == true AND label CONTAINS[c] 'moved to '", app.staticTexts["undo.toast"])
        waitFor("exists == false", gym)
        waitFor("exists == false", app.staticTexts["screen.reschedule"])
        let moon = app.buttons["today.moon"]
        TodayUITests.scrollTo(moon, in: app)
        moon.tap()
        XCTAssertTrue(app.staticTexts["screen.night"].waitForExistence(timeout: 20))
        let carried = app.descendants(matching: .any)["night.day"].firstMatch.descendants(matching: .button)
            .matching(NSPredicate(format: "label == 'Gym: upper body'")).firstMatch
        XCTAssertTrue(carried.waitForExistence(timeout: 20), "the gym is not on tomorrow")
        app.buttons["night.close"].tap()
        waitFor("exists == false", app.staticTexts["screen.night"])
    }

    /// Across a card, between two shares of its width. Pressed for less than the hold needs.
    private func swipe(_ card: XCUIElement, from: CGFloat, to: CGFloat) {
        card.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: card.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)))
    }

    private func expectToast(_ start: String, in app: XCUIApplication, line: UInt = #line) {
        let toast = app.staticTexts["undo.toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 20), line: line)
        XCTAssertTrue(toast.label.hasPrefix(start), toast.label, line: line)
    }

    private func undo(in app: XCUIApplication) {
        app.buttons["undo.toast.action"].tap()
        waitFor("exists == false", app.staticTexts["undo.toast"])
    }

    private func waitFor(_ format: String, _ element: XCUIElement, line: UInt = #line) {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: 20), .completed, format, line: line)
    }
}
