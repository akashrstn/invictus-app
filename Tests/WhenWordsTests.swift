import XCTest
@testable import Invictus

/// Reading a day, a time and a length out of a typed task, and what the When chips make of them.
final class WhenWordsTests: XCTestCase {
    /// A Tuesday.
    private let today = "2027-01-12"

    private func at(_ h: Int, _ m: Int = 0, days: Int = 0) -> Date {
        DayKey.date(day: DayKey.key(today, addingDays: days), hour: h, minute: m)!
    }

    private func words(_ title: String, day: Int? = nil, evening: Bool = false, _ hour: Int? = nil, _ minute: Int = 0,
                       for minutes: Int? = nil) -> WhenWords {
        WhenWords(title: title, dayOffset: day, evening: evening, hour: hour, minute: minute, minutes: minutes)
    }

    // MARK: - Reading

    func testReadsADayATimeAndALengthAtTheEnd() {
        let cases: [(String, WhenWords)] = [
            ("gym kit 5pm", words("gym kit", 17)),
            ("gym kit 5 pm", words("gym kit", 17)),
            ("gym kit at 5:30pm", words("gym kit", 17, 30)),
            ("gym kit 5.30PM", words("gym kit", 17, 30)),
            ("call mum tomorrow 14:30 20 min", words("call mum", day: 1, 14, 30, for: 20)),
            ("call mum 20min tomorrow at 14:30", words("call mum", day: 1, 14, 30, for: 20)),
            ("call mum, tomorrow", words("call mum", day: 1)),
            ("Call mum - tomorrow morning", words("Call mum", day: 1)),
            ("email tutor tonight", words("email tutor", day: 0, evening: true)),
            ("email tutor this evening", words("email tutor", day: 0, evening: true)),
            ("email tutor tonight 7:30", words("email tutor", day: 0, evening: true, 19, 30)),
            ("film tomorrow night 8pm", words("film", day: 1, evening: true, 20)),
            ("post parcel today", words("post parcel", day: 0)),
            ("tidy desk for 45 minutes", words("tidy desk", for: 45)),
            ("tidy desk 1.5 hours", words("tidy desk", for: 90)),
            ("tidy desk 1 hour 30 min", words("tidy desk", for: 90)),
            ("tidy desk 1h30 9am", words("tidy desk", 9, for: 90)),
            ("Tomorrow: call mum", words("call mum", day: 1)),
            ("tomorrow call mum 5pm", words("call mum", day: 1, 17)),
            ("5pm gym kit", words("gym kit", 17)),
            ("email tutor on friday 5pm", words("email tutor", day: 3, 17)),
            ("email tutor tuesday", words("email tutor", day: 7)),
            ("call  mum\ntomorrow", words("call mum", day: 1)),
            ("midnight snack 12am", words("midnight snack", 0)),
            ("lunch 12pm", words("lunch", 12)),
            ("buy 3 apples at 5pm", words("buy 3 apples", 17)),
            ("read chapter 2 20min", words("read chapter 2", for: 20)),
            // Not dates.
            ("buy 1/2 pint of milk tomorrow", words("buy 1/2 pint of milk", day: 1)),
            ("plan the May ball 5pm", words("plan the May ball", 17)),
            ("march 40 lengths 5pm", words("march 40 lengths", 17)),
        ]
        for (text, expected) in cases {
            XCTAssertEqual(WhenWords.read(text, today: today), expected, text)
        }
    }

    func testFalseFriendsStayAsTyped() {
        let cases = [
            "read chapter 5", "2 min noodles recipe", "tomorrowland", "MECH0023 coursework", "7 eggs",
            "buy 3 apples at 5", "tomorrow's lecture notes", "30 min run", "friday prayer", "Friday prayer 1pm",
            "boil eggs 2 min", "book a 300 min pass", "section 25:70", "flight BA5pm2", "run 5km", "13pm", "",
            "tomorrow", "tomorrow 5pm", "- 5pm",
            // A deadline, a range, a repeat, an offset or two answers: not when to do it.
            "hand in report by 5pm", "hand in report by friday", "clothes for tomorrow", "gym 5pm to 6pm", "gym 5-6pm",
            "stretch every monday", "report next friday", "leave in 20 min", "gym 5pm 6pm", "call mum today or tomorrow",
            "book tomorrow train 5pm", "email tutor fri 5pm", "shops black friday", "film tonight 9am", "gym 5 pm then 7pm",
            // A date he wrote out: the time alone would land on the wrong day.
            "dentist 5 jan 14:30", "exam 12 january 9am", "dentist 05/01 14:30", "dentist jan 5th 2pm",
            "dentist on 5th of January at 14:30", "dentist 5jan 14:30", "14:30 dentist 5/1/27", "party sat 3 may 8pm",
        ]
        for text in cases { XCTAssertNil(WhenWords.read(text, today: today), text) }
    }

    func testNoWordIsLost() {
        // Every word is in the title or in what was read; nothing else goes.
        let read = WhenWords.read("Email Dr Example, re: lab 3 (draft) tomorrow 14:30", today: today)
        XCTAssertEqual(read?.title, "Email Dr Example, re: lab 3 (draft)")
    }

    // MARK: - The chips

    private func draft(_ text: String, now: Date) -> WhenDraft {
        var draft = WhenDraft(now: now)
        draft.typed(text, today: today, now: now)
        return draft
    }

    func testWordsSetTheChips() {
        let now = at(10)
        XCTAssertEqual(draft("gym kit", now: now).when, .none)
        XCTAssertEqual(draft("gym kit today", now: now).when, .next)
        XCTAssertEqual(draft("gym kit tonight", now: now).when, .later)
        XCTAssertEqual(draft("gym kit tomorrow", now: now).when, .tomorrow)
        let timed = draft("gym kit tomorrow 14:30 20 min", now: now)
        XCTAssertEqual(timed.when, .pick)
        XCTAssertEqual(timed.picked, at(14, 30, days: 1))
        XCTAssertEqual(timed.minutes, 20)
        XCTAssertEqual(draft("film tomorrow evening", now: now).picked, at(18, days: 1))
        let friday = draft("email tutor friday", now: now)
        XCTAssertEqual(friday.when, .pick)
        XCTAssertEqual(friday.picked, at(9, days: 3))
    }

    func testATimeThatHasGoneMeansTomorrow() {
        XCTAssertEqual(draft("gym kit 5pm", now: at(10)).picked, at(17))
        XCTAssertEqual(draft("gym kit 5pm", now: at(18)).picked, at(17, days: 1))
        XCTAssertEqual(draft("gym kit today 5pm", now: at(18)).picked, at(17), "he said today; it lands in the nearest free time")
        // The day he opened the evening before: its 5pm has not gone.
        XCTAssertEqual(draft("gym kit 5pm", now: at(22, days: -1)).picked, at(17))
    }

    func testDeletingTheWordsPutsTheChipsBack() {
        var draft = draft("gym kit 5pm 45 min", now: at(10))
        draft.typed("gym kit", today: today, now: at(10))
        XCTAssertEqual(draft.when, .none)
        XCTAssertEqual(draft.minutes, WhenDraft.usualMinutes)
    }

    func testTheChipsHoldWhileHeIsStillTypingTheTime() {
        var draft = draft("call mum tomorrow", now: at(10))
        for text in ["call mum tomorrow 1", "call mum tomorrow 14", "call mum tomorrow 14:3"] {
            draft.typed(text, today: today, now: at(10))
            XCTAssertEqual(draft.when, .tomorrow, text)
            XCTAssertTrue(draft.isHeld, text)
        }
        draft.typed("call mum tomorrow 14:30", today: today, now: at(10))
        XCTAssertFalse(draft.isHeld)
        XCTAssertEqual(draft.picked, at(14, 30, days: 1))
        // He stops at something that is not a time: every word is in the title again.
        draft.typed("call mum tomorrow 14:30 about", today: today, now: at(10))
        draft.settle(today: today, now: at(10))
        XCTAssertEqual(draft.when, .none)
        XCTAssertEqual(draft.title(for: "call mum tomorrow 14:30 about"), "call mum tomorrow 14:30 about")
    }

    func testAChipHeTapsWins() {
        var draft = draft("gym kit tomorrow", now: at(10))
        draft.choose(.later, today: today, now: at(10))
        draft.typed("gym kits tomorrow", today: today, now: at(10))
        XCTAssertEqual(draft.when, .later)
        XCTAssertEqual(draft.title(for: "gym kits tomorrow"), "gym kits")
        // No time is the task just as he typed it.
        draft.choose(.none, today: today, now: at(10))
        XCTAssertEqual(draft.title(for: "gym kits tomorrow"), "gym kits tomorrow")
        XCTAssertFalse(draft.shortensTitle)
    }

    func testTomorrowAndATypedTimeWorkInEitherOrder() {
        var typedFirst = draft("gym kit 5pm", now: at(10))
        typedFirst.choose(.tomorrow, today: today, now: at(10))
        XCTAssertEqual(typedFirst.picked, at(17, days: 1))
        XCTAssertEqual(typedFirst.when, .pick)

        var tappedFirst = WhenDraft(now: at(10))
        tappedFirst.choose(.tomorrow, today: today, now: at(10))
        tappedFirst.typed("gym kit 5pm", today: today, now: at(10))
        XCTAssertEqual(tappedFirst.picked, at(17, days: 1))
        XCTAssertEqual(tappedFirst.when, .pick)
    }

    func testKeepAsTyped() {
        var draft = draft("watch news tonight 20 min", now: at(10))
        draft.keepAsTyped()
        XCTAssertEqual(draft.when, .none)
        XCTAssertEqual(draft.minutes, WhenDraft.usualMinutes)
        draft.choose(.next, today: today, now: at(10))
        draft.typed("watch news tonight 20 min.", today: today, now: at(10))
        XCTAssertEqual(draft.title(for: "watch news tonight 20 min."), "watch news tonight 20 min.")
        XCTAssertEqual(draft.when, .next)
    }

    func testAfterAddingAChipStaysAndWordsGo() {
        var byWords = draft("gym kit tomorrow 20 min", now: at(10))
        byWords.added()
        byWords.typed("", today: today, now: at(10))
        XCTAssertEqual(byWords.when, .none)
        XCTAssertEqual(byWords.minutes, WhenDraft.usualMinutes)

        var byHand = WhenDraft(now: at(10))
        byHand.choose(.tomorrow, today: today, now: at(10))
        byHand.choose(minutes: 15)
        byHand.typed("gym kit", today: today, now: at(10))
        byHand.added()
        XCTAssertEqual(byHand.when, .tomorrow)
        XCTAssertEqual(byHand.minutes, 15)
    }
}
