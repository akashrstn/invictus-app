import XCTest
@testable import Invictus

/// Where a quick add lands, and how the sheet says it.
final class QuickWhenTests: XCTestCase {
    private let day = "2027-01-12"

    private func at(_ h: Int, _ m: Int = 0, days: Int = 0) -> Date {
        DayKey.date(day: DayKey.key(day, addingDays: days), hour: h, minute: m)!
    }

    private func start(_ when: QuickWhen, now: Date, picked: Date? = nil, minutes: Int = 30, today: String? = nil,
                       morning: @escaping QuickWhen.Morning = QuickWhen.noMorning,
                       busy: [String: [DayMoves.Span]] = [:]) -> Date? {
        when.start(minutes: minutes, picked: picked ?? now, today: today ?? day, now: now, morning: morning,
                   busy: { busy[$0] ?? [] })
    }

    func testTheUsualTimes() {
        let busy = [day: [(start: at(10), end: at(12))], "2027-01-13": [(start: at(9, days: 1), end: at(9, 20, days: 1))]]
        XCTAssertNil(start(.none, now: at(9, 40)))
        XCTAssertEqual(start(.next, now: at(9, 40), busy: busy), at(12))
        XCTAssertEqual(start(.next, now: at(9, 38), minutes: 20, busy: busy), at(9, 40))
        XCTAssertEqual(start(.next, now: at(9, 35), minutes: 20, busy: busy), at(9, 40), "9:35 is gone when it is sent")
        XCTAssertEqual(start(.later, now: at(9, 40), busy: busy), at(18))
        XCTAssertEqual(start(.later, now: at(20, 2), busy: busy), at(20, 5))
        XCTAssertEqual(start(.tomorrow, now: at(9, 40), busy: busy), at(9, 20, days: 1))
        XCTAssertEqual(start(.pick, now: at(9, 40), picked: at(11), busy: busy), at(12))
    }

    func testTheMorningIsHisWakeTime() {
        let wake: QuickWhen.Morning = { $0 == "2027-01-13" ? "07:30" : nil }
        XCTAssertEqual(start(.tomorrow, now: at(22), morning: wake), at(7, 30, days: 1))
        XCTAssertEqual(start(.tomorrow, now: at(22), morning: { _ in "25:00" }), at(9, days: 1))
        XCTAssertEqual(start(.tomorrow, now: at(22), morning: { _ in "02:00" }), at(9, days: 1))
    }

    /// He pressed "Start new day" the evening before: the open day is tomorrow by the clock.
    func testAnOpenDayAheadOfTheClock() {
        let open = "2027-01-13", now = at(22)
        XCTAssertEqual(start(.next, now: now, today: open), at(9, days: 1), "not tonight, which is the day before")
        XCTAssertEqual(start(.later, now: now, today: open), at(18, days: 1))
        XCTAssertEqual(start(.tomorrow, now: now, today: open), at(9, days: 2))
    }

    /// The old day still shows because he is up before his wake time.
    func testAnOpenDayBehindTheClock() {
        let open = "2027-01-11", now = at(6)
        XCTAssertNil(start(.next, now: now, today: open))
        XCTAssertEqual(start(.tomorrow, now: now, today: open), at(6, 5), "tomorrow has begun, so from now")
    }

    func testADayNeverReachesBackIntoTheNightBefore() {
        XCTAssertEqual(QuickWhen.earliest(on: "2027-01-13", now: at(22)), at(4, days: 1))
        XCTAssertEqual(QuickWhen.earliest(on: day, now: at(22)), at(22, 1))
        XCTAssertEqual(QuickWhen.earliest(on: day, now: at(1)), at(1, 1), "01:00 still belongs to the day")
    }

    func testAPickedClockTimeGoesOnTheBlocksDay() {
        XCTAssertEqual(QuickWhen.clockTime(of: at(14, 20, days: -3), on: day), at(14, 20))
        // 00:30 of this day is the calendar date after it, whichever date the picker kept.
        XCTAssertEqual(QuickWhen.clockTime(of: at(0, 30, days: -1), on: day), at(0, 30))
        XCTAssertEqual(at(0, 30).timeIntervalSince(at(23, 30)), 3600)
        XCTAssertEqual(QuickWhen.clockTime(of: at(3, 59, days: 2), on: day), at(3, 59))
        XCTAssertEqual(QuickWhen.clockTime(of: at(4, days: 1), on: day), at(4))
    }

    func testNoRoomBeforeTheDayEnds() {
        XCTAssertNil(start(.next, now: at(3, 45)))
        XCTAssertEqual(QuickWhen.next.noRoom(picked: at(3, 45), today: day), "No Room Left Today")
        XCTAssertEqual(QuickWhen.tomorrow.noRoom(picked: at(9), today: day), "No Room Left Tomorrow")
        XCTAssertEqual(QuickWhen.pick.noRoom(picked: at(9, days: 3), today: day), "No Room Left on Fri 15 Jan")
    }

    func testInWords() {
        XCTAssertEqual(QuickWhen.span(at(15, 45), minutes: 30, today: day), "Today, 15:45 to 16:15")
        XCTAssertEqual(QuickWhen.span(at(9, days: 1), minutes: 60, today: day), "Tomorrow, 09:00 to 10:00")
        XCTAssertEqual(QuickWhen.span(at(1), minutes: 30, today: day), "Today, 01:00 to 01:30", "the day runs to 04:00")
        XCTAssertEqual(QuickWhen.span(at(9, days: 3), minutes: 30, today: day), "Fri 15 Jan, 09:00 to 09:30")
        XCTAssertEqual(QuickWhen.added("Call mum", start: at(14, 30, days: 1), today: day), "Call mum is on tomorrow at 14:30.")
        XCTAssertEqual(QuickWhen.added("Call mum", start: at(9, days: 3), today: day), "Call mum is on Fri 15 Jan at 09:00.")
    }

    /// A free slot offers only the lengths that fit it.
    @MainActor
    func testLengthsThatFitTheSlot() {
        XCTAssertEqual(LengthPicker.lengths(chosen: 30, room: 45), [15, 30, 45])
        XCTAssertEqual(LengthPicker.lengths(chosen: 10, room: 10), [10])
        XCTAssertEqual(LengthPicker.lengths(chosen: 20), [15, 20, 30, 45, 60, 90])
    }

    func testSaysWhyAPickedTimeMoved() {
        XCTAssertNil(QuickWhen.pick.moved(from: at(17), to: at(17), now: at(10)))
        XCTAssertNil(QuickWhen.pick.moved(from: at(17, 2), to: at(17), now: at(10)), "only the 5 minute step")
        XCTAssertNil(QuickWhen.next.moved(from: at(17), to: at(18), now: at(10)))
        XCTAssertEqual(QuickWhen.pick.moved(from: at(17), to: at(18), now: at(10)),
                       "Something is already there, so this is the nearest free time.")
        XCTAssertEqual(QuickWhen.pick.moved(from: at(9), to: at(10), now: at(10)),
                       "That time has passed, so this is the nearest free time.")
    }
}
