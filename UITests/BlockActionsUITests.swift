import XCTest

/// Ticks a block with the server gone: `-fixtureOffline` lets the first sync through, then the
/// fixture server stops answering. Done on the open block shows it done at once, from the queue.
final class BlockActionsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testDoneOfflineShowsTheBlockDone() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureOffline"]
        app.launch()

        // The open block (or the current one) has Done: "block.<id>.done".
        let done = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'block.' AND identifier ENDSWITH '.done'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        let identifier = done.identifier
        let blockId = String(identifier.dropFirst("block.".count).dropLast(".done".count))
        let row = app.buttons["block." + blockId]
        XCTAssertTrue(row.exists)
        XCTAssertNotEqual(row.value as? String, "done")

        TodayUITests.scrollTo(done, in: app)
        done.tap()

        let shownDone = NSPredicate(format: "value == 'done'")
        expectation(for: shownDone, evaluatedWith: row)
        waitForExpectations(timeout: 10)
    }
}
