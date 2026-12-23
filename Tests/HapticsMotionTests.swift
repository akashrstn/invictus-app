import XCTest
import SwiftUI
@testable import Invictus

final class HapticsMotionTests: XCTestCase {
    func testEachMeaningHasItsOwnFeedback() {
        let kinds = [Haptic.start, .done, .drop, .undo, .error].map(Haptics.kind)
        XCTAssertEqual(Set(kinds.map { "\($0)" }).count, 5)
        XCTAssertEqual(Haptics.kind(.done), .success)
        XCTAssertEqual(Haptics.kind(.error), .error)
    }

    func testHapticsDefaultOnAndCanBeSwitchedOff() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "HapticsMotionTests"))
        defaults.removePersistentDomain(forName: "HapticsMotionTests")
        XCTAssertTrue(Haptics.isEnabled(defaults))
        defaults.set(false, forKey: Haptics.enabledKey)
        XCTAssertFalse(Haptics.isEnabled(defaults))
    }

    func testSettleSpringLength() {
        XCTAssertEqual(Motion.settleDuration, 0.35, accuracy: 0.0001)
    }

    /// The swipe-back spring starts at the finger's speed, as a share of the distance left.
    func testTheSettleSpringTakesTheFingersSpeed() {
        XCTAssertEqual(Motion.relativeSpeed(800, distance: 400), 2, accuracy: 0.0001)
        XCTAssertEqual(Motion.relativeSpeed(-300, distance: 100), 0)
        XCTAssertEqual(Motion.relativeSpeed(9000, distance: 10), 12)
        XCTAssertEqual(Motion.relativeSpeed(500, distance: 0), 0)
    }
}
