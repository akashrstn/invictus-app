import XCTest

/// The planner's pages on the phone: a birthday swiped off Today, an event and a deadline added, a card
/// ticked and added, a to-do renamed, and a deleted thing brought back.
final class PlanUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    static let arguments = ["-fixtureServer", "-fixturePlannerTasks", "-fixturePlan", "-resetState", "-fixtureClock", "11:00"]

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = PlanUITests.arguments
        app.launch()
        return app
    }

    private func see(_ element: XCUIElement, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), message, file: file, line: line)
    }

    private func gone(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForNonExistence(timeout: 20), file: file, line: line)
    }

    private func open(_ page: String, in app: XCUIApplication) {
        let you = app.buttons["today.you"]
        see(you)
        you.tap()
        let row = app.buttons["you.\(page)"]
        see(row)
        TodayUITests.scrollTo(row, in: app)
        row.tap()
    }

    private func type(_ text: String, into id: String, in app: XCUIApplication) {
        let field = app.textFields[id]
        see(field)
        field.tap()
        field.typeText(text)
    }

    func testABirthdayIsSwipedOffTodayAndStaysInTheCalendar() {
        let app = launch()
        let card = app.buttons["today.wish.event-maya"]
        see(card)
        card.tap()
        see(app.staticTexts["screen.specialDays"])
        see(app.descendants(matching: .any)["special.ring"])
        app.navigationBars.buttons.firstMatch.tap()
        see(app.buttons["you.done"])
        app.buttons["you.done"].tap()

        see(card)
        card.swipeRight(velocity: .fast)
        gone(card)
        see(app.staticTexts["undo.toast"])
        open("calendar", in: app)
        see(app.staticTexts["screen.calendar"])
        see(app.buttons["event.event-maya"])
    }

    func testAnEventIsAddedChangedAndDeleted() {
        let app = launch()
        open("calendar", in: app)
        app.buttons["calendar.add"].tap()
        see(app.staticTexts["screen.event"])
        XCTAssertFalse(app.buttons["form.save"].isEnabled)
        type("Film Night\n", into: "event.title", in: app)
        app.buttons["form.save"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'event.' AND label CONTAINS 'Film Night'")).firstMatch
        see(row)

        // One day of the weekly one off.
        let band = app.buttons["event.event-band"]
        TodayUITests.scrollTo(band, in: app)
        band.tap()
        let delete = app.buttons["form.delete"]
        see(delete)
        TodayUITests.scrollTo(delete, in: app)
        delete.tap()
        let skip = app.buttons["Skip This Day"].firstMatch
        see(skip)
        skip.tap()
        gone(band)
    }

    func testADeadlineIsAddedFromThePlus() {
        let app = launch()
        let plus = app.buttons["plus"]
        see(plus)
        plus.tap()
        let deadline = app.buttons["plus.deadline"]
        see(deadline)
        deadline.tap()
        see(app.staticTexts["screen.deadline"])
        type("Lab Report\n", into: "deadline.title", in: app)
        app.buttons["form.save"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'deadline.' AND label BEGINSWITH 'Lab Report'")).firstMatch
        see(row)
    }

    func testACardIsAddedAndFinished() {
        let app = launch()
        open("boards", in: app)
        see(app.buttons["board.education"])
        app.buttons["board.education"].tap()
        see(app.staticTexts["screen.board"])
        app.buttons["board.add.lane-a"].tap()
        type("Draft the Report\n", into: "card.title", in: app)
        app.buttons["form.save"].tap()
        let tick = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'card.' AND identifier ENDSWITH '.tick' AND label == 'Draft the Report'")).firstMatch
        see(tick)
        tick.tap()
        // Folded away with the others that are done.
        gone(tick)
    }

    func testATaskIsRenamedAndADeletedOneComesBack() {
        let app = launch()
        let footer = app.buttons["today.footer"]
        see(footer)
        TodayUITests.scrollTo(footer, in: app)
        footer.tap()
        let menu = app.buttons["task.planner-book.menu"]
        see(menu)
        menu.tap()
        app.buttons["Change"].firstMatch.tap()
        type(" Today", into: "task.title", in: app)
        app.buttons["form.save"].tap()
        let tick = app.buttons["task.planner-book.tick"]
        expectation(for: NSPredicate(format: "label CONTAINS 'Today'"), evaluatedWith: tick)
        waitForExpectations(timeout: 20)
        menu.tap()
        app.buttons["Delete"].firstMatch.tap()
        gone(tick)
        app.swipeDown(velocity: .fast)

        open("deleted", in: app)
        let back = app.buttons["deleted.planner-book"]
        see(back)
        back.tap()
        gone(back)
    }
}
