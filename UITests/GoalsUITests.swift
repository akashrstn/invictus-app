import XCTest

/// The You page on the fixture server's invented minutes: the goals (today's and the week's rows with
/// their wording, the tick on a hit target), then Settings; and the tab bar with three tabs and the +.
final class GoalsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testYouShowsGoalsAndOpensSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        let you = app.buttons["you"]
        XCTAssertTrue(you.waitForExistence(timeout: 20))
        // The screen is still settling when the button first exists: wait for each to be hittable.
        for target in [app.buttons["tab.gym"], app.buttons["tab.money"], app.buttons["plus"], you] {
            let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: target)
            let result = XCTWaiter().wait(for: [hittable], timeout: 20)
            if result != .completed { TodayUITests.report("\(target.identifier) can not be tapped", in: app) }
            XCTAssertEqual(result, .completed,
                           "three tabs and the + fit one row, You is at the top: \(target.identifier)")
        }
        XCTAssertFalse(app.buttons["tab.goals"].exists, "Goals is not a tab")
        you.tap()

        // Nothing asked for the minutes before the page opened: these rows are its own fetch.
        let any = app.descendants(matching: .any)
        let study = any["goals.row.today.0"]
        XCTAssertTrue(study.waitForExistence(timeout: 15))
        XCTAssertTrue(study.label.contains("Study, 2 hours 37 minutes of 4 hours, 65 percent"), study.label)
        XCTAssertTrue(study.label.contains("timing now"), study.label)

        let mech = any["goals.row.week.1"]
        XCTAssertTrue(mech.exists)
        XCTAssertTrue(mech.label.contains("MECH0026"), mech.label)
        XCTAssertTrue(mech.label.contains("target hit"), mech.label)
        XCTAssertEqual(app.staticTexts["goals.week.title"].label, "Goals this week")

        app.buttons["you.done"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.staticTexts["screen.you"])
        waitForExpectations(timeout: 10)

        TodayUITests.openSettings(in: app)
        XCTAssertTrue(app.staticTexts["settings.version"].exists)

        // Unpair asks first, then the phone is back on pairing.
        let unpair = app.buttons["settings.unpair"]
        TodayUITests.scrollTo(unpair, in: app)
        unpair.tap()
        let sure = app.buttons.matching(NSPredicate(format: "label == 'Unpair' AND identifier != 'settings.unpair'")).firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 15))
        sure.tap()
        XCTAssertTrue(app.textFields["pair.address"].waitForExistence(timeout: 20))
    }
}
