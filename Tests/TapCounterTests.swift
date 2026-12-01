import XCTest
@testable import Invictus

final class TapCounterTests: XCTestCase {
    func testStartsAtZero() {
        XCTAssertEqual(TapCounter().label, "0 taps")
    }

    func testCountsTaps() {
        var c = TapCounter()
        c.tap()
        XCTAssertEqual(c.label, "1 tap")
        c.tap()
        XCTAssertEqual(c.count, 2)
        XCTAssertEqual(c.label, "2 taps")
    }
}
