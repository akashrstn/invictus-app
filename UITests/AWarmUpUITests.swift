import XCTest

/// Runs before the others on every Mac (scripts/ui-shards.py): the first touch on a fresh simulator
/// took 11 to 13 s on slow Macs, and the Done tap that it was did nothing. This one is a swipe
/// that nothing depends on.
final class AWarmUpUITests: XCTestCase {
    func testFirstTouch() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", "11:00"]
        app.launch()
        app.swipeUp()
    }
}
