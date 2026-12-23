import XCTest
import UserNotifications
import SwiftData
@testable import Invictus

// Local notifications: the plan is a pure function of the cached blocks and the time.
// 2027-01-12 08:00 UTC is 08:00 in London (GMT in January).

private final class FakeCenter: NotificationCenterClient {
    var calls: [String] = []
    var requests: [UNNotificationRequest] = []
    var categories: Set<UNNotificationCategory> = []
    var authorizationOptions: [UNAuthorizationOptions] = []

    func removeAllPending() { calls.append("removeAll") }
    func add(_ request: UNNotificationRequest) {
        calls.append("add")
        requests.append(request)
    }
    func setCategories(_ categories: Set<UNNotificationCategory>) {
        calls.append("categories")
        self.categories = categories
    }
    func requestAuthorization(options: UNAuthorizationOptions) {
        calls.append("authorize")
        authorizationOptions.append(options)
    }
}

@MainActor
final class NotificationPlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_799_740_800)
    private let calendar = DayKey.calendar

    /// A planned block starting `minutes` after `now`, 30 minutes long.
    private func block(_ index: Int, startsIn minutes: Int, firstStep: String? = nil,
                       state: String = Block.statePlanned) -> Block {
        let start = now.addingTimeInterval(TimeInterval(minutes * 60))
        return Block(id: "b\(index)", day: "2027-01-12", startAt: ISOTime.string(from: start),
                     endAt: ISOTime.string(from: start.addingTimeInterval(1800)),
                     title: "Block \(index)", kind: "study", state: state, firstStep: firstStep)
    }

    private func blockNotifications(_ plan: [PlannedNotification]) -> [PlannedNotification] {
        plan.filter { $0.category == NotificationPlan.blockCategory }
    }

    private func dailies(_ plan: [PlannedNotification]) -> [PlannedNotification] {
        plan.filter {
            if case .daily = $0.when { return true }
            return false
        }
    }

    func testNoBlocksGivesTheTwoDailyOnes() {
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 2)
        let morning = plan.first { $0.id == NotificationPlan.morningId }
        let evening = plan.first { $0.id == NotificationPlan.eveningId }
        XCTAssertEqual(morning?.when, .daily(hour: 6, minute: 0))
        XCTAssertEqual(morning?.title, "Good morning")
        XCTAssertEqual(morning?.body, "Your day is ready.")
        XCTAssertEqual(evening?.when, .daily(hour: 22, minute: 0))
        XCTAssertEqual(evening?.body, "Time to plan tomorrow.")
        XCTAssertNil(morning?.blockId)
    }

    func testTenBlocksGiveTwelveWithFireDatesAndBodies() {
        // Starts at 08:10, 08:40, 09:10 ... ; even ones carry a first step.
        let blocks = (0..<10).map { i in
            block(i, startsIn: 10 + i * 30, firstStep: i % 2 == 0 ? "Open the notes for \(i)" : nil)
        }
        let plan = NotificationPlan.make(blocks: blocks.reversed(), now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 12)
        XCTAssertEqual(dailies(plan).count, 2)

        let forBlocks = blockNotifications(plan)
        XCTAssertEqual(forBlocks.count, 10)
        XCTAssertEqual(forBlocks.compactMap { $0.blockId }, (0..<10).map { "b\($0)" }, "nearest first")
        for (i, item) in forBlocks.enumerated() {
            let fire = now.addingTimeInterval(TimeInterval((10 + i * 30 - 5) * 60))
            XCTAssertEqual(item.when, .at(fire), "block \(i) fires 5 minutes before it starts")
            XCTAssertEqual(item.title, "Block \(i)")
            if i % 2 == 0 {
                XCTAssertEqual(item.body, "Open the notes for \(i)")
            }
        }
        XCTAssertEqual(forBlocks[1].body, "Starts at 08:40")
        XCTAssertEqual(forBlocks[3].body, "Starts at 09:40")
    }

    func testEightyBlocksAreCappedAtSixtyFourNearestFirst() {
        let blocks = (0..<80).map { block($0, startsIn: 10 + $0 * 15) }
        let plan = NotificationPlan.make(blocks: blocks.shuffled(), now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 64)
        XCTAssertEqual(NotificationPlan.limit, 64)
        XCTAssertEqual(dailies(plan).count, 2, "the daily ones are always kept")
        let ids = blockNotifications(plan).compactMap { $0.blockId }
        XCTAssertEqual(ids, (0..<62).map { "b\($0)" })
    }

    func testDonePastAndSoonBlocksAreSkipped() {
        let blocks = [
            block(0, startsIn: 30),
            block(1, startsIn: 30, state: Block.stateDone),
            block(2, startsIn: 30, state: Block.stateNotNeeded),
            block(3, startsIn: -60),
            block(4, startsIn: 3),
            block(5, startsIn: 5),
            Block(id: "b6", day: "2027-01-12", startAt: "soon", endAt: "", title: "Unreadable", kind: "free"),
        ]
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar)
        XCTAssertEqual(blockNotifications(plan).map { $0.blockId }, ["b0"])
        XCTAssertEqual(plan.count, 3)
    }

    func testRequestsCarryTheCategoryAndBlockId() throws {
        let plan = NotificationPlan.make(blocks: [block(0, startsIn: 30, firstStep: "Open the notes")],
                                         now: now, calendar: calendar)
        let item = try XCTUnwrap(blockNotifications(plan).first)
        let request = NotificationScheduler.request(for: item, now: now)
        XCTAssertEqual(request.identifier, item.id)
        XCTAssertEqual(request.content.title, "Block 0")
        XCTAssertEqual(request.content.body, "Open the notes")
        XCTAssertEqual(request.content.categoryIdentifier, "BLOCK")
        XCTAssertEqual(request.content.userInfo["block_id"] as? String, "b0")
        let trigger = try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(trigger.timeInterval, 25 * 60, accuracy: 0.5)
        XCTAssertFalse(trigger.repeats)

        let morning = try XCTUnwrap(plan.first { $0.id == NotificationPlan.morningId })
        let daily = try XCTUnwrap(NotificationScheduler.request(for: morning, now: now).trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(daily.repeats)
        XCTAssertEqual(daily.dateComponents.hour, 6)
        XCTAssertEqual(daily.dateComponents.minute, 0)
    }

    func testSchedulerRemovesThenAddsAndAsksOnce() {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, calendar: calendar)
        let blocks = (0..<3).map { block($0, startsIn: 10 + $0 * 30) }

        scheduler.schedule(blocks: blocks, now: now)
        XCTAssertEqual(center.calls.filter { $0 == "authorize" }.count, 1)
        let removeAt = center.calls.firstIndex(of: "removeAll")
        let firstAdd = center.calls.firstIndex(of: "add")
        XCTAssertNotNil(removeAt)
        XCTAssertNotNil(firstAdd)
        XCTAssertLessThan(removeAt ?? 99, firstAdd ?? -1, "removes everything before adding")
        XCTAssertEqual(center.requests.count, 5)
        let actions = center.categories.first { $0.identifier == "BLOCK" }?.actions.map { $0.identifier }
        XCTAssertEqual(actions, ["START_TIMER"])
        XCTAssertEqual(center.categories.first?.actions.first?.title, "Start timer")

        scheduler.schedule(blocks: [], now: now)
        XCTAssertEqual(center.calls.filter { $0 == "authorize" }.count, 1, "asks only once")
        XCTAssertEqual(center.calls.filter { $0 == "removeAll" }.count, 2)
        XCTAssertEqual(center.requests.count, 7)
    }

    func testStartTimerResponseNamesTheBlock() {
        XCTAssertEqual(NotificationResponder.startTimerBlockId(actionIdentifier: "START_TIMER",
                                                               userInfo: ["block_id": "b4"]), "b4")
        XCTAssertNil(NotificationResponder.startTimerBlockId(actionIdentifier: UNNotificationDefaultActionIdentifier,
                                                             userInfo: ["block_id": "b4"]))
        XCTAssertNil(NotificationResponder.startTimerBlockId(actionIdentifier: "START_TIMER", userInfo: [:]))
    }

    func testEngineCallsOnSyncedAfterASuccessfulSync() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: try makeContainer(inMemory: true), api: api)
        var calls = 0
        engine.onSynced = { calls += 1 }
        await engine.syncNow(force: true)
        XCTAssertEqual(calls, 1)

        let refused = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { "not-a-token" })
        let other = SyncEngine(container: try makeContainer(inMemory: true), api: refused)
        var otherCalls = 0
        other.onSynced = { otherCalls += 1 }
        await other.syncNow(force: true)
        XCTAssertTrue(other.needsPairing)
        XCTAssertEqual(otherCalls, 0, "a failed sync does not reschedule")
    }

    // MARK: - Bedtime

    /// An hour before a bedtime he set, and none for the usual one. `now` is 08:00.
    func testBedtimeReminderFollowsTheTimeHeSet() throws {
        let usual = DayTimes(usualWake: "08:00", usualSleep: "00:00")
        XCTAssertEqual(NotificationPlan.make(blocks: [], now: now, calendar: calendar, dayTimes: usual).count, 2)

        var set = usual
        set.saved["2027-01-12"] = DayTimes.Saved(sleep: "23:30")
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar, dayTimes: set)
        let bed = try XCTUnwrap(plan.first { $0.id == "bed-2027-01-12" })
        XCTAssertEqual(bed.when, .at(now.addingTimeInterval(14.5 * 3600)))
        XCTAssertEqual(bed.title, "Bed in an hour")
        XCTAssertEqual(bed.body, "Plan tomorrow?")
        XCTAssertEqual(plan.count, 3)

        // Bed at 23:00 is the evening one's moment, so there is only that one; it opens the same screen.
        var eleven = usual
        eleven.saved["2027-01-12"] = DayTimes.Saved(sleep: "23:00")
        let evening = NotificationPlan.make(blocks: [], now: now, calendar: calendar, dayTimes: eleven)
        XCTAssertEqual(evening.map(\.id), [NotificationPlan.morningId, NotificationPlan.eveningId])
        XCTAssertEqual(evening.last?.opens, NotificationPlan.opensNight)

        // A new time makes a new schedule.
        var later = set
        later.saved["2027-01-12"] = DayTimes.Saved(sleep: "00:30")
        XCTAssertNotEqual(AppModel.scheduleSignature(blocks: [], specialDates: [], now: now, dayTimes: set),
                          AppModel.scheduleSignature(blocks: [], specialDates: [], now: now, dayTimes: later))
    }

    func testATapOnTheBedtimeReminderOpensPlanTomorrow() {
        let item = PlannedNotification(id: "bed-2027-01-12", title: "Bed in an hour", body: "Plan tomorrow?",
                                       when: .at(now.addingTimeInterval(3600)), category: nil, blockId: nil,
                                       opens: NotificationPlan.opensNight)
        let info = NotificationScheduler.request(for: item, now: now).content.userInfo
        XCTAssertTrue(NotificationResponder.opensNight(actionIdentifier: UNNotificationDefaultActionIdentifier, userInfo: info))
        XCTAssertFalse(NotificationResponder.opensNight(actionIdentifier: UNNotificationDismissActionIdentifier, userInfo: info))
        XCTAssertFalse(NotificationResponder.opensNight(actionIdentifier: UNNotificationDefaultActionIdentifier,
                                                        userInfo: ["block_id": "b4"]))
    }

    // MARK: - Special dates (N4 task 10)

    /// `now` is 2027-01-12 08:00 London. A special date on the 14th fires at 00:00 London on the
    /// 14th, silent; today's (already past midnight) and unreadable dates are skipped.
    func testSpecialDatesFireSilentlyAtMidnight() throws {
        let dates = [
            SpecialDate(date: "2027-01-14", title: "A friend's birthday"),
            SpecialDate(date: "2027-01-12", title: "Today already"),
            SpecialDate(date: "soon", title: "Unreadable"),
            SpecialDate(date: "2027-01-14", title: "Same date twice"),
            SpecialDate(date: "2027-01-13", title: "Tomorrow"),
        ]
        let plan = NotificationPlan.make(blocks: [block(0, startsIn: 30)], now: now, calendar: calendar,
                                         specialDates: dates)
        let specials = plan.filter { $0.id.hasPrefix("special-") }
        XCTAssertEqual(specials.map(\.id), ["special-2027-01-13", "special-2027-01-14"], "nearest first, one per date")
        XCTAssertEqual(specials.map(\.title), ["Tomorrow", "A friend's birthday"])
        let midnight14 = Date(timeIntervalSince1970: 1_799_740_800 - 8 * 3600 + 2 * 86_400)
        XCTAssertEqual(specials.last?.when, .at(midnight14))
        XCTAssertTrue(specials.allSatisfy { $0.silent })
        XCTAssertTrue(specials.allSatisfy { $0.category == nil && $0.blockId == nil })
        XCTAssertEqual(plan.count, 5, "two daily, two special dates, one block")
        XCTAssertFalse(plan.first { $0.blockId == "b0" }?.silent ?? true)

        let request = NotificationScheduler.request(for: try XCTUnwrap(specials.last), now: now)
        XCTAssertNil(request.content.sound, "silent: no sound")
        XCTAssertEqual(request.content.interruptionLevel, .passive)
        let trigger = try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertEqual(trigger.timeInterval, 40 * 3600, accuracy: 0.5)
    }

    /// Midnight follows the calendar's time zone: in summer London is an hour ahead of UTC.
    func testSpecialDateMidnightInSummerTime() throws {
        let midnight = try XCTUnwrap(NotificationPlan.midnight(of: "2027-07-01", calendar: calendar))
        XCTAssertEqual(ISOTime.string(from: midnight), "2027-06-30T23:00:00Z")
        XCTAssertNil(NotificationPlan.midnight(of: "2027-07", calendar: calendar))
    }

    func testSpecialDatesAreCappedAndBlocksFillTheRest() {
        let dates = (1...20).map { SpecialDate(date: DayKey.key("2027-01-12", addingDays: $0), title: "Date \($0)") }
        let blocks = (0..<80).map { block($0, startsIn: 10 + $0 * 15) }
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar, specialDates: dates)
        XCTAssertEqual(plan.count, 64)
        let specials = plan.filter { $0.id.hasPrefix("special-") }
        XCTAssertEqual(specials.count, NotificationPlan.specialLimit)
        XCTAssertEqual(specials.first?.title, "Date 1")
        XCTAssertEqual(blockNotifications(plan).count, 64 - 2 - NotificationPlan.specialLimit)
    }

    func testSchedulerAddsTheSpecialDates() {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, calendar: calendar)
        scheduler.schedule(blocks: [], now: now, specialDates: [SpecialDate(date: "2027-01-20", title: "A day")])
        XCTAssertEqual(center.requests.map(\.identifier).sorted(),
                       ["daily-evening", "daily-morning", "special-2027-01-20"])
    }
}
