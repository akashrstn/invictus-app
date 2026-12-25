import XCTest

/// Today on the fixture day at 07:45: the blocks, the next block's Start, the Due section and the
/// foot line, which opens Small tasks. Also what the other UI tests share: finding and reaching
/// things on Today, and opening Settings.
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
            scrollTo(earlier, in: app)
            earlier.tap()
        }
    }

    /// Swipes until the element can be tapped and sits clear of the floating tab bar and +, down for
    /// one above the screen, a few times at most, then lets the scroll settle (a tap during a fling
    /// only stops it).
    static func scrollTo(_ element: XCUIElement, in app: XCUIApplication, above foot: CGFloat = 150) {
        let bottom = app.windows.firstMatch.frame.maxY
        // A tap under the clock goes to the status bar, which scrolls the page to its top.
        let top: CGFloat = 62
        func clear() -> Bool {
            element.isHittable && element.frame.maxY < bottom - foot && element.frame.minY >= top
        }
        var tries = 0
        while !clear() && tries < 8 {
            if element.exists && element.frame.minY < top {
                app.swipeDown(velocity: .slow)
            } else {
                app.swipeUp(velocity: .slow)
            }
            tries += 1
        }
        Thread.sleep(forTimeInterval: 1.0)
    }

    /// What the screen held when a test failed: a picture, and the tree under the words the CI summary
    /// looks for.
    static func report(_ what: String, in app: XCUIApplication) {
        let tree = app.debugDescription.split(separator: "\n").filter { $0.contains("identifier") }
        print("screen missing: \(what)\n\(tree.prefix(95).joined(separator: "\n"))")
        picture("fail-" + what.prefix(24).map { $0.isLetter ? String($0) : "-" }.joined())
    }

    static func picture(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let directory = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("ui", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: directory.appendingPathComponent(name + ".png"))
    }

    /// The + and one row of its menu: "task", "thought", "image" or "eat".
    static func openAdd(_ kind: String, in app: XCUIApplication) {
        app.buttons["plus"].tap()
        let row = app.buttons["plus." + kind]
        // The simulators have been twice as slow as usual: 5 seconds ran out on 24 Dec.
        if !row.waitForExistence(timeout: 20) {
            report("the + menu did not open", in: app)
            XCTFail("the + menu did not open")
        }
        row.tap()
    }

    /// The You page from the round button on Today, then its Settings row, under the goals.
    static func openSettings(in app: XCUIApplication) {
        let you = app.buttons["you"]
        XCTAssertTrue(you.waitForExistence(timeout: 20))
        you.tap()
        XCTAssertTrue(app.staticTexts["screen.you"].waitForExistence(timeout: 20))
        let gear = app.buttons["gear"]
        XCTAssertTrue(gear.waitForExistence(timeout: 20))
        var tries = 0
        while !gear.isHittable && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        // A tap during a fling only stops it.
        if tries > 0 { Thread.sleep(forTimeInterval: 1.0) }
        gear.tap()
        XCTAssertTrue(app.staticTexts["screen.settings"].waitForExistence(timeout: 20))
    }

    /// 07:45: Porridge is over and done, Module A at 08:00 is next, nothing is on or missed.
    func testTheFixtureDay() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "07:45"]
        app.launch()

        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["you"].exists)

        // The fixture day has 7 blocks, Porridge done and folded under Earlier. None is on, so
        // none is missing from the list.
        TodayUITests.openEarlier(in: app)
        let rows = TodayUITests.blockRows(in: app)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(rows.count, 7)
        let porridge = rows.matching(NSPredicate(format: "label == 'Porridge'")).firstMatch
        XCTAssertTrue(porridge.exists)
        XCTAssertEqual(porridge.value as? String, "done")

        // The next block's card has Start. Rescheduling and "not needed" are swipes, not buttons.
        let start = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH '.start'")).firstMatch
        XCTAssertTrue(start.exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(
            format: "identifier ENDSWITH '.notneeded' OR (identifier BEGINSWITH 'block.' AND identifier ENDSWITH '.replan')"
        )).count, 0)

        // A tap opens a block and a second one closes it. Porridge is done, so it is never open by
        // default; opened, it offers the way back.
        let undo = app.buttons[porridge.identifier + ".undo"]
        XCTAssertFalse(undo.exists)
        TodayUITests.scrollTo(porridge, in: app)
        porridge.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 20))
        porridge.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: undo)
        waitForExpectations(timeout: 20)

        // Not done after all: on the day again, and missed, as its time has gone.
        TodayUITests.scrollTo(porridge, in: app)
        porridge.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(undo, in: app)
        undo.tap()
        expectation(for: NSPredicate(format: "value == 'missed'"), evaluatedWith: porridge)
        waitForExpectations(timeout: 20)
        XCTAssertTrue(app.buttons["today.replan"].waitForExistence(timeout: 20), "Porridge does not count as missed")

        // Due lists the coursework (in 2 days), not the quiz (in 9).
        XCTAssertTrue(app.staticTexts["today.due"].exists)
        XCTAssertTrue(app.buttons["deadline.module-a-cw1"].exists)
        XCTAssertFalse(app.buttons["deadline.module-b-quiz"].exists)
        // It ticks and unticks where it is.
        let coursework = app.buttons["deadline.module-a-cw1"]
        TodayUITests.scrollTo(coursework, in: app)
        XCTAssertEqual(coursework.value as? String, "not ticked")
        for value in ["ticked", "not ticked"] {
            coursework.tap()
            expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: coursework)
            waitForExpectations(timeout: 20)
        }

        // The quiet foot line opens Small tasks.
        let footer = app.buttons["today.footer"]
        XCTAssertTrue(footer.exists)
        XCTAssertTrue(footer.label.contains("2 small tasks"))
        TodayUITests.scrollTo(footer, in: app)
        footer.tap()
        XCTAssertTrue(app.staticTexts["screen.smalltasks"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Return the library book"].exists)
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
        XCTAssertTrue(confirm.waitForExistence(timeout: 20))
        XCTAssertEqual(confirm.label, "Move 2 blocks")
        // Each missed block has its three choices; Later on one changes the button at once.
        let later = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH '.later' AND identifier BEGINSWITH 'replan.'")).firstMatch
        XCTAssertTrue(later.exists)
        later.tap()
        expectation(for: NSPredicate(format: "label == 'Move 1, take 1 off'"), evaluatedWith: confirm)
        waitForExpectations(timeout: 20)
        confirm.tap()

        // Lunch (Now) is the next thing on the card, where the gym was; Module A (Later) is off the day.
        // The line that says so stays only 6 seconds, less than a slow simulator needs to look.
        let title = app.staticTexts["now.title"]
        expectation(for: NSPredicate(format: "label == 'Rice and beans'"), evaluatedWith: title)
        waitForExpectations(timeout: 20)
        let chapter = TodayUITests.blockRows(in: app)
            .matching(NSPredicate(format: "label == 'Module A: read chapter 2'")).firstMatch
        XCTAssertTrue(chapter.waitForNonExistence(timeout: 20), "Module A is still on the day")
        // Nothing is missed any more.
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["today.replan"])
        waitForExpectations(timeout: 20)
    }
}

/// Back after some quiet days, at 16:10, with the gym at 17:00: Today leads with the welcome back.
final class WelcomeBackUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "16:10", "-fixtureAway"]
        app.launch()
        XCTAssertTrue(app.staticTexts["back.title"].waitForExistence(timeout: 30))
        return app
    }

    private func waitGone(_ element: XCUIElement) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    /// One tap puts the card on now and opens its timer; the welcome back does not return.
    func testOneTapStartsTheFirstStep() {
        let app = launch()
        let row = app.buttons["back.start.cmoda-03"]
        XCTAssertTrue(row.label.contains("Do question 1 on paper"))
        XCTAssertTrue(row.label.contains("Due in 9 days"))
        TodayUITests.scrollTo(row, in: app)
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["timer.screen"].waitForExistence(timeout: 20))
        app.buttons["timer.close"].tap()
        let title = app.staticTexts["now.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertEqual(title.label, "Module A: practice set 3")
        XCTAssertFalse(app.staticTexts["back.title"].exists)
    }

    func testSomethingElseOpensTheSlotAndNotNowClosesTheCard() {
        let app = launch()
        let other = app.buttons["back.else"]
        TodayUITests.scrollTo(other, in: app)
        other.tap()
        XCTAssertTrue(app.staticTexts["screen.fill"].waitForExistence(timeout: 20))
        app.swipeDown(velocity: .fast)
        waitGone(app.staticTexts["screen.fill"])
        let notNow = app.buttons["back.notNow"]
        TodayUITests.scrollTo(notNow, in: app)
        notNow.tap()
        waitGone(app.staticTexts["back.title"])
        XCTAssertEqual(app.staticTexts["now.title"].label, "Gym: upper body")
    }
}
