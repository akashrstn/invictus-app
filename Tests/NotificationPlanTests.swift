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
        plan.filter { $0.id.hasPrefix("daily-") }
    }

    private func morning(_ day: String, in plan: [PlannedNotification]) -> PlannedNotification? {
        plan.first { $0.id == NotificationPlan.morningId + day }
    }

    private func evening(_ day: String, in plan: [PlannedNotification]) -> PlannedNotification? {
        plan.first { $0.id == NotificationPlan.eveningId + day }
    }

    /// A block at a London clock time on a day.
    private func dayBlock(_ day: String, _ hour: Int, _ minute: Int = 0, kind: String = "study",
                          linkType: String = "none", state: String = Block.statePlanned) throws -> Block {
        let start = try XCTUnwrap(DayKey.date(day: day, hour: hour, minute: minute))
        return Block(id: "\(day)-\(hour)-\(minute)", day: day, startAt: ISOTime.string(from: start),
                     endAt: ISOTime.string(from: start.addingTimeInterval(1800)), title: "Block", kind: kind,
                     linkType: linkType, state: state)
    }

    // MARK: - Morning and evening

    /// The phone may stay closed for days: each of the next 7 days has its own, once, and they
    /// claim nothing the phone does not know.
    func testDaysThePhoneKnowsNothingAboutGetHonestOnesForAWeek() throws {
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 15)
        XCTAssertNil(morning("2027-01-12", in: plan), "06:00 today has passed")
        let first = try XCTUnwrap(morning("2027-01-13", in: plan))
        XCTAssertEqual(first.title, "Good morning")
        XCTAssertEqual(first.body, "Open Invictus to see your day.")
        XCTAssertEqual(first.when, .at(try XCTUnwrap(DayKey.date(day: "2027-01-13", hour: 6, minute: 0))))
        XCTAssertNil(first.blockId)
        XCTAssertNotNil(morning("2027-01-19", in: plan))
        let tonight = try XCTUnwrap(evening("2027-01-12", in: plan))
        XCTAssertEqual(tonight.body, "Is tomorrow planned? Open Invictus to check.")
        XCTAssertEqual(tonight.when, .at(try XCTUnwrap(DayKey.date(day: "2027-01-12", hour: 22, minute: 0))))
        XCTAssertNotNil(evening("2027-01-18", in: plan))
        XCTAssertNil(evening("2027-01-19", in: plan), "more than 7 days ahead")
    }

    func testAPlannedTomorrowHasAMorningAndNoEveningTonight() throws {
        let known = PlanKnowledge(plannedDays: ["2027-01-13"], through: "2027-01-13")
        let blocks = [try dayBlock("2027-01-13", 9), try dayBlock("2027-01-13", 11)]
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar, known: known,
                                         dayTimes: DayTimes(usualWake: "07:30"))
        XCTAssertNil(evening("2027-01-12", in: plan))
        let ready = try XCTUnwrap(morning("2027-01-13", in: plan))
        XCTAssertEqual(ready.body, "Your day is ready.")
        XCTAssertEqual(ready.when, .at(try XCTUnwrap(DayKey.date(day: "2027-01-13", hour: 7, minute: 30))), "his wake time")
        XCTAssertEqual(evening("2027-01-13", in: plan)?.body, "Is tomorrow planned? Open Invictus to check.")
    }

    func testAnEmptyTomorrowHasAnEveningAndNoMorning() {
        let known = PlanKnowledge(through: "2027-01-13")
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar, known: known)
        XCTAssertEqual(evening("2027-01-12", in: plan)?.body, "Time to plan tomorrow.")
        XCTAssertNil(morning("2027-01-13", in: plan))
        XCTAssertNotNil(morning("2027-01-14", in: plan))
    }

    func testTheMorningIsNeverAfterTheFirstBlock() throws {
        let known = PlanKnowledge(through: "2027-01-13")
        let blocks = [try dayBlock("2027-01-13", 5, 30, state: Block.stateNotNeeded), try dayBlock("2027-01-13", 6, 15)]
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar, known: known,
                                         dayTimes: DayTimes(usualWake: "08:00"))
        XCTAssertEqual(morning("2027-01-13", in: plan)?.when,
                       .at(try XCTUnwrap(DayKey.date(day: "2027-01-13", hour: 6, minute: 15))))
    }

    /// A wake time he set for one day moves that day's alert only, and makes a new schedule.
    func testTheMorningFollowsTheDaysOwnWakeTime() throws {
        var times = DayTimes(usualWake: "08:00")
        times.saved["2027-01-14"] = DayTimes.Saved(wake: "10:30")
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar, dayTimes: times)
        XCTAssertEqual(morning("2027-01-13", in: plan)?.when,
                       .at(try XCTUnwrap(DayKey.date(day: "2027-01-13", hour: 8, minute: 0))))
        XCTAssertEqual(morning("2027-01-14", in: plan)?.when,
                       .at(try XCTUnwrap(DayKey.date(day: "2027-01-14", hour: 10, minute: 30))))
        XCTAssertNotEqual(AppModel.scheduleSignature(blocks: [], specialDates: [], now: now, dayTimes: times),
                          AppModel.scheduleSignature(blocks: [], specialDates: [], now: now,
                                                     dayTimes: DayTimes(usualWake: "08:00")))
    }

    /// A shift has no timer, so its alert has no "Start timer".
    func testAFixedBlocksAlertHasNoTimerButton() throws {
        let blocks = [try dayBlock("2027-01-12", 10, kind: "fixed"), try dayBlock("2027-01-12", 15)]
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar).filter { $0.blockId != nil }
        XCTAssertEqual(plan.map(\.category), [nil, NotificationPlan.blockCategory])
        XCTAssertEqual(plan.map(\.blockId), blocks.map(\.id))
    }

    /// A missed block sent to tomorrow, or the one block the server suggests, plans nothing there.
    func testABlockAloneDoesNotPlanADay() throws {
        let blocks = [try dayBlock("2027-01-13", 9)]
        let known = PlanKnowledge(through: "2027-01-13")
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar, known: known)
        XCTAssertEqual(evening("2027-01-12", in: plan)?.body, "Time to plan tomorrow.")
        XCTAssertEqual(morning("2027-01-13", in: plan)?.body, "Today is not planned yet. Open Invictus to plan it.")
    }

    /// Set with no signal: it counts at once, before the server has heard of it.
    func testAPlanStillWaitingToBeSentCounts() throws {
        let known = PlanKnowledge(night: .empty, lock: nil, queued: ["2027-01-13"])
        XCTAssertTrue(known.isPlanned("2027-01-13"))
        XCTAssertFalse(known.isPlanned("2027-01-14"))
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar, known: known)
        XCTAssertNil(evening("2027-01-12", in: plan))
        XCTAssertNotNil(evening("2027-01-13", in: plan))
    }

    /// Routines and fixed events are put on a day before he plans it.
    func testADayWithOnlyRoutinesIsNotPlanned() throws {
        let blocks = [try dayBlock("2027-01-13", 8, kind: "health", linkType: "routine"),
                      try dayBlock("2027-01-13", 10, kind: "fixed")]
        let known = PlanKnowledge(through: "2027-01-13")
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar, known: known)
        XCTAssertEqual(evening("2027-01-12", in: plan)?.body, "Time to plan tomorrow.")
        XCTAssertEqual(morning("2027-01-13", in: plan)?.body, "Today is not planned yet. Open Invictus to plan it.")

        // The same blocks on a day the server says is planned.
        let accepted = PlanKnowledge(plannedDays: ["2027-01-13"], through: "2027-01-13")
        let planned = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar, known: accepted)
        XCTAssertNil(evening("2027-01-12", in: planned))
        XCTAssertEqual(morning("2027-01-13", in: planned)?.body, "Your day is ready.")
    }

    /// The phone stays closed for a week: after the last of the daily ones comes one that says so.
    func testTheLastAlertSaysTheyHaveStopped() throws {
        for hour in [8, 13, 23] {
            let moment = try XCTUnwrap(DayKey.date(day: "2027-01-12", hour: hour, minute: 0))
            let plan = NotificationPlan.make(blocks: [], now: moment, calendar: calendar)
            let last = try XCTUnwrap(plan.first { $0.id == NotificationPlan.lastId })
            XCTAssertEqual(last.title, "Daily alerts have stopped")
            XCTAssertEqual(last.body, "Open Invictus to start them again.")
            let day = hour == 8 ? "2027-01-19" : "2027-01-20"
            XCTAssertEqual(last.when, .at(try XCTUnwrap(DayKey.date(day: day, hour: 12, minute: 0))))
            guard case .at(let end) = last.when else { return XCTFail("no moment") }
            for item in dailies(plan) {
                guard case .at(let fire) = item.when else { continue }
                XCTAssertLessThan(fire, end)
            }
        }
    }

    /// Routines stand on days the last sync said nothing else about.
    func testADayAfterTheLastKnownOneClaimsNothing() throws {
        let blocks = [try dayBlock("2027-01-14", 9, kind: "health", linkType: "routine")]
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar,
                                         known: PlanKnowledge(through: "2027-01-13"))
        XCTAssertEqual(evening("2027-01-13", in: plan)?.body, "Is tomorrow planned? Open Invictus to check.")
        XCTAssertEqual(morning("2027-01-14", in: plan)?.body, "Open Invictus to see your day.")
    }

    func testASkippedNightIsNotAskedAboutAgain() {
        let lock = LockCache()
        lock.serverToday = "2027-01-12"
        lock.serverTargetDay = "2027-01-13"
        lock.skipLogged = true
        let known = PlanKnowledge(night: .empty, lock: lock)
        XCTAssertEqual(known.skippedDays, ["2027-01-13"])
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar, known: known)
        XCTAssertNil(evening("2027-01-12", in: plan))
        XCTAssertNotNil(evening("2027-01-13", in: plan), "only that night")

        lock.skipLogged = false
        lock.localSkipDay = "2027-01-13"
        XCTAssertEqual(PlanKnowledge(night: .empty, lock: lock).skippedDays, ["2027-01-13"], "said on this phone")
    }

    /// Opened at 22:30 on the 12th: the server then always calls the day after planned.
    func testADayOpenedEarlySaysNothingAboutTheOneAfter() throws {
        let lock = LockCache()
        lock.serverToday = "2027-01-13"
        lock.serverTargetDay = "2027-01-14"
        lock.planForToday = true
        lock.planForTargetDay = true
        lock.serverAt = DayKey.date(day: "2027-01-12", hour: 22, minute: 30)
        XCTAssertEqual(PlanKnowledge(night: .empty, lock: lock).plannedDays, ["2027-01-13"])
        // The same day in the morning, by the clock: now it is the plan for the 14th.
        lock.serverAt = DayKey.date(day: "2027-01-13", hour: 9, minute: 0)
        XCTAssertEqual(PlanKnowledge(night: .empty, lock: lock).plannedDays, ["2027-01-13", "2027-01-14"])
    }

    func testBlocksOfADayThatIsOverHaveNoAlert() throws {
        let blocks = [try dayBlock("2027-01-12", 20), try dayBlock("2027-01-13", 9)]
        func alerts(_ openDay: String?) -> [String?] {
            blockNotifications(NotificationPlan.make(blocks: blocks, now: now, calendar: calendar,
                                                     known: PlanKnowledge(openDay: openDay))).map(\.blockId)
        }
        XCTAssertEqual(alerts("2027-01-12"), ["2027-01-12-20-0", "2027-01-13-9-0"])
        XCTAssertEqual(alerts("2027-01-13"), ["2027-01-13-9-0"], "he opened the 13th on the 12th")
        XCTAssertEqual(alerts(nil).count, 2)
        XCTAssertNotEqual(AppModel.scheduleSignature(blocks: blocks, specialDates: [], now: now,
                                                     known: PlanKnowledge(openDay: "2027-01-12")),
                          AppModel.scheduleSignature(blocks: blocks, specialDates: [], now: now,
                                                     known: PlanKnowledge(openDay: "2027-01-13")))
    }

    /// Opening the app moves the 7 days on, with or without signal, and so does a clock that was set.
    func testAlertsAreRebuiltWhenTheAppOpensAndTheClockChanges() throws {
        let center = FakeCenter()
        let container = try makeContainer(inMemory: true)
        func makeModel() -> AppModel {
            AppModel(container: container, options: LaunchOptions(arguments: ["-fixtureServer"], environment: [:]),
                     tokens: TokenStore(useKeychain: false),
                     notifications: NotificationScheduler(center: center, calendar: calendar))
        }
        func rebuilds() -> Int { center.calls.filter { $0 == "removeAll" }.count }
        makeModel().clockChanged()
        XCTAssertEqual(rebuilds(), 0, "not before the first sync, which is when he is asked")

        try SyncState.current(in: container.mainContext).lastSyncedAt = Date()
        try container.mainContext.save()
        let model = makeModel()
        model.scenePhaseChanged(.active)
        XCTAssertEqual(rebuilds(), 1)
        model.clockChanged()
        XCTAssertEqual(rebuilds(), 2, "though nothing in them changed")
        model.scenePhaseChanged(.background)
    }

    func testPlanKnowledgeReadsTheNightAndTheLock() {
        var night = NightPayload.empty
        XCTAssertNil(PlanKnowledge(night: night, lock: nil).through)
        night.day = "2027-01-13"
        night.plan = NightPlanStatus(state: NightPlanStatus.stateAccepted, reasons: [], inboxVersion: 0)
        let lock = LockCache()
        lock.serverToday = "2027-01-12"
        lock.serverTargetDay = "2027-01-13"
        lock.planForToday = true
        XCTAssertEqual(PlanKnowledge(night: night, lock: lock),
                       PlanKnowledge(plannedDays: ["2027-01-12", "2027-01-13"], through: "2027-01-13"))
    }

    func testTenBlocksGiveTenWithFireDatesAndBodies() {
        // Starts at 08:10, 08:40, 09:10 ... ; even ones carry a first step.
        let blocks = (0..<10).map { i in
            block(i, startsIn: 10 + i * 30, firstStep: i % 2 == 0 ? "Open the notes for \(i)" : nil)
        }
        let plan = NotificationPlan.make(blocks: blocks.reversed(), now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 25)
        XCTAssertEqual(dailies(plan).count, 14)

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

    func testEightyBlocksAreCappedAtSixtyThreeNearestFirst() {
        let blocks = (0..<80).map { block($0, startsIn: 10 + $0 * 15) }
        let plan = NotificationPlan.make(blocks: blocks.shuffled(), now: now, calendar: calendar)
        XCTAssertEqual(plan.count, 63)
        XCTAssertEqual(NotificationPlan.limit, 63, "iOS keeps 64, and a focus timer's end needs one")
        XCTAssertEqual(dailies(plan).count, 14, "the morning and evening ones are always kept")
        let ids = blockNotifications(plan).compactMap { $0.blockId }
        XCTAssertEqual(ids, (0..<48).map { "b\($0)" })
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
        XCTAssertEqual(plan.count, 16)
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

        let tonight = try XCTUnwrap(evening("2027-01-12", in: plan))
        let daily = try XCTUnwrap(NotificationScheduler.request(for: tonight, now: now).trigger as? UNTimeIntervalNotificationTrigger)
        XCTAssertFalse(daily.repeats, "a repeating one would go on whatever is planned")
        XCTAssertEqual(daily.timeInterval, 14 * 3600, accuracy: 0.5)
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
        XCTAssertEqual(center.requests.count, 18)
        let actions = center.categories.first { $0.identifier == "BLOCK" }?.actions.map { $0.identifier }
        XCTAssertEqual(actions, ["START_TIMER"])
        XCTAssertEqual(center.categories.first?.actions.first?.title, "Start timer")

        scheduler.schedule(blocks: [], now: now)
        XCTAssertEqual(center.calls.filter { $0 == "authorize" }.count, 1, "asks only once")
        XCTAssertEqual(center.calls.filter { $0 == "removeAll" }.count, 2)
        XCTAssertEqual(center.requests.count, 33)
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
        func bedtimes(_ plan: [PlannedNotification]) -> [String] { plan.map(\.id).filter { $0.hasPrefix("bed-") } }
        XCTAssertEqual(bedtimes(NotificationPlan.make(blocks: [], now: now, calendar: calendar, dayTimes: usual)), [])

        var set = usual
        set.saved["2027-01-12"] = DayTimes.Saved(sleep: "23:30")
        let plan = NotificationPlan.make(blocks: [], now: now, calendar: calendar, dayTimes: set)
        let bed = try XCTUnwrap(plan.first { $0.id == "bed-2027-01-12" })
        XCTAssertEqual(bed.when, .at(now.addingTimeInterval(14.5 * 3600)))
        XCTAssertEqual(bed.title, "Bed in an hour")
        XCTAssertEqual(bed.body, "Plan tomorrow?")
        XCTAssertEqual(bedtimes(plan).count, 1)

        // Bed at 23:00 is the evening one's moment, so there is only that one; it opens the same screen.
        var eleven = usual
        eleven.saved["2027-01-12"] = DayTimes.Saved(sleep: "23:00")
        let one = NotificationPlan.make(blocks: [], now: now, calendar: calendar, dayTimes: eleven)
        XCTAssertEqual(bedtimes(one), [])
        XCTAssertEqual(evening("2027-01-12", in: one)?.opens, NotificationPlan.opensNight)
        // With tomorrow planned there is no evening one, so the bedtime one comes.
        let planned = NotificationPlan.make(blocks: [], now: now, calendar: calendar,
                                            known: PlanKnowledge(plannedDays: ["2027-01-13"]), dayTimes: eleven)
        XCTAssertNil(evening("2027-01-12", in: planned))
        XCTAssertEqual(bedtimes(planned), ["bed-2027-01-12"])
        let quiet = try XCTUnwrap(planned.first { $0.id == "bed-2027-01-12" })
        XCTAssertEqual(quiet.title, "Bed in an hour")
        XCTAssertEqual(quiet.body, "Tomorrow is planned.")
        XCTAssertNil(quiet.opens, "nothing to do there")
        // Not tonight: it asks nothing again.
        let skipped = NotificationPlan.make(blocks: [], now: now, calendar: calendar,
                                            known: PlanKnowledge(skippedDays: ["2027-01-13"]), dayTimes: eleven)
        XCTAssertEqual(skipped.first { $0.id == "bed-2027-01-12" }?.body, "")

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
        XCTAssertEqual(plan.count, 18, "14 mornings and evenings, the last one, two special dates, one block")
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
        XCTAssertEqual(plan.count, 63)
        let specials = plan.filter { $0.id.hasPrefix("special-") }
        XCTAssertEqual(specials.count, NotificationPlan.specialLimit)
        XCTAssertEqual(specials.first?.title, "Date 1")
        XCTAssertEqual(blockNotifications(plan).count, 63 - 15 - NotificationPlan.specialLimit)
    }

    func testSchedulerAddsTheSpecialDates() {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, calendar: calendar)
        scheduler.schedule(blocks: [], now: now, specialDates: [SpecialDate(date: "2027-01-20", title: "A day")])
        XCTAssertEqual(center.requests.map(\.identifier).filter { !$0.hasPrefix("daily-") },
                       [NotificationPlan.lastId, "special-2027-01-20"])
    }
}
