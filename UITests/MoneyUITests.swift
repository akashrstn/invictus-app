import XCTest

/// N14: the Money tab on the fixture server's invented totals: the total, the timeline with late
/// pay first, and the accounts page with the LISA row and the category bars.
final class MoneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMoneyTimelineAndAccountsPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()

        let tab = app.buttons["tab.money"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()

        let total = app.staticTexts["money.total"]
        XCTAssertTrue(total.waitForExistence(timeout: 20))
        XCTAssertEqual(total.label, "£310.50")
        XCTAssertTrue(app.staticTexts["money.updated"].label.contains("Updated Today at"))

        let any = app.descendants(matching: .any)
        let late = any.matching(NSPredicate(format: "identifier BEGINSWITH 'money.row.late-'")).firstMatch
        XCTAssertTrue(late.waitForExistence(timeout: 20))
        XCTAssertTrue(late.label.contains("Late 5 Days"), late.label)
        let phone = any["money.row.bill-fixture-phone"]
        XCTAssertTrue(phone.exists)
        XCTAssertTrue(phone.label.contains("Phone bill"), phone.label)
        // late pay sits above the first bill
        XCTAssertLessThan(late.frame.minY, phone.frame.minY)

        app.buttons["money.accounts"].tap()
        XCTAssertTrue(app.staticTexts["screen.money.accounts"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Invented current"].exists || any["Invented current"].exists
                      || any.matching(NSPredicate(format: "label CONTAINS 'Invented current'")).firstMatch.exists)
        let lisa = any["money.lisa"]
        XCTAssertTrue(lisa.exists)
        XCTAssertTrue(lisa.label.contains("Typed in by Hand"), lisa.label)
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS 'Groceries'")).firstMatch.exists)

        app.buttons["money.back"].tap()
        XCTAssertTrue(app.staticTexts["screen.money.accounts"].waitForNonExistence(timeout: 20))
        XCTAssertTrue(total.waitForExistence(timeout: 20))
        // the tab bar stays on both pages
        XCTAssertTrue(tab.isHittable)
    }

    /// A swipe back in Gym leaves the accounts page, open on another tab, where it was.
    func testSwipeInGymLeavesMoneyAlone() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "16:10"]
        app.launch()
        let money = app.buttons["tab.money"]
        XCTAssertTrue(money.waitForExistence(timeout: 20))
        money.tap()
        let accounts = app.buttons["money.accounts"]
        XCTAssertTrue(accounts.waitForExistence(timeout: 20))
        accounts.tap()
        let page = app.staticTexts["screen.money.accounts"]
        XCTAssertTrue(page.waitForExistence(timeout: 20))

        app.buttons["tab.gym"].tap()
        let start = app.buttons["gym.row.Barbell floor press"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        let exercise = app.staticTexts["screen.gym.exercise"]
        XCTAssertTrue(exercise.waitForExistence(timeout: 20))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.45))
        // Held at the end, so only the distance counts.
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)),
                   withVelocity: .default, thenHoldForDuration: 0.3)
        XCTAssertTrue(exercise.waitForNonExistence(timeout: 20))

        XCTAssertTrue(money.waitForExistence(timeout: 20))
        money.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 20))
    }
}
