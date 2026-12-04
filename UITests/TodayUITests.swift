import XCTest

/// Today on the fixture day: the blocks, the first open block's Start, the Due section and the
/// foot line, which opens Small tasks.
final class TodayUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The block rows only (`block.<id>`), not their buttons (`block.<id>.start` and so on).
    static func blockRows(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'block.' AND NOT (identifier CONTAINS '.start' OR identifier CONTAINS '.done' OR identifier CONTAINS '.replan' OR identifier CONTAINS '.timer' OR identifier CONTAINS '.notneeded' OR identifier CONTAINS '.undo' OR identifier CONTAINS '.steps')"))
    }

    /// Opens the folded finished blocks, if the clock has put any under "Earlier".
    static func openEarlier(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        let earlier = app.buttons["today.earlier"]
        if earlier.waitForExistence(timeout: 3), earlier.label.hasPrefix("Earlier") {
            earlier.tap()
        }
    }

    /// Swipes up until the element can be tapped and sits clear of the floating tab bar and +,
    /// a few times at most, then lets the scroll settle (a tap during a fling only stops it).
    static func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        let bottom = app.windows.firstMatch.frame.maxY
        func clear() -> Bool { element.isHittable && element.frame.maxY < bottom - 150 }
        var tries = 0
        while !clear() && tries < 8 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        Thread.sleep(forTimeInterval: 1.0)
    }

    func testTheFixtureDay() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["gear"].exists)

        // The fixture day has 7 blocks, Porridge done (folded under Earlier once it is over).
        TodayUITests.openEarlier(in: app)
        let rows = TodayUITests.blockRows(in: app)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(rows.count, 7)
        let porridge = rows.matching(NSPredicate(format: "label == 'Porridge'")).firstMatch
        XCTAssertTrue(porridge.exists)
        XCTAssertEqual(porridge.value as? String, "done")

        // The first block not done is open with Start.
        let start = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH '.start'")).firstMatch
        XCTAssertTrue(start.exists)

        // Due lists the coursework (in 2 days), not the quiz (in 9).
        XCTAssertTrue(app.staticTexts["today.due"].exists)
        XCTAssertTrue(app.buttons["deadline.module-a-cw1"].exists)
        XCTAssertFalse(app.buttons["deadline.module-b-quiz"].exists)

        // The quiet foot line opens Small tasks.
        let footer = app.buttons["today.footer"]
        XCTAssertTrue(footer.exists)
        XCTAssertTrue(footer.label.contains("2 small tasks"))
        TodayUITests.scrollTo(footer, in: app)
        footer.tap()
        XCTAssertTrue(app.staticTexts["screen.smalltasks"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Return the library book"].exists)
    }

    func testTappingABlockOpensAndClosesIt() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        TodayUITests.openEarlier(in: app)
        let rows = TodayUITests.blockRows(in: app)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20))
        // Porridge is done, so it is never open by default; opened, it offers the way back.
        let porridge = rows.matching(NSPredicate(format: "label == 'Porridge'")).firstMatch
        XCTAssertTrue(porridge.exists)
        let id = porridge.identifier
        XCTAssertFalse(app.buttons[id + ".undo"].exists)
        porridge.tap()
        XCTAssertTrue(app.buttons[id + ".undo"].waitForExistence(timeout: 5))
        porridge.tap()
        let closed = NSPredicate(format: "exists == false")
        expectation(for: closed, evaluatedWith: app.buttons[id + ".undo"])
        waitForExpectations(timeout: 5)
    }
}

/// Journey 2: at 16:10 Module A and lunch were missed. Replan shows both with Now, Later and
/// Keep and the exact result; one confirm moves them and Today says so.
final class ReplanUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testReplanTheMissedBlocks() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "16:10"]
        app.launch()

        let entry = app.buttons["today.replan"]
        XCTAssertTrue(entry.waitForExistence(timeout: 30))
        entry.tap()
        let confirm = app.buttons["replan.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertEqual(confirm.label, "Move 2 blocks")
        // Each missed block has its three choices; Later on one changes the button at once.
        let later = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH '.later' AND identifier BEGINSWITH 'replan.'")).firstMatch
        XCTAssertTrue(later.exists)
        later.tap()
        XCTAssertEqual(confirm.label, "Move 1, take 1 off")
        confirm.tap()

        XCTAssertTrue(app.staticTexts.matching(identifier: "today.replanned").firstMatch.waitForExistence(timeout: 10)
                      || app.otherElements["today.replanned"].exists)
        // Nothing is missed any more.
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["today.replan"])
        waitForExpectations(timeout: 15)
    }
}
