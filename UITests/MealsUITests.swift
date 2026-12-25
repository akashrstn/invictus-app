import XCTest

/// Night 12 on the fixture server's invented meal plan: tomorrow's meals on the night screen with
/// Swap; "What should I eat" from the + sheet with Ate it; and "Ate it" on a meal block.
final class MealsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(clock: String = "12:00") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", clock]
        app.launch()
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        return app
    }

    func testNightScreenMealsComeFromThePlanAndSwap() {
        let app = launch()
        let entry = app.buttons["today.night"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.staticTexts["screen.night"].waitForExistence(timeout: 20))
        let step = app.buttons["night.step.extras"]
        XCTAssertTrue(step.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(step, in: app, above: 300)
        step.tap()

        let lunch = app.staticTexts["night.mealplan.lunch"]
        XCTAssertTrue(lunch.waitForExistence(timeout: 20))
        XCTAssertEqual(lunch.label, "Lentil soup")
        XCTAssertTrue(app.staticTexts["night.meals.note"].label.hasPrefix("About 50 g protein of 120 g."))

        let swap = app.buttons["night.mealplan.dinner.swap"]
        TodayUITests.scrollTo(swap, in: app, above: 300)
        swap.tap()
        let choice = app.buttons["Lentil soup"]
        XCTAssertTrue(choice.waitForExistence(timeout: 20))
        choice.tap()
        let dinner = app.staticTexts["night.mealplan.dinner"]
        expectation(for: NSPredicate(format: "label == 'Lentil soup'"), evaluatedWith: dinner)
        waitForExpectations(timeout: 20)
    }

    /// At 12:00 Plan tomorrow's row lies right under the +, which must take the press itself.
    func testWhatShouldIEatFromThePlusSheet() {
        let app = launch(clock: "12:00")
        let plus = app.buttons["plus"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        TodayUITests.openAdd("eat", in: app)
        XCTAssertTrue(app.staticTexts["screen.whattoeat"].waitForExistence(timeout: 20))
        // Breakfast is eaten; lunch at 15:15 is next.
        XCTAssertEqual(app.staticTexts["whattoeat.next"].label, "Rice and beans")
        XCTAssertTrue(app.descendants(matching: .any)["whattoeat.pantry.Porridge"].exists)
        app.buttons["whattoeat.ate"].tap()
        // Lunch eaten: dinner is next.
        let next = app.staticTexts["whattoeat.next"]
        expectation(for: NSPredicate(format: "label == 'Lentil soup'"), evaluatedWith: next)
        waitForExpectations(timeout: 20)
        app.buttons["whattoeat.toast.action"].tap()
        expectation(for: NSPredicate(format: "label == 'Rice and beans'"), evaluatedWith: next)
        waitForExpectations(timeout: 20)
        app.buttons["whattoeat.close"].tap()
        XCTAssertTrue(app.staticTexts["screen.whattoeat"].waitForNonExistence(timeout: 20))
    }

    /// At 15:05 lunch (15:15) is next: its card has "Ate it" and the list shows it done after.
    func testAteItOnAMealBlock() {
        let app = launch(clock: "15:05")
        let meal = TodayUITests.blockRows(in: app)
            .matching(NSPredicate(format: "label == 'Rice and beans'")).firstMatch
        XCTAssertTrue(meal.waitForExistence(timeout: 20))
        let id = meal.identifier
        let ate = app.buttons[id + ".done"]
        XCTAssertTrue(ate.waitForExistence(timeout: 20))
        XCTAssertEqual(ate.label, "Ate it: Rice and beans")
        TodayUITests.scrollTo(ate, in: app)
        ate.tap()
        // The block shows done, as any Done does (BlockActionsUITests).
        let row = app.buttons[id]
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'done'"), object: row)
        if XCTWaiter().wait(for: [shown], timeout: 15) != .completed {
            TodayUITests.report("the meal is not done; row \(row.exists ? row.value as? String ?? "no value" : "absent")", in: app)
            XCTFail("the meal does not show as done")
        }
        // The meal plan knows as well: dinner is what comes next. (The + is away while the page scrolls.)
        XCTAssertTrue(app.buttons["plus"].wait(for: \.isHittable, toEqual: true, timeout: 20))
        TodayUITests.openAdd("eat", in: app)
        expectation(for: NSPredicate(format: "exists == true AND label == 'Lentil soup'"),
                    evaluatedWith: app.staticTexts["whattoeat.next"])
        waitForExpectations(timeout: 20)
    }
}
