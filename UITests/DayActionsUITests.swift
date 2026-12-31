import XCTest

/// To-dos with no time on Today, on the fixture: add two without leaving the field, tick one and take it
/// back, open "N More", rename and delete.
final class DayActionsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func tick(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'dayaction.' AND identifier ENDSWITH '.tick' AND label == %@", title
        )).firstMatch
    }

    private func wait(_ format: String, _ element: XCUIElement, timeout: TimeInterval = 20) {
        let met = expectation(for: NSPredicate(format: format), evaluatedWith: element)
        if XCTWaiter().wait(for: [met], timeout: timeout) == .completed { return }
        TodayUITests.report(format, in: XCUIApplication())
        XCTFail("not in \(Int(timeout)) seconds: \(format)")
    }

    /// Holds the row's words, not its circle.
    private func hold(_ row: XCUIElement) {
        words(of: row).press(forDuration: 1.2)
    }

    /// The row is one element, its circle at the left end: a plain `tap()` lands on the words.
    private func press(_ row: XCUIElement) {
        row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 27, dy: 0)).tap()
    }

    private func words(of row: XCUIElement) -> XCUICoordinate {
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    func testAddTickUndoEditAndDelete() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-fixturePlannerTasks", "-fixturePlan", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        // The fixture's library book is due today.
        let book = tick("Return the library book", in: app)
        XCTAssertTrue(book.waitForExistence(timeout: 20))
        XCTAssertEqual(book.value as? String, "Not Done")
        XCTAssertFalse(app.buttons["dayactions.more"].exists)

        let addLine = app.buttons["dayactions.add"]
        TodayUITests.scrollTo(addLine, in: app)
        addLine.tap()
        let field = app.textFields["dayactions.add.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        wait("hasKeyboardFocus == true", field)
        app.typeText("Call Sam\n")
        XCTAssertTrue(tick("Call Sam", in: app).waitForExistence(timeout: 20))
        // The field stays, empty, for the next one.
        wait("hasKeyboardFocus == true", field)
        Thread.sleep(forTimeInterval: 1.0)
        app.typeText("Post a parcel")
        let save = app.buttons["dayactions.add.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        XCTAssertTrue(save.isHittable, "Add sits above the keyboard")
        save.tap()
        XCTAssertTrue(tick("Post a parcel", in: app).waitForExistence(timeout: 20), "one just added shows, past the first two")
        TodayUITests.picture("day-actions-adding")
        app.buttons["dayactions.add.cancel"].tap()
        wait("exists == false", field)

        // Two and the rest.
        let more = app.buttons["dayactions.more"]
        wait("exists == true AND label == '1 More'", more)
        TodayUITests.scrollTo(more, in: app)
        more.tap()
        wait("label == 'Show Less'", more)

        let sam = tick("Call Sam", in: app)
        TodayUITests.scrollTo(sam, in: app)
        TodayUITests.picture("day-actions-open")
        press(sam)
        wait("value == 'Done'", sam)
        TodayUITests.picture("day-actions-ticked")
        app.buttons["undo.toast.action"].tap()
        wait("value == 'Not Done'", sam)

        words(of: sam).tap()
        let name = app.textFields["dayactions.edit.field"]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        wait("hasKeyboardFocus == true", name)
        app.typeText(" Today\n")
        let renamed = tick("Call Sam Today", in: app)
        XCTAssertTrue(renamed.waitForExistence(timeout: 20))

        hold(renamed)
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 20))
        delete.tap()
        wait("exists == false", renamed)

        // Ticked and left alone, it goes by itself, once its Undo has: 20 seconds on the fixture.
        press(book)
        wait("value == 'Done'", book)
        wait("exists == false", book, timeout: 45)
        TodayUITests.picture("day-actions")
    }
}
