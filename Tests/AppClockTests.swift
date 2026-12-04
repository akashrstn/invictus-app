import XCTest
@testable import Invictus

/// `-fixtureClock HH:MM` moves the app's clock in fixture mode only, by whole minutes.
final class AppClockTests: XCTestCase {
    override func tearDown() {
        AppClock.offset = 0
    }

    func testOffsetLandsOnTheGivenLondonTime() throws {
        let day = DayKey.key(for: Date())
        let real = try XCTUnwrap(DayKey.date(day: day, hour: 13, minute: 7)).addingTimeInterval(20)
        let offset = try XCTUnwrap(AppClock.offset(for: "08:20", real: real))
        XCTAssertEqual(offset.truncatingRemainder(dividingBy: 60), 0)
        let moved = real.addingTimeInterval(offset)
        XCTAssertEqual(DayKey.calendar.component(.hour, from: moved), 8)
        XCTAssertEqual(DayKey.calendar.component(.minute, from: moved), 20)
    }

    func testOnlyInFixtureModeAndOnlyAValidTime() {
        AppClock.configure(fixtureServer: false, clock: "08:20")
        XCTAssertEqual(AppClock.offset, 0)
        AppClock.configure(fixtureServer: true, clock: "25:00")
        XCTAssertEqual(AppClock.offset, 0)
        AppClock.configure(fixtureServer: true, clock: "nonsense")
        XCTAssertEqual(AppClock.offset, 0)
        AppClock.configure(fixtureServer: true, clock: "08:20")
        let moved = AppClock.now()
        XCTAssertEqual(DayKey.calendar.component(.hour, from: moved), 8)
    }
}
