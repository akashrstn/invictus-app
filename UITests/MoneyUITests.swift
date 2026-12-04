import XCTest

/// N14: the Money tab on the fixture server's invented totals: the total, the timeline with late
/// pay first, and the accounts page with the LISA row and the category bars.
final class MoneyUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMoneyTimelineAndAccountsPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        let tab = app.buttons["tab.money"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()

        let total = app.staticTexts["money.total"]
        XCTAssertTrue(total.waitForExistence(timeout: 15))
        XCTAssertEqual(total.label, "£310.50")
        XCTAssertTrue(app.staticTexts["money.updated"].label.contains("Updated today at"))

        let any = app.descendants(matching: .any)
        let late = any.matching(NSPredicate(format: "identifier BEGINSWITH 'money.row.late-'")).firstMatch
        XCTAssertTrue(late.waitForExistence(timeout: 5))
        XCTAssertTrue(late.label.contains("Late 5 days"), late.label)
        let phone = any["money.row.bill-fixture-phone"]
        XCTAssertTrue(phone.exists)
        XCTAssertTrue(phone.label.contains("Phone bill"), phone.label)
        // late pay sits above the first bill
        XCTAssertLessThan(late.frame.minY, phone.frame.minY)

        app.buttons["money.accounts"].tap()
        XCTAssertTrue(app.staticTexts["screen.money.accounts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Invented current"].exists || any["Invented current"].exists
                      || any.matching(NSPredicate(format: "label CONTAINS 'Invented current'")).firstMatch.exists)
        let lisa = any["money.lisa"]
        XCTAssertTrue(lisa.exists)
        XCTAssertTrue(lisa.label.contains("Typed in by hand"), lisa.label)
        XCTAssertTrue(any.matching(NSPredicate(format: "label CONTAINS 'Groceries'")).firstMatch.exists)

        app.buttons["money.back"].tap()
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        // the tab bar stays on both pages
        XCTAssertTrue(tab.isHittable)
    }
}
