import XCTest

/// The Goals tab on the fixture server's invented minutes: Today and Week rows with their wording,
/// the tick on a hit target, and the tab bar still usable with four tabs and the +.
final class GoalsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testGoalsTodayAndWeek() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState"]
        app.launch()

        let tab = app.buttons["tab.goals"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        XCTAssertTrue(tab.isHittable)
        XCTAssertTrue(app.buttons["tab.money"].isHittable, "four tabs and the + fit one row")
        XCTAssertTrue(app.buttons["plus"].isHittable)
        tab.tap()

        let any = app.descendants(matching: .any)
        let study = any["goals.row.today.0"]
        XCTAssertTrue(study.waitForExistence(timeout: 15))
        XCTAssertTrue(study.label.contains("Study, 2 hours 37 minutes of 4 hours, 65 percent"), study.label)
        XCTAssertTrue(study.label.contains("timing now"), study.label)

        let mech = any["goals.row.week.1"]
        XCTAssertTrue(mech.exists)
        XCTAssertTrue(mech.label.contains("MECH0026"), mech.label)
        XCTAssertTrue(mech.label.contains("target hit"), mech.label)
        XCTAssertTrue(app.staticTexts["goals.week.title"].exists)
        XCTAssertTrue(tab.isHittable)
    }
}
