import XCTest
@testable import Invictus

/// Wake and sleep times per day: what they mean on the clock, and what follows from them.
/// Days are in January (GMT) unless the test is about the clocks changing.
final class DayTimesTests: XCTestCase {
    private let day = "2027-01-12"
    private func at(_ day: String, _ h: Int, _ m: Int = 0) -> Date { DayKey.date(day: day, hour: h, minute: m)! }

    private func times(_ saved: [String: DayTimes.Saved] = [:]) -> DayTimes {
        DayTimes(saved: saved, usualWake: "08:00", usualSleep: "00:00")
    }

    func testReadsOnlyRealClockTimes() {
        XCTAssertEqual(DayTimes.minutes("08:05"), 485)
        XCTAssertEqual(DayTimes.minutes("00:00"), 0)
        XCTAssertEqual(DayTimes.minutes("23:59"), 1439)
        for bad in [nil, "", "8:05", "24:00", "12:60", "12:5", "ab:cd", "-1:30", "+1:30", "08:00:00", "08:"] {
            XCTAssertNil(DayTimes.minutes(bad), bad ?? "nil")
        }
        XCTAssertEqual(DayTimes.text(485), "08:05")
        XCTAssertEqual(DayTimes.text(0), "00:00")
    }

    func testSetTimesWinOverTheUsualOnes() {
        let book = times([day: .init(wake: "09:30", sleep: nil)])
        XCTAssertEqual(book.wake(day), "09:30")
        XCTAssertEqual(book.sleep(day), "00:00")
        XCTAssertEqual(book.wake("2027-01-13"), "08:00")
        XCTAssertTrue(book.isSet(day))
        XCTAssertFalse(book.isSet("2027-01-13"))
    }

    func testHiddenOnAServerThatSendsNothing() {
        XCTAssertFalse(DayTimes().isSupported)
        XCTAssertNil(DayTimes().wake(day))
        XCTAssertNil(DayTimes().sleepDate(day))
        XCTAssertNil(DayTimes().sleepLine(for: day, now: at(day, 9)))
        XCTAssertTrue(times().isSupported)
        XCTAssertTrue(DayTimes(saved: [day: .init(wake: "08:00")]).isSupported)
    }

    func testBedtimeAfterMidnightIsOnTheNextDate() {
        let next = "2027-01-13"
        XCTAssertEqual(DayTimes.sleepDate(day: day, sleep: "23:30", wake: "08:00"), at(day, 23, 30))
        // 00:30 on the planning day is half past midnight on the 13th.
        XCTAssertEqual(DayTimes.sleepDate(day: day, sleep: "00:30", wake: "08:00"),
                       at(next, 12).addingTimeInterval(-11.5 * 3600))
        XCTAssertEqual(DayTimes.sleepDate(day: day, sleep: "03:55", wake: nil), at(day, 3, 55))
        // Up all night: 05:00 comes round after waking at 08:00 only on the next date.
        XCTAssertEqual(DayTimes.sleepDate(day: day, sleep: "05:00", wake: "08:00"), at(next, 5))
        XCTAssertNil(DayTimes.sleepDate(day: day, sleep: "late", wake: "08:00"))
        XCTAssertEqual(DayTimes.wakeDate(day: day, wake: "09:15"), at(day, 9, 15))
        XCTAssertNil(DayTimes.wakeDate(day: day, wake: nil))
    }

    /// Akash, 28 Dec 2026: a bedtime past midnight is no longer the day he is planning.
    func testABedtimePastMidnightNamesItsOwnDate() {
        // 12 January 2027 is a Tuesday.
        XCTAssertEqual(times([day: .init(sleep: "01:00")]).earlyName(day), "Early Wednesday")
        XCTAssertEqual(times([day: .init(sleep: "01:00")]).earlyName(day, short: true), "Wed")
        XCTAssertEqual(times([day: .init(sleep: "05:00")]).earlyName(day), "Early Wednesday")
        XCTAssertNil(times([day: .init(sleep: "23:30")]).earlyName(day))
        XCTAssertEqual(times().earlyName(day), "Early Wednesday", "00:00 is already the next date")
        XCTAssertNil(DayTimes().earlyName(day))
        let late = times([day: .init(sleep: "01:00")])
        XCTAssertEqual(late.bedLine(day, now: at(day, 21)), "Early Wednesday, 7 Hr of Sleep Tonight")
        XCTAssertEqual(times([day: .init(sleep: "23:00")]).bedLine(day, now: at(day, 21)), "9 Hr of Sleep Tonight")
    }

    func testTimesThatCannotBeSaved() {
        XCTAssertNil(DayTimes.problem(wake: "08:00", sleep: "00:00"))
        XCTAssertNil(DayTimes.problem(wake: "04:00", sleep: nil))
        XCTAssertNotNil(DayTimes.problem(wake: "03:55", sleep: "00:00"))
        XCTAssertNotNil(DayTimes.problem(wake: "08:00", sleep: "08:00"))
    }

    func testHoursOfSleepRunFromOneDayIntoTheNext() {
        XCTAssertEqual(times().sleepMinutes(after: day), 480)
        let late = times([day: .init(sleep: "01:30"), "2027-01-13": .init(wake: "09:00")])
        XCTAssertEqual(late.sleepMinutes(after: day), 450)
        // In bed at 13:00 until 08:00 is not a night.
        XCTAssertNil(times([day: .init(sleep: "13:00")]).sleepMinutes(after: day))
        // Bed at 05:00 and up at 04:30: no sleep at all.
        XCTAssertNil(times([day: .init(sleep: "05:00"), "2027-01-13": .init(wake: "04:30")]).sleepMinutes(after: day))
        // The clocks go forward at 01:00 on 28 March 2027: an hour less.
        XCTAssertEqual(times().sleepMinutes(after: "2027-03-27"), 420)
    }

    func testFromNoonWakeUpIsTomorrows() {
        XCTAssertEqual(DayTimes.wakeDay(on: day, now: at(day, 11, 59)), day)
        XCTAssertEqual(DayTimes.wakeDay(on: day, now: at(day, 12)), "2027-01-13")
        XCTAssertEqual(DayTimes.wakeDay(on: day, now: at(day, 18, 29)), "2027-01-13")
        // Past midnight, and a next day opened the evening before, whose waking is still to come.
        XCTAssertEqual(DayTimes.wakeDay(on: day, now: at(day, 1)), "2027-01-13")
        XCTAssertEqual(DayTimes.wakeDay(on: "2027-01-13", now: at(day, 21)), "2027-01-13")
    }

    func testTheSleepLineNamesTheNight() {
        let tomorrow = "2027-01-13"
        let book = times([day: .init(sleep: "23:30")])
        // Planning tomorrow this evening, and today's own card once he is up: both are tonight, named by
        // the end the card does not show.
        XCTAssertEqual(book.sleepLine(for: tomorrow, now: at(day, 21)), "Bed 23:30 Tonight, 8 Hr 30 Min of Sleep")
        XCTAssertEqual(book.sleepLine(for: day, now: at(day, 9)), "Up 08:00 Tomorrow, 8 Hr 30 Min of Sleep")
        XCTAssertEqual(book.sleepLine(for: tomorrow, now: at(day, 1)), "Bed 23:30 Tonight, 8 Hr 30 Min of Sleep")
        XCTAssertEqual(book.sleepLine(for: day, now: at(day, 6)), "Bed 00:00 Night Before, 8 Hr of Sleep")
        XCTAssertEqual(book.sleepLength(for: day, now: at(day, 9)), "8 Hr 30 Min")
        XCTAssertEqual(DayTimes.lengthText(45), "45 Min")
    }

    func testAsksOnTheMorningOfTheOpenDayUntilAnswered() {
        XCTAssertTrue(DayTimes.asksInMorning(day: day, now: at(day, 8), answered: nil))
        XCTAssertTrue(DayTimes.asksInMorning(day: day, now: at(day, 4), answered: "2027-01-11"))
        XCTAssertFalse(DayTimes.asksInMorning(day: day, now: at(day, 8), answered: day))
        XCTAssertFalse(DayTimes.asksInMorning(day: day, now: at(day, 12), answered: nil))
        // Tomorrow opened the evening before, and yesterday still on show before the wake time.
        XCTAssertFalse(DayTimes.asksInMorning(day: "2027-01-13", now: at(day, 23), answered: nil))
        XCTAssertFalse(DayTimes.asksInMorning(day: "2027-01-11", now: at(day, 7), answered: nil))
    }

    func testUpNowIsNeverStillToCome() {
        XCTAssertEqual(DayTimes.upNow(at(day, 9, 34)), "09:30")
        XCTAssertEqual(DayTimes.upNow(at(day, 9, 35)), "09:35")
        XCTAssertEqual(OpenDay.shown(setting: nil, wake: DayTimes.upNow(at(day, 9, 34)), now: at(day, 9, 34)), day)
    }

    func testBlocksEndingAfterBedNoLongerFit() {
        func item(_ id: String, _ h: Int, _ m: Int = 0, movable: Bool = true) -> DayTimes.Item {
            DayTimes.Item(id: id, start: at(day, h, m), end: at(day, h, m).addingTimeInterval(3600), movable: movable)
        }
        let book = times([day: .init(sleep: "22:00")])
        let items = [item("late", 23), item("over", 21, 30), item("fits", 21), item("fixed", 22, movable: false)]
        XCTAssertEqual(book.overflow(items, day: day, now: at(day, 12)), ["over", "late"])
        // One that is already over is a missed block, not one that has to go.
        XCTAssertEqual(book.overflow(items, day: day, now: at(day, 22, 30)), ["late"])
        XCTAssertEqual(times().overflow(items, day: day, now: at(day, 12)), [])
        XCTAssertNotEqual(book.keepKey("late", day: day), times().keepKey("late", day: day), "a new bedtime asks again")
    }

    func testADayEndsAtFour() {
        XCTAssertNil(DayTimes.problem(wake: "08:00", sleep: "04:00"))
        XCTAssertNil(DayTimes.problem(wake: "08:00", sleep: "23:30"))
        XCTAssertNotNil(DayTimes.problem(wake: "08:00", sleep: "04:05"))
        XCTAssertNotNil(DayTimes.problem(wake: "08:00", sleep: "07:55"))
    }

    /// Up at 08:20 with the day open: a wake time of 10:00 must not bring yesterday back.
    func testALaterWakeTimeKeepsABegunDayOpen() {
        func closes(_ after: String?, before: String? = nil, setting: String? = nil, day: String? = nil) -> Bool {
            DayTimes.wouldClose(day ?? self.day, before: before, after: after, setting: setting, now: at(self.day, 8, 20))
        }
        XCTAssertTrue(closes("10:00"))
        XCTAssertFalse(closes("08:00"))
        XCTAssertFalse(closes(nil, before: "08:00"))
        XCTAssertFalse(closes("10:00", setting: day), "he opened it himself")
        XCTAssertFalse(closes("10:00", before: "09:00"), "it has not begun yet")
        XCTAssertFalse(closes("10:00", day: "2027-01-13"))
    }

    func testOverflowChoicesInWords() {
        XCTAssertEqual(OverflowChoice.options("routine:2027-01-12:Teeth"), [.off, .keep])
        XCTAssertEqual(OverflowChoice.options("5d1f7c3e"), [.tomorrow, .off, .keep])
        XCTAssertEqual(OverflowChoice.suggested("routine:2027-01-12:Teeth"), .off)
        XCTAssertEqual(OverflowChoice.suggested("5d1f7c3e"), .tomorrow)
        XCTAssertEqual(OverflowChoice.confirmTitle([.tomorrow, .tomorrow, .off]), "Move 2, Take 1 Off")
        XCTAssertEqual(OverflowChoice.confirmTitle([.tomorrow, .keep]), "Move 1 Block to Tomorrow")
        XCTAssertEqual(OverflowChoice.confirmTitle([.off, .off]), "Take 2 Blocks Off")
        XCTAssertEqual(OverflowChoice.confirmTitle([.keep]), "Keep It")
        XCTAssertEqual(OverflowChoice.confirmTitle([.keep, .keep]), "Keep Them All")
        XCTAssertEqual(OverflowChoice.doneLine([.tomorrow]), "1 Block Moved to Tomorrow")
        XCTAssertEqual(OverflowChoice.doneLine([.off, .off]), "2 Blocks Taken Off the Day")
        XCTAssertEqual(OverflowChoice.doneLine([.tomorrow, .off]), "1 Moved to Tomorrow, 1 Taken Off")
        XCTAssertNil(OverflowChoice.doneLine([.keep]))
    }

    func testNudgesAnHourBeforeASetBedtimeOnly() {
        let book = times([day: .init(sleep: "00:30"), "2027-01-13": .init(sleep: "23:00"),
                          "2027-01-14": .init(wake: "09:00")])
        let nudges = book.nudges(after: at(day, 9))
        XCTAssertEqual(nudges.map(\.day), [day, "2027-01-13"])
        XCTAssertEqual(nudges.map(\.at), [at(day, 23, 30), at("2027-01-13", 22)])
        XCTAssertEqual(book.nudges(after: at(day, 23, 30)).map(\.day), ["2027-01-13"])
        XCTAssertTrue(times().nudges(after: at(day, 9)).isEmpty)
    }
}
