import XCTest
@testable import Invictus

/// Names from the server as labels; the words typed in the app are checked by scripts/label-check.py.
final class TitledTests: XCTestCase {
    func testEveryWordButTheSmallOnesInTheMiddleHasACapital() {
        XCTAssertEqual("Free time".titled, "Free Time")
        XCTAssertEqual("Medication And supplements routine".titled, "Medication and Supplements Routine")
        XCTAssertEqual("the way in".titled, "The Way In")
        XCTAssertEqual("Added to your to-dos (free time)".titled, "Added to Your To-Dos (Free Time)")
        XCTAssertEqual("MECH0001".titled, "MECH0001")
        XCTAssertEqual("7am run".titled, "7am Run")
        XCTAssertEqual("".titled, "")
    }

    func testASentenceStaysOne() {
        XCTAssertEqual("The server could not read the photo.".titled, "The server could not read the photo.")
    }
}
