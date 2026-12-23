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
        XCTAssertEqual(Motion.settleDuration, 0.42, accuracy: 0.0001)
    }
}
