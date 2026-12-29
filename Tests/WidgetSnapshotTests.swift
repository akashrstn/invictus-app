import SwiftUI
import XCTest
import SwiftData
@testable import Invictus

/// The home screen widget's data: the current and next block picked from the day at a moment,
/// written as JSON and read back.
@MainActor
final class WidgetSnapshotTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Int) -> Date { base.addingTimeInterval(TimeInterval(minutes * 60)) }

    private func item(_ title: String, _ from: Int, _ to: Int, hex: String = "#E3175B",
                      step: String? = nil) -> WidgetSnapshot.Item {
        WidgetSnapshot.Item(title: title, start: at(from), end: at(to), areaHex: hex, firstStep: step)
    }

    private var day: [WidgetSnapshot.Item] {
        [
            item("Porridge", 0, 30, hex: "#A39B92"),
            item("Module A: read chapter 2", 60, 150, step: "Open the book at page 31"),
            item("Shift at Example Cafe", 180, 480, hex: "#A39B92"),
        ]
    }

    func testFreeAtLeavesOutRoutines() {
        let now = at(0)
        func one(_ title: String, _ from: Int, _ to: Int, _ place: String) -> WidgetSnapshot.Item {
            var item = item(title, from, to); item.place = place; return item
        }
        let snapshot = WidgetSnapshot.make(items: [one("Lab", 10, 60, "ABCD0001"), one("Teeth", 90, 95, "Routine")], at: now)
        XCTAssertEqual(snapshot.beforeFree(at: now).map(\.title), ["Lab"])
        XCTAssertTrue(snapshot.beforeFree(at: at(61)).isEmpty)
    }

    func testCurrentAndNextDuringABlock() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(90))
        XCTAssertEqual(snapshot.current?.title, "Module A: read chapter 2")
        XCTAssertEqual(snapshot.current?.firstStep, "Open the book at page 31")
        XCTAssertEqual(snapshot.next?.title, "Shift at Example Cafe")
        XCTAssertEqual(snapshot.writtenAt, at(90))
    }

    /// Written at 00:10 (porridge on), the snapshot still knows the shift once Module A is over:
    /// the widget no longer goes blank after the next block ends.
    func testTheWholeDayStaysKnownLongAfterWriting() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(10))
        let shown = snapshot.shown(at: at(200))
        XCTAssertEqual(shown.now?.title, "Shift at Example Cafe")
        XCTAssertNil(shown.next)
        XCTAssertEqual(snapshot.shown(at: at(160)).next?.title, "Shift at Example Cafe")
        XCTAssertTrue(snapshot.changeDates(after: at(10)).contains(at(480)))
    }

    func testNothingCurrentInAGap() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(40))
        XCTAssertNil(snapshot.current)
        XCTAssertEqual(snapshot.next?.title, "Module A: read chapter 2")
    }

    func testTheOrderGivenDoesNotMatter() {
        let snapshot = WidgetSnapshot.make(items: day.reversed(), at: at(10))
        XCTAssertEqual(snapshot.current?.title, "Porridge")
        XCTAssertEqual(snapshot.next?.title, "Module A: read chapter 2")
    }

    func testAfterTheLastBlock() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(500))
        XCTAssertNil(snapshot.current)
        XCTAssertNil(snapshot.next)
    }

    func testAnEndIsNotCurrent() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(150))
        XCTAssertNil(snapshot.current)
        XCTAssertEqual(snapshot.next?.title, "Shift at Example Cafe")
    }

    /// Module A was started: it stays on past its end for 3 hours, as in the app.
    func testAStartedBlockStaysWhileItRunsOver() {
        var items = day
        items[1].started = true
        let snapshot = WidgetSnapshot.make(items: items, at: at(90))
        XCTAssertEqual(snapshot.shown(at: at(160)).now?.title, "Module A: read chapter 2")
        XCTAssertEqual(snapshot.shown(at: at(200)).now?.title, "Module A: read chapter 2")
        XCTAssertEqual(snapshot.shown(at: at(330)).now?.title, "Shift at Example Cafe", "3 hours on he has forgotten it")
        XCTAssertEqual(snapshot.changeDates(after: at(90)), [at(150), at(180), at(330), at(480)])
        XCTAssertEqual(WidgetSnapshot.make(items: items, at: at(160)).current?.title, "Module A: read chapter 2")
    }

    /// Email at 150 and Reading at 165 wait behind Module A: next is Email, as in Today's list.
    func testTheBlockWaitingBehindIsNext() {
        var items = day
        items[1].started = true
        items += [item("Email", 150, 165), item("Reading", 165, 178)]
        let snapshot = WidgetSnapshot.make(items: items, at: at(152))
        XCTAssertEqual(snapshot.next?.title, "Email")
        XCTAssertEqual(snapshot.shown(at: at(160)).next?.title, "Email")
        XCTAssertEqual(snapshot.shown(at: at(170)).next?.title, "Reading")
        XCTAssertEqual(snapshot.shown(at: at(179)).next?.title, "Shift at Example Cafe")
    }

    func testTheTimersBlockHasTheTimersTimes() {
        let block = Block(id: "g", day: "2027-01-15", startAt: ISOTime.string(from: at(60)), endAt: ISOTime.string(from: at(120)),
                          title: "Gym", kind: "health", state: Block.stateStarted)
        let timer = FocusTimerState(id: "t", blockId: "g", title: "Gym", firstStep: nil, area: "free", areaHex: "#3FAFF3",
                                    startedAt: at(10), plannedMinutes: 60, extendedMinutes: 25)
        let item = WidgetSync.items(from: [block], timer: timer).first
        XCTAssertEqual(item?.start, at(10))
        XCTAssertEqual(item?.end, at(95))
        XCTAssertEqual(item?.started, true)
    }

    func testAFixedBlockIsNeverRunningOver() {
        let shift = Block(id: "s", day: "2027-01-15", startAt: ISOTime.string(from: at(60)), endAt: ISOTime.string(from: at(120)),
                          title: "Shift", kind: "fixed", state: Block.stateStarted)
        XCTAssertEqual(WidgetSync.items(from: [shift]).count, 1)
        XCTAssertNil(WidgetSync.items(from: [shift]).first?.started)
    }

    /// The widget redraws at later moments from the same snapshot: the next block becomes now.
    func testWhatTheWidgetShowsLater() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(90))
        let later = snapshot.shown(at: at(200))
        XCTAssertEqual(later.now?.title, "Shift at Example Cafe")
        XCTAssertNil(later.next)
        let same = snapshot.shown(at: at(100))
        XCTAssertEqual(same.now?.title, "Module A: read chapter 2")
        XCTAssertEqual(same.next?.title, "Shift at Example Cafe")
        XCTAssertEqual(snapshot.changeDates(after: at(90)), [at(150), at(180), at(480)])
    }

    func testWhatFollowsHasTheFreeTimeInIt() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(90))
        let rows = snapshot.following(at: at(90), limit: 3)
        XCTAssertEqual(rows.map { $0.item?.title }, [nil, "Shift at Example Cafe"])
        XCTAssertEqual(rows.first?.minutes, 30)
        XCTAssertEqual(snapshot.following(at: at(90), limit: 3, showsFree: false).count, 1)
        // Between blocks the free time is what he is in, so the next block leads.
        XCTAssertEqual(snapshot.following(at: at(155), limit: 3).map { $0.item?.title }, ["Shift at Example Cafe"])
        XCTAssertEqual(snapshot.left(at: at(90)).count, 2)
        XCTAssertEqual(snapshot.left(at: at(155)).count, 1)
    }

    func testTheRulerHasDoneBlocksButNotThoseOffTheDay() throws {
        func block(_ id: String, _ from: Int, _ state: String) -> Block {
            Block(id: id, day: "2027-01-15", startAt: ISOTime.string(from: at(from)), endAt: ISOTime.string(from: at(from + 30)),
                  title: id, kind: "study", state: state)
        }
        let blocks = [block("a", 0, "done"), block("b", 60, "not_needed"), block("c", 120, "planned"), block("d", 3000, "planned")]
        let spans = WidgetSync.ruler(from: blocks, timer: nil, now: at(90))
        XCTAssertEqual(spans.map(\.start), [at(0), at(120)])
        XCTAssertEqual(WidgetRuler.range(spans, date: at(90)).step * Double(WidgetRuler.count), 8 * 3600, accuracy: 0.001, "a short day is not stretched")
    }

    func testFocusBuildsUpDayByDay() throws {
        func block(_ id: String, _ kind: String, _ state: String) -> Block {
            Block(id: id, day: "2027-01-15", startAt: ISOTime.string(from: at(0)), endAt: ISOTime.string(from: at(45)), title: id, kind: kind, state: state)
        }
        let today = WidgetDay.start(of: at(0)), yesterday = try XCTUnwrap(WidgetDay.calendar.date(byAdding: .day, value: -1, to: today))
        let before = [WidgetSnapshot.FocusDay(day: yesterday, minutes: 30), WidgetSnapshot.FocusDay(day: today, minutes: 500)]
        let focus = WidgetSync.focus(from: [block("a", "study", "done"), block("b", "health", "done"), block("c", "study", "planned")],
                                     timer: nil, now: at(60), before: before)
        XCTAssertEqual(focus, [WidgetSnapshot.FocusDay(day: yesterday, minutes: 30), WidgetSnapshot.FocusDay(day: today, minutes: 45)])
        var snapshot = WidgetSnapshot.make(items: [], at: at(60))
        snapshot.focus = focus
        XCTAssertEqual(snapshot.focusToday(at: at(60)), 45)
        let weekday = (WidgetDay.calendar.component(.weekday, from: today) + 5) % 7
        XCTAssertEqual(snapshot.focusWeek(at: at(60))[weekday], 45)
        XCTAssertEqual(snapshot.focusWeek(at: at(60) + 7 * 86400).reduce(0, +), 0, "last week is not this week")
    }

    func testTheGoalIsTheNearestDeadlineWithCards() {
        var rows = PlannerRows()
        func card(_ id: String, _ lane: String, _ col: String) { rows.chunks[id] = PlannerRows.Card(id: id, boardId: "education", laneId: lane, title: id, col: col) }
        card("1", "m1", "done"); card("2", "m1", "todo"); card("3", "m1", "doing"); card("4", "m2", "todo")
        rows.deadlines = ["x": PlannerRows.Deadline(id: "x", title: "One Card Only", dueDay: "2027-01-16", laneId: "m2"),
                          "y": PlannerRows.Deadline(id: "y", title: "Exam", dueDay: "2027-01-20", laneId: "m1"),
                          "z": PlannerRows.Deadline(id: "z", title: "Met", dueDay: "2027-01-17", laneId: "m1", doneAt: "2027-01-10")]
        let goal = WidgetSync.goal(from: rows, now: at(0))
        XCTAssertEqual(goal?.title, "Exam")
        XCTAssertEqual(goal?.done, 1)
        XCTAssertEqual(goal?.total, 3)
    }

    func testLeaveByIsOnlyForFixedTimes() {
        var early = WidgetSnapshot.Item(title: "Read", start: at(30), end: at(60), areaHex: "#FFFFFF")
        var lab = WidgetSnapshot.Item(title: "Lab", start: at(120), end: at(180), areaHex: "#FFFFFF")
        lab.fixed = true
        early.fixed = nil
        let leaving = WidgetSnapshot.make(items: [early, lab], at: at(0)).leaving(at: at(0), travel: 30)
        XCTAssertEqual(leaving?.item.title, "Lab")
        XCTAssertEqual(leaving?.by, at(90))
    }

    func testTheUsualDayLeavesOutTodayAndEmptyDays() {
        var snapshot = WidgetSnapshot.make(items: [], at: at(0))
        XCTAssertNil(snapshot.usualFocus(at: at(0)))
        let today = WidgetDay.start(of: at(0))
        snapshot.focus = [(-3, 60), (-2, 0), (-1, 93), (0, 600)].map { WidgetSnapshot.FocusDay(day: today.addingTimeInterval($0.0 * 86400), minutes: $0.1) }
        XCTAssertEqual(snapshot.usualFocus(at: at(0)), 75)
    }

    func testThePaceToADeadline() {
        func pace(_ left: Int, _ days: Double) -> String {
            WidgetSnapshot.Goal(title: "Exam", due: WidgetDay.start(of: at(0)).addingTimeInterval(days * 86400), done: 2, total: 2 + left).pace(from: at(0))
        }
        XCTAssertEqual(pace(12, 15), "One a day gets you there 3 days early.")
        XCTAssertEqual(pace(4, 5), "One a day gets you there 1 day early.")
        XCTAssertEqual(pace(5, 5), "One a day gets you there in time.")
        XCTAssertEqual(pace(11, 5), "3 a day gets you there in time.")
        XCTAssertEqual(pace(1, 0), "It is today. Do what matters most.")
        XCTAssertEqual(pace(0, 3), "Every card is done.")
    }

    func testTheBarOfNextUp() {
        let block = item("A", 10, 40), after = item("B", 70, 90)
        let waiting = NextBar(block: block, after: after, isOn: false, date: at(0))
        XCTAssertEqual(waiting.from, 10.0 / 70, accuracy: 0.001)
        XCTAssertEqual(waiting.width, 30.0 / 70, accuracy: 0.001)
        XCTAssertEqual(NextBar(block: block, after: item("C", 5, 20), isOn: false, date: at(20)).width, 1, accuracy: 0.001, "it never runs out of its bar")
        XCTAssertEqual(NextBar(block: block, after: nil, isOn: true, date: at(25)).width, 0.5, accuracy: 0.001)
        XCTAssertEqual(NextBar(block: block, after: nil, isOn: true, date: at(60)).width, 1, accuracy: 0.001)
    }

    func testFreeAtShowsThreeBlocksAtMostInsideItsFrame() {
        for count in 1...6 {
            let rows = FreeRow.rows((0..<count).map { item("\($0)", $0 * 60, $0 * 60 + ($0 == 0 ? 5 : 55)) }, at: at(0))
            XCTAssertEqual(rows.count, count > 3 ? 2 : count)
            XCTAssertEqual(rows.last.map { $0.y + $0.height } ?? 0, count > 3 ? 138 : 156, accuracy: 0.001)
        }
    }

    func testTheWayHasOneSpotForEachCardInsideThePicture() {
        for count in [2, 8, 24] {
            let spots = PathWay.spots(count)
            XCTAssertEqual(spots.count, count)
            XCTAssertTrue(spots.allSatisfy { (0...364).contains($0.x) && (0...170).contains($0.y) })
        }
    }

    /// His first page over one day: work until 19:00, then none of it.
    func testTheFourPlacesFollowTheDay() throws {
        func at(_ hour: Int, _ minute: Int = 0) throws -> Date { try XCTUnwrap(DayKey.date(day: "2027-01-14", hour: hour, minute: minute)) }
        func one(_ title: String, _ from: Date, _ minutes: Double, _ area: String) -> WidgetSnapshot.Item {
            WidgetSnapshot.Item(title: title, start: from, end: from.addingTimeInterval(minutes * 60), areaHex: "#FFFFFF", area: area)
        }
        let morning = try at(9)
        var lab = one("Lab", try at(15), 60, "neutral")
        lab.fixed = true
        var day = WidgetSnapshot.make(items: [one("Read", try at(10), 60, "education"), lab, one("Late Work", try at(19, 30), 60, "education")], at: morning)
        day.goal = WidgetSnapshot.Goal(title: "Exam", due: WidgetDay.start(of: morning).addingTimeInterval(5 * 86400), done: 1, total: 4)
        day.more = WidgetSnapshot.More(meals: [WidgetSnapshot.Meal(slot: "Lunch", at: try at(13), name: "Soup", note: "")])
        func page(_ snapshot: WidgetSnapshot?, _ date: Date) -> [HomeWidget] {
            [HomePlace.top, .left, .right, .bottom].map { $0.widget(snapshot, at: date, travel: 30, book: "A", pages: 9) }
        }
        XCTAssertEqual(page(day, morning), [.next, .free, .meal, .path])
        XCTAssertEqual(page(day, try at(13, 40)), [.next, .free, .meal, .leave(travel: 30)])
        XCTAssertEqual(page(day, try at(14)), [.next, .free, .petals, .leave(travel: 30)])
        XCTAssertEqual(page(day, try at(19)), [.rest, .tomorrow, .petals, .reading(book: "A", pages: 9)])
        XCTAssertNil(day.withoutWork().left(at: try at(19)).first { $0.title == "Late Work" })
        let climbing = WidgetSnapshot.make(items: [one("Climbing", try at(20), 60, "adventures")], at: morning)
        XCTAssertEqual(page(climbing, try at(19))[0], .next, "his own evening plans keep their Start")
        XCTAssertEqual(page(climbing, morning)[3], .reading(book: "A", pages: 9), "no deadline: the book")
        day.more?.back = WidgetSnapshot.Back(day: WidgetDay.start(of: morning), step: "Open it")
        XCTAssertEqual(page(day, morning)[0], .back)
        day.ruler = [WidgetSnapshot.Span(start: morning, end: morning, hex: "#FFFFFF", done: true)]
        XCTAssertEqual(page(day, morning)[0], .next, "he has begun")
    }

    func testDoneTodayCountsOnlyWhatIsDone() {
        var snapshot = WidgetSnapshot.make(items: [], at: at(0))
        snapshot.ruler = [WidgetSnapshot.Span(start: at(60), end: at(90), hex: "#FFFFFF", done: true, area: "interests"),
                          WidgetSnapshot.Span(start: at(0), end: at(30), hex: "#FFFFFF", done: true, area: "education"),
                          WidgetSnapshot.Span(start: at(100), end: at(130), hex: "#FFFFFF", done: false, area: "education")]
        XCTAssertEqual(snapshot.doneToday(at: at(200)), ["education", "interests"])
        XCTAssertEqual(snapshot.doneToday(at: at(0) + 2 * 86400), [])
    }

    func testWhatThePagesTakeFromThePlanner() throws {
        var rows = PlannerRows()
        rows.lanes = ["r": PlannerRows.Lane(id: "r", boardId: "interests", title: "Reading"), "l": PlannerRows.Lane(id: "l", boardId: "interests", title: "Learning")]
        func card(_ id: String, _ board: String, _ lane: String?, _ title: String, _ col: String, _ rank: String) {
            rows.chunks[id] = PlannerRows.Card(id: id, boardId: board, laneId: lane, title: title, col: col, sortRank: rank)
        }
        card("1", "interests", "r", "Up Next (Writer)", "todo", "a")
        card("2", "interests", "r", "Example Book (Writer)", "doing", "b")
        card("3", "interests", "l", "Example Course: do the next lesson", "todo", "a")
        card("4", "adventures", nil, "Climbing", "todo", "a")
        card("5", "adventures", nil, "Done Already", "done", "b")
        let now = try XCTUnwrap(DayKey.date(day: "2027-01-14", hour: 9, minute: 0))
        func meal(_ slot: String, _ at: String, _ state: String) -> PlannedMeal {
            PlannedMeal(id: slot, day: "2027-01-14", slot: slot, at: at, recipe: "Soup", source: "leftover", state: state)
        }
        var meals = MealsPayload.empty
        meals.days = [MealDay(day: "2027-01-14", meals: [meal("breakfast", "09:30", "ate"), meal("lunch", "13:00", "planned")])]
        let slot = GymSlot(key: "a", options: ["Row"], sets: 3, repsLow: 6, repsHigh: 8)
        let gym = GymPayload(splits: [GymSplit(id: "a", name: "Day A", groups: [GymGroup(name: "Back", slots: [slot, slot])])], exercises: [:],
                             todaySplit: nil, tomorrowSplit: "Day A", session: nil)
        let more = WidgetSync.more(rows: rows, meals: meals, gym: gym, dates: [SpecialDate(date: "2027-01-15", title: "Birthday")], restart: nil, blocks: [], now: now)
        XCTAssertEqual(more.book, "Example Book")
        XCTAssertEqual(more.lessons, [WidgetSnapshot.Lesson(name: "Example Course", step: "Do the next lesson.")])
        XCTAssertEqual(more.ideas, ["Climbing"])
        XCTAssertEqual(more.meals.map(\.slot), ["Lunch"])
        XCTAssertEqual(more.gym?.others, 1)
        var snapshot = WidgetSnapshot.make(items: [], at: now)
        snapshot.more = more
        XCTAssertEqual(more.gym?.day, snapshot.dayAhead(1, from: now))
        XCTAssertEqual(more.dates.first?.day, snapshot.dayAhead(1, from: now))
        XCTAssertEqual(WidgetSync.plain("Coursework (40%, by (noon))"), "Coursework")
        XCTAssertNil(WidgetSnapshot.daily([String](), at: now))
        XCTAssertEqual(Set((0..<3).map { WidgetSnapshot.daily(["a", "b", "c"], at: now.addingTimeInterval(Double($0) * 86400)) }).count, 3)
    }

    func testDrawnPathsAreRead() {
        XCTAssertEqual(Path(svg: "M10 20h30v-5H12z").boundingRect, CGRect(x: 10, y: 15, width: 30, height: 5))
        XCTAssertEqual(Path(svg: "M0-6l.5.5L0-47").boundingRect, CGRect(x: 0, y: -47, width: 0.5, height: 41.5))
        XCTAssertEqual(Path(svg: "M0 0c0 0 10 0 10 10s0 10 10 10").currentPoint, CGPoint(x: 20, y: 20))
    }

    func testPagesReadStayInsideTheBook() {
        var log = ReadingLog()
        log.read(-5, of: "A", pages: 100, at: at(0))
        XCTAssertEqual(log.books["A"]?.page, 0)
        XCTAssertNil(log.books["A"]?.began)
        log.read(25, of: "A", pages: 100, at: at(0))
        XCTAssertNil(log.books["A"]?.finishDay(pages: 100, at: at(0)), "one day is no pace yet")
        log.read(25, of: "A", pages: 100, at: at(0) + 86400)
        let book = log.books["A"]
        XCTAssertEqual(book?.finishDay(pages: 100, at: at(0) + 86400), WidgetDay.calendar.date(byAdding: .day, value: 3, to: WidgetDay.start(of: at(0))))
        log.read(500, of: "A", pages: 100, at: at(0) + 86400)
        XCTAssertEqual(log.books["A"]?.page, 100)
        log.read(0, of: "A", pages: 100, at: at(0) + 86400)
        log.read(0, of: "A", pages: 100, at: at(0) + 86400)
        XCTAssertEqual(log.books["A"]?.page, 50, "the last tap is taken back, once")
    }

    /// His day runs from 04:00: a block at 00:30 is still tonight's.
    func testTheWidgetsDayTurnsAtFour() throws {
        func at(_ text: String) throws -> Date { try XCTUnwrap(ISOTime.parse(text)) }
        let evening = try at("2027-01-12T23:00:00Z")
        XCTAssertEqual(WidgetDay.days(from: evening, to: try at("2027-01-13T00:30:00Z")), 0)
        XCTAssertEqual(WidgetDay.days(from: evening, to: try at("2027-01-13T04:00:00Z")), 1)
        XCTAssertEqual(WidgetDay.turns(after: evening), [try at("2027-01-13T04:00:00Z"), try at("2027-01-14T04:00:00Z")])
        XCTAssertEqual(WidgetDay.turns(after: try at("2027-01-13T02:00:00Z")).first, try at("2027-01-13T04:00:00Z"))
        XCTAssertEqual(WidgetDay.turns(after: try at("2027-07-01T10:00:00Z")).first, try at("2027-07-02T03:00:00Z"), "summer time")
    }

    func testTheWidgetKnowsOnlyTheDaysItWasToldAbout() throws {
        func at(_ text: String) throws -> Date { try XCTUnwrap(ISOTime.parse(text)) }
        let block = WidgetSnapshot.Item(title: "Module A", start: try at("2027-01-13T09:00:00Z"),
                                        end: try at("2027-01-13T10:00:00Z"), areaHex: "#E3175B", firstStep: nil)
        let snapshot = WidgetSnapshot.make(items: [block], at: try at("2027-01-12T21:00:00Z"))
        XCTAssertTrue(snapshot.knowsDay(of: try at("2027-01-13T02:00:00Z")), "still the day it was written")
        XCTAssertTrue(snapshot.knowsDay(of: try at("2027-01-13T12:00:00Z")), "it holds a block of that day")
        XCTAssertFalse(snapshot.knowsDay(of: try at("2027-01-14T12:00:00Z")))
    }

    func testJSONRoundTripThroughAFile() throws {
        let snapshot = WidgetSnapshot.make(items: day, at: at(90))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(WidgetSnapshotStore.fileName)
        XCTAssertTrue(WidgetSnapshotStore.write(snapshot, to: file))
        XCTAssertEqual(WidgetSnapshotStore.read(from: file), snapshot)
        XCTAssertNil(WidgetSnapshotStore.read(from: folder.appendingPathComponent("missing.json")))
    }

    func testBlocksToItemsSkipFinishedAndKeepTomorrow() throws {
        let blocks = [
            Block(id: "1", day: "2027-01-12", startAt: "2027-01-12T07:00:00Z", endAt: "2027-01-12T07:30:00Z",
                  title: "Porridge", kind: "health", linkType: "recipe", state: "done"),
            Block(id: "2", day: "2027-01-12", startAt: "2027-01-12T08:00:00Z", endAt: "2027-01-12T09:30:00Z",
                  title: "Module A: read chapter 2", kind: "study", firstStep: "Open the book at page 31"),
            Block(id: "3", day: "2027-01-12", startAt: "2027-01-12T10:00:00Z", endAt: "2027-01-12T15:00:00Z",
                  title: "Shift at Example Cafe", kind: "fixed", state: "not_needed"),
            Block(id: "4", day: "2027-01-12", startAt: "bad", endAt: "bad", title: "No times", kind: "free"),
            Block(id: "5", day: "2027-01-13", startAt: "2027-01-13T08:00:00Z", endAt: "2027-01-13T09:00:00Z",
                  title: "Tomorrow", kind: "life"),
        ]
        let items = WidgetSync.items(from: blocks)
        XCTAssertEqual(items.map { $0.title }, ["Module A: read chapter 2", "Tomorrow"])
        XCTAssertEqual(items.first?.areaHex, Tokens.Hex.education)
        XCTAssertEqual(items.first?.firstStep, "Open the book at page 31")

        // Written this evening and never again: tomorrow morning is still right.
        let evening = try XCTUnwrap(ISOTime.parse("2027-01-12T21:00:00Z"))
        let morning = try XCTUnwrap(ISOTime.parse("2027-01-13T08:10:00Z"))
        let snapshot = WidgetSnapshot.make(items: items, at: evening)
        XCTAssertNil(snapshot.current)
        XCTAssertEqual(snapshot.next?.title, "Tomorrow")
        XCTAssertEqual(snapshot.later?.map { $0.title }, ["Tomorrow"], "today's past blocks are left out")
        XCTAssertEqual(snapshot.shown(at: morning).now?.title, "Tomorrow")
    }
}
