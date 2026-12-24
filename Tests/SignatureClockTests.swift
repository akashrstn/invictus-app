import XCTest
@testable import Invictus

/// The 7-day app signature: days left (on the calendar, never below 0), the warning
/// from day 5 (2 days or fewer left), the "By Fri 4 Dec, 10:00" label, and where the expiry comes from.
final class SignatureClockTests: XCTestCase {
    private let day: TimeInterval = 86_400
    /// Fri 4 Dec 2026, 10:00 UTC.
    private let expiry = Date(timeIntervalSince1970: 1_796_378_400)

    private var clock: SignatureClock { SignatureClock(expiry: expiry) }

    func testTheFixedExpiryIsAFridayMorning() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: expiry)
        XCTAssertEqual(parts.year, 2026)
        XCTAssertEqual(parts.month, 12)
        XCTAssertEqual(parts.day, 4)
        XCTAssertEqual(parts.hour, 10)
        XCTAssertEqual(parts.weekday, 6) // Friday
    }

    func testSevenDaysLeftJustAfterInstalling() {
        let now = expiry.addingTimeInterval(-7 * day)
        XCTAssertEqual(clock.daysLeft(now: now), 7)
        XCTAssertFalse(clock.isWarning(now: now))
    }

    func testFiveDaysLeft() {
        let now = expiry.addingTimeInterval(-5 * day)
        XCTAssertEqual(clock.daysLeft(now: now), 5)
        XCTAssertFalse(clock.isWarning(now: now))
    }

    func testThreeDaysLeftIsNotYetAWarning() {
        let now = expiry.addingTimeInterval(-3 * day)
        XCTAssertEqual(clock.daysLeft(now: now), 3)
        XCTAssertFalse(clock.isWarning(now: now))
    }

    func testTwoDaysLeftIsAWarning() {
        let now = expiry.addingTimeInterval(-2 * day)
        XCTAssertEqual(clock.daysLeft(now: now), 2)
        XCTAssertTrue(clock.isWarning(now: now))
    }

    private let utc = TimeZone(identifier: "UTC") ?? .gmt

    private func left(_ before: TimeInterval) -> Int { clock.daysLeft(now: expiry.addingTimeInterval(-before), timeZone: utc) }

    func testDaysAreCountedOnTheCalendar() {
        XCTAssertEqual(left(10 * 3600), 0, "from midnight on the last day")
        XCTAssertEqual(left(10 * 3600 + 60), 1, "the evening before")
        XCTAssertEqual(left(1.4 * day), 1, "Thursday 00:24")
        XCTAssertEqual(left(1.5 * day), 2, "Wednesday 22:00")
        XCTAssertEqual(left(60), 0)
    }

    func testTheNumberAndTheDateAgree() {
        func says(_ before: TimeInterval) -> String {
            let headline = clock.headline(now: expiry.addingTimeInterval(-before), timeZone: utc)
            return headline.lead + " " + headline.rest
        }
        XCTAssertEqual(says(3 * day), "3 days until the app needs refreshing")
        XCTAssertEqual(says(day), "Tomorrow the app needs refreshing")
        XCTAssertEqual(says(60), "Today the app needs refreshing")
        XCTAssertEqual(says(0), "Now the app needs refreshing")
    }

    func testZeroDaysLeftAtExpiry() {
        XCTAssertEqual(clock.daysLeft(now: expiry), 0)
        XCTAssertTrue(clock.isWarning(now: expiry))
    }

    func testPastExpiryStaysAtZero() {
        let now = expiry.addingTimeInterval(3 * day)
        XCTAssertEqual(clock.daysLeft(now: now), 0)
        XCTAssertTrue(clock.isWarning(now: now))
    }

    func testStripShowsTheDaysLeftOutOfSeven() {
        XCTAssertEqual(clock.strip(now: expiry.addingTimeInterval(-7 * day)), Array(repeating: true, count: 7))
        XCTAssertEqual(clock.strip(now: expiry.addingTimeInterval(-2 * day)),
                       [false, false, false, false, false, true, true])
        XCTAssertEqual(clock.strip(now: expiry), Array(repeating: false, count: 7))
        // A longer profile (a paid account) still draws seven.
        XCTAssertEqual(clock.strip(now: expiry.addingTimeInterval(-30 * day)).count, 7)
    }

    func testByLabel() {
        XCTAssertEqual(clock.byLabel(timeZone: utc), "By Fri 4 Dec, 10:00")
    }

    func testExpiryIsReadFromAProvisioningProfile() throws {
        let plist: [String: Any] = ["Name": "Example profile", "ExpirationDate": expiry]
        let xml = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        // A real profile is the plist wrapped in a signature: bytes before and after it.
        var profile = Data([0x30, 0x82, 0x0F, 0x00, 0xFF, 0x01])
        profile.append(xml)
        profile.append(Data([0x00, 0xA0, 0x82, 0xFF]))
        XCTAssertEqual(SignatureClock.expiry(fromProvision: profile), expiry)
    }

    func testAProfileWithoutAPlistGivesNothing() {
        XCTAssertNil(SignatureClock.expiry(fromProvision: Data("not a profile".utf8)))
    }

    func testFallbackIsSevenDaysAfterTheExecutableWasWritten() {
        let written = expiry.addingTimeInterval(-7 * day)
        XCTAssertEqual(SignatureClock.fallback(executableDate: written).expiry, expiry)
    }

    func testTheAppBundleGivesAClock() {
        // On the simulator there is no profile: the executable's date plus 7 days.
        XCTAssertNotNil(SignatureClock.forBundle(.main))
    }
}
