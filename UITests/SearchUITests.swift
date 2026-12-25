import XCTest

/// N16 task 2: pulling Today down opens search; results come in two groups, captures and notes,
/// and a month-old capture is found by a word in its summary. Invented fixture data only.
final class SearchUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Pulls Today down from near the top, as a person does, until the search field shows.
    static func openSearch(in app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        let field = app.textFields["search.field"]
        var tries = 0
        while !field.exists && tries < 3 {
            let window = app.windows.firstMatch
            let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            start.press(forDuration: 0.1, thenDragTo: end)
            _ = field.waitForExistence(timeout: 5)
            tries += 1
        }
        XCTAssertTrue(field.exists, "pulling Today down did not open search")
        return field
    }

    func testPullDownSearchGroupsCapturesAndNotes() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        let field = SearchUITests.openSearch(in: app)
        field.tap()
        field.typeText("heat pump\n")

        XCTAssertTrue(app.staticTexts["search.captures"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["search.notes"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["search.capture.cap-fixture-old"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["search.note.02 - Knowledge/Demo/Thermodynamics.md"].exists)
        // The note row is a button (it opens Obsidian); it is not tapped here.
        XCTAssertFalse(app.descendants(matching: .any)["search.capture.cap-fixture-new"].exists)
    }

    func testAMonthOldCaptureIsFoundByAWordInItsSummary() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        let field = SearchUITests.openSearch(in: app)
        field.tap()
        field.typeText("coefficient\n")
        let capture = app.descendants(matching: .any)["search.capture.cap-fixture-old"]
        XCTAssertTrue(capture.waitForExistence(timeout: 20))
        XCTAssertTrue(capture.label.contains("An article on heat pumps"))
    }

    func testNothingFoundAndClose() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        let field = SearchUITests.openSearch(in: app)
        field.tap()
        field.typeText("zebrafinch\n")
        XCTAssertTrue(app.staticTexts["search.empty"].waitForExistence(timeout: 20))
        app.buttons["search.close"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: field)
        waitForExpectations(timeout: 20)
    }
}
