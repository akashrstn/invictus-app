import XCTest
import SwiftData
import SwiftUI
@testable import Invictus

/// The focus timer's state (pure) and the controller's queued actions. Nothing is sent: the
/// queue is never flushed, and no notification is made here.
@MainActor
final class FocusTimerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(planned: Int = 25, extended: Int = 0) -> FocusTimerState {
        FocusTimerState(id: "t1", blockId: "b1", title: "Module A: read chapter 2",
                        firstStep: "Open the book at page 31", area: "education", areaHex: "#E3175B",
                        startedAt: start, plannedMinutes: planned, extendedMinutes: extended)
    }

    // MARK: - State

    func testStartEndsAfterThePlannedMinutes() {
        let timer = state(planned: 25)
        XCTAssertEqual(timer.endsAt, start.addingTimeInterval(25 * 60))
        XCTAssertEqual(timer.remaining(at: start), 25 * 60, accuracy: 0.001)
        XCTAssertEqual(timer.minutesLeft(at: start), 25)
        XCTAssertFalse(timer.isOver(at: start))
    }

    func testRemainingCountsDownAndNeverGoesBelowZero() {
        let timer = state(planned: 25)
        XCTAssertEqual(timer.remaining(at: start.addingTimeInterval(10 * 60)), 15 * 60, accuracy: 0.001)
        // A part minute counts as one.
        XCTAssertEqual(timer.minutesLeft(at: start.addingTimeInterval(10 * 60 + 30)), 15)
        XCTAssertEqual(timer.remaining(at: start.addingTimeInterval(40 * 60)), 0)
        XCTAssertEqual(timer.minutesLeft(at: start.addingTimeInterval(40 * 60)), 0)
    }

    func testPlus25ExtendsTheEnd() {
        var timer = state(planned: 25)
        let later = start.addingTimeInterval(20 * 60)
        XCTAssertEqual(timer.minutesLeft(at: later), 5)
        timer.extend(by: 25)
        XCTAssertEqual(timer.extendedMinutes, 25)
        XCTAssertEqual(timer.totalMinutes, 50)
        XCTAssertEqual(timer.endsAt, start.addingTimeInterval(50 * 60))
        XCTAssertEqual(timer.minutesLeft(at: later), 30)
        timer.extend(by: 25)
        XCTAssertEqual(timer.extendedMinutes, 50)
        XCTAssertEqual(timer.minutesLeft(at: later), 55)
    }

    /// R4: once the time is up, +25 counts from now, however long ago that was.
    func testExtendingAfterTheEndCountsFromNow() {
        var timer = FocusTimerState(id: "t", blockId: nil, title: "Read", firstStep: nil, area: "education",
                                    areaHex: "E3175B", startedAt: Date(timeIntervalSince1970: 0),
                                    plannedMinutes: 25, extendedMinutes: 0)
        let late = timer.endsAt.addingTimeInterval(40 * 60)
        XCTAssertEqual(timer.extend(by: 25, at: late), 65)
        XCTAssertEqual(timer.minutesLeft(at: late), 25)
        // Still running: only the 25 are added.
        XCTAssertEqual(timer.extend(by: 25, at: late), 25)
        XCTAssertEqual(timer.minutesLeft(at: late), 50)
    }

    func testOverAtTheEnd() {
        var timer = state(planned: 25)
        let end = start.addingTimeInterval(25 * 60)
        XCTAssertFalse(timer.isOver(at: end.addingTimeInterval(-1)))
        XCTAssertTrue(timer.isOver(at: end))
        XCTAssertTrue(timer.isOver(at: end.addingTimeInterval(600)))
        // +25 after the end makes it run again.
        timer.extend(by: 25)
        XCTAssertFalse(timer.isOver(at: end.addingTimeInterval(600)))
    }

    func testProgressClampsBetweenZeroAndOne() {
        let timer = state(planned: 20)
        XCTAssertEqual(timer.progress(at: start.addingTimeInterval(-300)), 0)
        XCTAssertEqual(timer.progress(at: start), 0)
        XCTAssertEqual(timer.progress(at: start.addingTimeInterval(5 * 60)), 0.25, accuracy: 0.0001)
        XCTAssertEqual(timer.progress(at: start.addingTimeInterval(10 * 60)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(timer.progress(at: start.addingTimeInterval(20 * 60)), 1)
        XCTAssertEqual(timer.progress(at: start.addingTimeInterval(90 * 60)), 1)
        XCTAssertEqual(timer.fractionLeft(at: start.addingTimeInterval(5 * 60)), 0.75, accuracy: 0.0001)
    }

    func testTheDialIsReadInWholeWords() {
        let timer = state(planned: 25)
        let end = TimelineLayout.clock(timer.endsAt)
        XCTAssertEqual(timer.spokenLeft(at: start), "25 minutes left, until \(end)")
        XCTAssertEqual(timer.spokenLeft(at: start.addingTimeInterval(24 * 60 + 10)), "1 minute left, until \(end)")
        XCTAssertEqual(timer.spokenLeft(at: timer.endsAt), "Time is up")
    }

    /// A timer saved by the version before still opens.
    func testASaveWithoutTheNewFieldStillReads() throws {
        let data = try JSONEncoder().encode(state(planned: 90))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("isUntold"))
        XCTAssertNil(try JSONDecoder().decode(FocusTimerState.self, from: data).isUntold)
    }

    func testCodableRoundTrip() throws {
        var timer = state(planned: 90)
        timer.extend(by: 25)
        let data = try JSONEncoder().encode(timer)
        let back = try JSONDecoder().decode(FocusTimerState.self, from: data)
        XCTAssertEqual(back, timer)
        XCTAssertEqual(back.endsAt, timer.endsAt)
    }

    func testPlannedMinutesForABlock() {
        let blockStart = start
        let blockEnd = start.addingTimeInterval(90 * 60)
        // Before the block: its whole length.
        XCTAssertEqual(FocusTimerState.plannedMinutes(blockStart: blockStart, blockEnd: blockEnd,
                                                      now: start.addingTimeInterval(-3600)), 90)
        // During it: what is left of it, a part minute counting as one.
        XCTAssertEqual(FocusTimerState.plannedMinutes(blockStart: blockStart, blockEnd: blockEnd,
                                                      now: start.addingTimeInterval(30 * 60 + 20)), 60)
        // Missed: its whole length again.
        XCTAssertEqual(FocusTimerState.plannedMinutes(blockStart: blockStart, blockEnd: blockEnd,
                                                      now: start.addingTimeInterval(5 * 3600)), 90)
        // No times: 25 minutes.
        XCTAssertEqual(FocusTimerState.plannedMinutes(blockStart: nil, blockEnd: nil, now: start), 25)
    }

    func testEndNotificationText() {
        XCTAssertEqual(FocusTimerController.endBody(title: "Module A: read chapter 2"),
                       "Time Is Up for Module A: read chapter 2")
    }

    // MARK: - Snapshot

    /// The timer 32 minutes into a 90 minute block, light and dark ("timer-light.png", "timer-dark.png").
    func testTimerSnapshot() {
        let timer = state(planned: 90)
        let view = FocusTimerView(state: timer, fixedNow: start.addingTimeInterval(32 * 60))
        let images = Snapshot.write(view, name: "timer")
        XCTAssertEqual(images.count, 2)
    }

    /// With Pause offered, and paused ("timer-pause-light.png", "timer-paused-light.png").
    func testPausedTimerSnapshot() {
        var timer = state(planned: 90)
        let now = start.addingTimeInterval(32 * 60)
        XCTAssertEqual(Snapshot.write(FocusTimerView(state: timer, actions: FocusTimerActions(pause: {}), fixedNow: now), name: "timer-pause").count, 2)
        timer.pausedAt = now
        XCTAssertEqual(Snapshot.write(FocusTimerView(state: timer, fixedNow: now), name: "timer-paused").count, 2)
    }

    // MARK: - Controller

    private struct Bench {
        let container: ModelContainer
        let queue: ActionQueue
        let controller: FocusTimerController
        let defaults: UserDefaults
        let block: Block
    }

    private func makeBench(now: Date) throws -> Bench {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let block = Block(id: "b1", day: "2027-01-12", startAt: ISOTime.string(from: now.addingTimeInterval(-600)),
                          endAt: ISOTime.string(from: now.addingTimeInterval(50 * 60)),
                          title: "Module A: read chapter 2", kind: "study",
                          firstStep: "Open the book at page 31")
        container.mainContext.insert(block)
        try container.mainContext.save()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let queue = ActionQueue(context: container.mainContext, api: api)
        let suite = "focus-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let controller = FocusTimerController(defaults: defaults, systemFeatures: false, now: { now })
        controller.actions = BlockActions(queue: queue)
        return Bench(container: container, queue: queue, controller: controller, defaults: defaults, block: block)
    }

    private func types(_ queue: ActionQueue) throws -> [String] {
        try queue.pending().map { $0.type }
    }

    func testStartQueuesStartTimerAndShowsTheTimer() throws {
        let now = start
        let bench = try makeBench(now: now)
        bench.controller.start(block: bench.block)

        let timer = try XCTUnwrap(bench.controller.timer)
        XCTAssertTrue(bench.controller.isPresented)
        XCTAssertEqual(timer.blockId, "b1")
        XCTAssertEqual(timer.area, "education")
        XCTAssertEqual(timer.plannedMinutes, 50)
        let pending = try bench.queue.pending()
        XCTAssertEqual(pending.map { $0.type }, ["start_timer"])
        let data = pending[0].dataObject
        XCTAssertEqual(data["id"] as? String, timer.id)
        XCTAssertEqual(data["block_id"] as? String, "b1")
        XCTAssertEqual(data["minutes"] as? Int, 50)
    }

    /// Open timer on a started block past its end: "Time is up", and +25 counts from now.
    func testAStartedBlockPastItsEndOpensAtTimeIsUp() throws {
        let late = start.addingTimeInterval(80 * 60)
        let bench = try makeBench(now: start)
        let controller = FocusTimerController(defaults: nil, systemFeatures: false, now: { late })
        controller.start(block: bench.block, resuming: true)
        XCTAssertEqual(controller.timer?.startedAt, bench.block.start)
        XCTAssertEqual(controller.timer?.plannedMinutes, 60)
        XCTAssertEqual(controller.timer?.isOver(at: late), true)
        controller.extend()
        XCTAssertEqual(controller.timer?.minutesLeft(at: late), 25)

        // Missed and only started now: its whole length.
        let fresh = FocusTimerController(defaults: nil, systemFeatures: false, now: { late })
        fresh.start(block: bench.block)
        XCTAssertEqual(fresh.timer?.minutesLeft(at: late), 60)
    }

    /// A block that had run over: the server counts a timer from when it began, so one opened only to
    /// press Done would have made the hour nought. It hears of the timer when he adds time.
    func testATimerOpenedOnABlockThatRanOverIsNotSentUntilHeAddsTime() throws {
        let late = start.addingTimeInterval(55 * 60)
        let bench = try makeBench(now: start)
        let controller = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { late })
        controller.actions = BlockActions(queue: bench.queue)
        controller.start(block: bench.block, resuming: true)
        XCTAssertEqual(controller.timer?.isOver(at: late), true)
        let relaunched = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { late })
        XCTAssertEqual(relaunched.timer?.isUntold, true)
        controller.done()
        XCTAssertEqual(try types(bench.queue), ["tick_block"])

        bench.block.state = Block.stateStarted
        controller.start(block: bench.block, resuming: true)
        controller.extend()
        controller.done()
        XCTAssertEqual(try types(bench.queue), ["tick_block", "start_timer", "extend_timer", "stop_timer", "tick_block"])
        XCTAssertEqual(try bench.queue.pending()[2].dataObject["minutes"] as? Int, 30)
    }

    /// Never sent, so there is nothing to stop on the server.
    func testAForgottenTimerTheServerNeverHeardOfIsOnlyDropped() throws {
        let bench = try makeBench(now: start)
        let controller = FocusTimerController(defaults: bench.defaults, systemFeatures: false,
                                              now: { self.start.addingTimeInterval(55 * 60) })
        controller.actions = BlockActions(queue: bench.queue)
        controller.start(block: bench.block, resuming: true)
        let nextDay = FocusTimerController(defaults: bench.defaults, systemFeatures: false,
                                           now: { self.start.addingTimeInterval(24 * 3600) })
        nextDay.actions = BlockActions(queue: bench.queue)
        XCTAssertEqual(try types(bench.queue), [])
        XCTAssertNil(bench.defaults.data(forKey: FocusTimerController.defaultsKey))
    }

    /// +15 min on the laptop makes the phone's timer longer too, once.
    func testMoreTimeGivenOnTheLaptopReachesTheTimer() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        let timer = try XCTUnwrap(bench.controller.timer)
        func row(_ id: String, _ extended: Int, ended: String? = nil) -> TimerRow {
            TimerRow(id: id, endedAt: ended, extendedMinutes: extended)
        }
        bench.controller.serverTimers([row("another", 60), row(timer.id, 15)])
        bench.controller.serverTimers([row(timer.id, 15)])
        XCTAssertEqual(bench.controller.timer?.endsAt, timer.endsAt.addingTimeInterval(15 * 60))
        // His own +25 is still on its way: the smaller number does not take it back.
        bench.controller.extend()
        bench.controller.serverTimers([row(timer.id, 15), row(timer.id, 90, ended: "2027-01-15T08:30:00Z")])
        XCTAssertEqual(bench.controller.timer?.extendedMinutes, 40)
        bench.controller.serverTimers([row(timer.id, 90, ended: "2027-01-15T08:30:00Z")])
        XCTAssertEqual(bench.controller.timer?.extendedMinutes, 40, "over there it has ended")
        // Put back by Undo it is a new timer on the server, with nothing added yet.
        let long = try XCTUnwrap(bench.controller.timer)
        bench.controller.done()
        bench.controller.restore(long)
        let back = try XCTUnwrap(bench.controller.timer)
        XCTAssertEqual(back.endsAt, long.endsAt)
        bench.controller.serverTimers([row(back.id, 15)])
        XCTAssertEqual(bench.controller.timer?.endsAt, long.endsAt.addingTimeInterval(15 * 60))
        XCTAssertEqual(try types(bench.queue).filter { $0 == "extend_timer" }.count, 1, "nothing is sent back")
    }

    /// The laptop ended the block: the timer stops, and the block is left as it is.
    func testATimerStopsWhenItsBlockWasEndedElsewhere() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        bench.controller.stopIfFinished([bench.block])
        XCTAssertNotNil(bench.controller.timer, "still to do")
        bench.block.state = Block.stateDone
        bench.controller.stopIfFinished([bench.block])
        XCTAssertNil(bench.controller.timer)
        XCTAssertEqual(try types(bench.queue), ["start_timer", "stop_timer"])
        XCTAssertEqual(try bench.queue.pending()[1].dataObject["outcome"] as? String, "stopped")
    }

    private func makeModel(_ block: Block) throws -> (AppModel, ActionQueue) {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        container.mainContext.insert(block)
        try container.mainContext.save()
        // Not paired, so there is no engine and nothing is sent.
        let model = AppModel(container: container,
                             options: LaunchOptions(arguments: ["-unpaired"], environment: ["XCTestConfigurationFilePath": "x"]),
                             tokens: TokenStore(useKeychain: false))
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let queue = ActionQueue(context: container.mainContext, api: api)
        model.focus.actions = BlockActions(queue: queue)
        return (model, queue)
    }

    private func blockNow(state: String = Block.statePlanned) -> Block {
        let now = AppClock.now()
        return Block(id: "b1", day: DayKey.key(for: now), startAt: ISOTime.string(from: now.addingTimeInterval(-600)),
                     endAt: ISOTime.string(from: now.addingTimeInterval(3000)), title: "Module A", kind: "study", state: state)
    }

    /// A model on the fixture server, handed what the real server answers (synchronously: the fixture's own
    /// answer names no timer).
    private func makePairedModel() throws -> AppModel {
        AppModel(container: try makeContainer(inMemory: true),
                 options: LaunchOptions(arguments: ["-fixtureServer"], environment: ["XCTestConfigurationFilePath": "x"]),
                 tokens: TokenStore(useKeychain: false))
    }

    private func bring(_ timer: String?, to model: AppModel, marker: Int = 1) throws {
        let now = AppClock.now()
        func at(_ minutes: Double) -> String { ISOTime.string(from: now.addingTimeInterval(minutes * 60)) }
        let block = #"{"id": "b1", "day": "\#(DayKey.key(for: now))", "start_at": "\#(at(-10))", "end_at": "\#(at(50))", "title": "Module A", "kind": "study", "state": "started"}"#
        let named = timer.map { #"{"id": "\#($0)", "block_id": "b1", "state": "running", "counts_from": "\#(at(-10))", "ends_at": "\#(at(50))", "paused_at": null}"# } ?? "null"
        let json = #"{"marker": \#(marker), "full": false, "can": ["timer"], "timer": \#(named), "changed": {"blocks": [\#(block)]}, "gone": {}}"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let engine = try XCTUnwrap(model.engine)
        try engine.apply(try decoder.decode(SyncResponse.self, from: Data(json.utf8)))
        engine.onSynced?()
    }

    /// Without a tap the model only says that a timer arrived (Today decides); after the link was tapped
    /// it opens, whatever was in front.
    func testTheLinkOpensTheTimerTheSyncBrings() throws {
        let quiet = try makePairedModel()
        try bring("lap", to: quiet)
        XCTAssertEqual(quiet.focus.timer?.id, "lap")
        XCTAssertEqual(quiet.focus.arrivedId, "lap")
        XCTAssertFalse(quiet.focus.isShowing)

        let asked = try makePairedModel()
        asked.open(try XCTUnwrap(URL(string: "invictus://timer")))
        XCTAssertFalse(asked.focus.isShowing, "there is none yet")
        try bring(nil, to: asked)
        XCTAssertFalse(asked.focus.isShowing)
        try bring("lap", to: asked, marker: 2)
        XCTAssertTrue(asked.focus.isShowing)
    }

    /// Done from the timer has Undo, and Undo puts the block back to started with its timer.
    func testUndoOfDoneOnARunningBlockStartsItAgainWithItsTimer() throws {
        let block = blockNow()
        let (model, queue) = try makeModel(block)
        model.startTimer(blockId: "b1")
        let before = try XCTUnwrap(model.focus.timer)
        XCTAssertEqual(block.state, Block.stateStarted)

        model.finishBlock("b1")
        XCTAssertEqual(block.state, Block.stateDone)
        XCTAssertNil(model.focus.timer)
        XCTAssertEqual(model.undo.toast?.line, "Module A is done.")

        model.undo.undo()
        XCTAssertEqual(block.state, Block.stateStarted)
        let after = try XCTUnwrap(model.focus.timer)
        XCTAssertNotEqual(after.id, before.id, "the server has ended the old one")
        XCTAssertEqual(after.startedAt, before.startedAt)
        XCTAssertEqual(after.endsAt, before.endsAt)
        XCTAssertFalse(model.focus.isShowing)
        XCTAssertEqual(try types(queue), ["start_block", "start_timer", "stop_timer", "tick_block",
                                          "untick_block", "start_timer", "start_block"])
    }

    func testUndoOfDoneOnAPlannedBlockPlansItAgain() throws {
        let block = blockNow()
        let (model, queue) = try makeModel(block)
        model.finishBlock("b1")
        model.undo.undo()
        XCTAssertEqual(block.state, Block.statePlanned)
        XCTAssertNil(model.focus.timer)
        XCTAssertEqual(try types(queue), ["tick_block", "untick_block"])
    }

    func testNotNeededFromTheTimerHasUndoToo() throws {
        let block = blockNow()
        let (model, queue) = try makeModel(block)
        model.startTimer(blockId: "b1")
        model.removeBlock("b1")
        XCTAssertEqual(block.state, Block.stateNotNeeded)
        XCTAssertEqual(model.undo.toast?.line, "Module A is off the day.")
        model.undo.undo()
        XCTAssertEqual(block.state, Block.stateStarted)
        XCTAssertNotNil(model.focus.timer)
        XCTAssertEqual(try types(queue).suffix(3), ["not_needed_block", "start_timer", "start_block"])
    }

    /// Whichever button or alert asks: a shift would then "run over" for 3 hours after it.
    func testNoTimerStartsOnAFixedBlock() throws {
        let block = blockNow()
        block.kind = "fixed"
        let (model, queue) = try makeModel(block)
        model.startTimer(blockId: "b1")
        XCTAssertNil(model.focus.timer)
        XCTAssertEqual(block.state, Block.statePlanned)
        XCTAssertEqual(try types(queue), [])
    }

    func testNoTimerStartsOnAFinishedBlock() throws {
        let (model, queue) = try makeModel(blockNow(state: Block.stateDone))
        model.startTimer(blockId: "b1")
        XCTAssertNil(model.focus.timer)
        XCTAssertEqual(try types(queue), [])
    }

    func testExtendQueuesExtendTimer() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        bench.controller.extend()
        XCTAssertEqual(bench.controller.timer?.extendedMinutes, 25)
        let pending = try bench.queue.pending()
        XCTAssertEqual(pending.map { $0.type }, ["start_timer", "extend_timer"])
        XCTAssertEqual(pending[1].dataObject["timer_id"] as? String, bench.controller.timer?.id)
        XCTAssertEqual(pending[1].dataObject["minutes"] as? Int, 25)
    }

    func testDoneStopsTheTimerAndTicksTheBlock() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        let id = try XCTUnwrap(bench.controller.timer?.id)
        bench.controller.done()

        XCTAssertNil(bench.controller.timer)
        XCTAssertFalse(bench.controller.isPresented)
        let pending = try bench.queue.pending()
        XCTAssertEqual(pending.map { $0.type }, ["start_timer", "stop_timer", "tick_block"])
        XCTAssertEqual(pending[1].dataObject["timer_id"] as? String, id)
        XCTAssertEqual(pending[1].dataObject["outcome"] as? String, "done")
        XCTAssertEqual(pending[2].dataObject["block_id"] as? String, "b1")
        XCTAssertEqual(bench.block.state, Block.stateDone)
    }

    /// The tick rebuilds the alerts, and that puts back the end of whatever timer is still there.
    func testTheTimerIsGoneBeforeItsBlockIsTicked() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        var timers: [String?] = []
        bench.queue.onBlocksChanged = { timers.append(bench.controller.timer?.id) }
        bench.controller.done()
        XCTAssertEqual(timers, [nil])
    }

    func testNotNeededStopsTheTimerAndMarksTheBlock() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        bench.controller.notNeeded()
        let pending = try bench.queue.pending()
        XCTAssertEqual(pending.map { $0.type }, ["start_timer", "stop_timer", "not_needed_block"])
        XCTAssertEqual(pending[1].dataObject["outcome"] as? String, "not_needed")
        XCTAssertNil(bench.controller.timer)
    }

    /// Replan from the timer opens Today's per-block sheet; nothing is queued and the timer runs on.
    func testReplanOpensTheSheetAndKeepsTheTimer() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        bench.controller.replan()
        XCTAssertEqual(try types(bench.queue), ["start_timer"])
        XCTAssertNotNil(bench.controller.timer)
        XCTAssertFalse(bench.controller.isShowing)
        XCTAssertTrue(bench.controller.replanRequested)
    }

    func testTheRunningTimerSurvivesARelaunch() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        bench.controller.extend()
        let saved = try XCTUnwrap(bench.controller.timer)

        let relaunched = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { self.start })
        XCTAssertEqual(relaunched.timer, saved)
        XCTAssertTrue(relaunched.isPresented)

        bench.controller.done()
        let afterDone = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { self.start })
        XCTAssertNil(afterDone.timer)
    }

    /// A timer that ran out while the app was away is kept for Done, but not shown again and
    /// not counted as running (so it cannot hold the 22:00 lock on "running only").
    func testAnExpiredTimerIsKeptButNotShownOrRunning() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        let saved = try XCTUnwrap(bench.controller.timer)
        let after = saved.endsAt.addingTimeInterval(30 * 60)
        let relaunched = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { after })
        XCTAssertEqual(relaunched.timer, saved)
        XCTAssertFalse(relaunched.isShowing)
        XCTAssertFalse(relaunched.isRunning(at: after))
        XCTAssertTrue(relaunched.isRunning(at: saved.startedAt.addingTimeInterval(60)))
    }

    func testALongFinishedTimerIsNotRestored() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        let muchLater = start.addingTimeInterval(24 * 3600)
        let relaunched = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { muchLater })
        XCTAssertNil(relaunched.timer)
    }

    /// R5: a timer forgotten after 6 hours is stopped on the server, once.
    func testAForgottenTimerIsStoppedOnTheServer() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        let id = try XCTUnwrap(bench.controller.timer?.id)
        let muchLater = start.addingTimeInterval(24 * 3600)
        let relaunched = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { muchLater })
        relaunched.actions = BlockActions(queue: bench.queue)
        XCTAssertEqual(try types(bench.queue), ["start_timer", "stop_timer"])
        XCTAssertEqual(try bench.queue.pending()[1].dataObject["timer_id"] as? String, id)

        let again = FocusTimerController(defaults: bench.defaults, systemFeatures: false, now: { muchLater })
        again.actions = BlockActions(queue: bench.queue)
        XCTAssertEqual(try types(bench.queue).count, 2)
    }

    // MARK: - Paused

    func testAPausedTimerStandsStill() {
        var timer = state(planned: 60)
        timer.pausedAt = start.addingTimeInterval(20 * 60)
        let later = start.addingTimeInterval(90 * 60)
        XCTAssertEqual(timer.clockLeft(at: later), "40:00")
        XCTAssertEqual(timer.progress(at: later), 1.0 / 3, accuracy: 0.0001)
        XCTAssertFalse(timer.isOver(at: later))
        XCTAssertEqual(timer.end(at: later), later.addingTimeInterval(40 * 60), "it still needs its time")
        XCTAssertEqual(timer.spokenLeft(at: later), "Paused, 40 minutes left")
        // Paused after its end: nothing left, and still not over.
        timer.pausedAt = start.addingTimeInterval(70 * 60)
        XCTAssertEqual(timer.clockLeft(at: later), "0:00")
        XCTAssertFalse(timer.isOver(at: later))
    }

    func testTheTimeAPausedTimerStillNeedsIsTaken() throws {
        var timer = state(planned: 60)
        timer.pausedAt = start.addingTimeInterval(20 * 60)
        let now = start.addingTimeInterval(3 * 3600)
        let end = now.addingTimeInterval(40 * 60)
        XCTAssertEqual(QuickWhen.taken([], day: "2027-01-15", timer: timer, now: now).first?.end, end)
        let bench = try makeBench(now: start)
        XCTAssertEqual(NowSummary.span(bench.block, timer: timer, at: now)?.end, end)
        let card = NowCard(block: bench.block, isCurrent: true, now: now, timer: timer)
        XCTAssertEqual(card.countNow, NowCard.Count(number: "40:00", unit: "Paused"))
    }

    /// An older save has none of the new fields, and a new one keeps them.
    func testAPausedTimerIsKept() throws {
        var timer = state()
        let plain = String(decoding: try JSONEncoder().encode(timer), as: UTF8.self)
        for field in ["pausedAt", "isFromServer", "isKnown"] { XCTAssertFalse(plain.contains(field)) }
        timer.pausedAt = start
        timer.isFromServer = true
        timer.isKnown = true
        XCTAssertEqual(try JSONDecoder().decode(FocusTimerState.self, from: try JSONEncoder().encode(timer)), timer)
    }

    func testPauseAndResumeKeepTheTimeLeft() throws {
        let bench = try makeBench(now: start)
        var moment = start
        let controller = FocusTimerController(defaults: nil, systemFeatures: false, now: { moment })
        controller.actions = BlockActions(queue: bench.queue)
        controller.start(block: bench.block)
        let first = try XCTUnwrap(controller.timer)
        for round in 1...3 {
            moment += 5 * 60
            controller.pause()
            XCTAssertFalse(controller.isRunning(at: moment))
            controller.extend()
            XCTAssertEqual(controller.timer?.extendedMinutes, 0, "no more time while it stands still")
            moment += 30 * 60
            controller.resume()
            XCTAssertEqual(controller.timer?.minutesLeft(at: moment), 50 - 5 * round)
            XCTAssertTrue(controller.isRunning(at: moment))
        }
        let pending = try bench.queue.pending()
        XCTAssertEqual(pending.map { $0.type }, ["start_timer", "stop_timer", "start_timer", "stop_timer", "start_timer",
                                                 "stop_timer", "start_timer"])
        XCTAssertEqual(pending[1].dataObject["timer_id"] as? String, first.id)
        XCTAssertEqual(pending[1].dataObject["outcome"] as? String, "stopped")
        XCTAssertEqual(pending[2].dataObject["minutes"] as? Int, 45)
        XCTAssertNotEqual(controller.timer?.id, first.id)
        XCTAssertEqual(bench.block.state, Block.statePlanned, "only the timer changes")
    }

    func testDoneOnAPausedTimerDoesNotStopItTwice() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        bench.controller.pause()
        bench.controller.done()
        XCTAssertEqual(try types(bench.queue), ["start_timer", "stop_timer", "tick_block"])
    }

    func testAForgottenPausedOrLaptopTimerIsOnlyDropped() throws {
        let bench = try makeBench(now: start)
        for isPaused in [true, false] {
            var old = state()
            if isPaused { old.pausedAt = start } else { old.isFromServer = true }
            bench.defaults.set(try JSONEncoder().encode(old), forKey: FocusTimerController.defaultsKey)
            let nextDay = FocusTimerController(defaults: bench.defaults, systemFeatures: false,
                                               now: { self.start.addingTimeInterval(24 * 3600) })
            nextDay.actions = BlockActions(queue: bench.queue)
            XCTAssertNil(nextDay.timer)
            XCTAssertNil(bench.defaults.data(forKey: FocusTimerController.defaultsKey))
        }
        XCTAssertEqual(try types(bench.queue), [])
    }

    /// Undo of a Done on a paused timer: it runs again, with the time it had.
    func testUndoOfDoneOnAPausedTimerRunsIt() throws {
        let bench = try makeBench(now: start)
        var old = state(planned: 60)
        old.pausedAt = start.addingTimeInterval(-30 * 60)
        old.startedAt = start.addingTimeInterval(-50 * 60)
        old.isFromServer = true
        old.isKnown = true
        bench.controller.restore(old)
        let back = try XCTUnwrap(bench.controller.timer)
        XCTAssertNil(back.pausedAt)
        XCTAssertNil(back.isFromServer)
        XCTAssertNil(back.isKnown)
        XCTAssertEqual(back.minutesLeft(at: start), 40)
        XCTAssertEqual(try bench.queue.pending().map { $0.dataObject["minutes"] as? Int }, [40])
    }

    // MARK: - The timer from the server

    private func server(_ id: String, _ block: String = "b1", from: Int = 0, minutes: Int = 60, paused: Int? = nil) -> ServerTimer {
        func text(_ minute: Int) -> String { ISOTime.string(from: start.addingTimeInterval(TimeInterval(minute * 60))) }
        return ServerTimer(id: id, blockId: block, state: paused == nil ? "running" : "paused", countsFrom: text(from),
                           endsAt: text(from + minutes), pausedAt: paused.map(text))
    }

    private func follow(_ bench: Bench, _ timer: ServerTimer?, isWaiting: Bool = false) {
        bench.controller.follow(timer, block: { $0 == "b1" || $0 == "b2" ? bench.block : nil }, isWaiting: isWaiting)
    }

    func testTheLaptopsTimerComesPausesAndGoes() throws {
        let bench = try makeBench(now: start)
        follow(bench, server("lap", from: -10))
        var timer = try XCTUnwrap(bench.controller.timer)
        XCTAssertEqual(timer.id, "lap")
        XCTAssertEqual(timer.title, bench.block.title)
        XCTAssertEqual(timer.minutesLeft(at: start), 50)
        XCTAssertEqual(timer.isFromServer, true)
        XCTAssertEqual(bench.controller.arrivedId, "lap")
        XCTAssertFalse(bench.controller.isPresented, "whether to open is for the screen to say")

        follow(bench, server("lap", from: -10, paused: 0))
        timer = try XCTUnwrap(bench.controller.timer)
        XCTAssertEqual(timer.pausedAt, start)
        XCTAssertEqual(timer.minutesLeft(at: start.addingTimeInterval(3600)), 50)

        // Resumed there: a new id on the same block, which opens nothing.
        follow(bench, server("lap2", from: 5))
        XCTAssertEqual(bench.controller.timer?.id, "lap2")
        XCTAssertEqual(bench.controller.arrivedId, "lap")

        follow(bench, nil)
        XCTAssertNil(bench.controller.timer)
        follow(bench, server("lap3", from: 5))
        XCTAssertEqual(bench.controller.arrivedId, "lap", "the same block again")
        follow(bench, server("lap4", "b2", from: 5))
        XCTAssertEqual(bench.controller.arrivedId, "lap4")
        XCTAssertEqual(try types(bench.queue), [], "nothing is sent back")
    }

    func testHisOwnWaitingChangeBeatsTheServersAnswer() throws {
        let bench = try makeBench(now: start)
        XCTAssertFalse(bench.queue.timerWaits)
        bench.controller.start(block: bench.block)
        let mine = try XCTUnwrap(bench.controller.timer)
        XCTAssertTrue(bench.queue.timerWaits)
        follow(bench, server("lap", "b2"), isWaiting: true)
        XCTAssertEqual(bench.controller.timer, mine)
        // Turned down again and again, it holds nothing back any more.
        try XCTUnwrap(try bench.queue.pending().first).errorAnswers = ActionQueue.stuckAfter
        XCTAssertFalse(bench.queue.timerWaits)
        // One the server never named stays, and once named it takes the server's times.
        follow(bench, nil)
        XCTAssertEqual(bench.controller.timer, mine)
        follow(bench, server(mine.id, from: 1, minutes: 75))
        XCTAssertEqual(bench.controller.timer?.minutesLeft(at: start), 76)
        XCTAssertNil(bench.controller.timer?.isFromServer, "still begun here")
        XCTAssertTrue(bench.controller.isPresented)
        follow(bench, nil)
        XCTAssertNil(bench.controller.timer)
    }

    /// Begun here, then changed on the laptop: the "Time Is Up" alert goes or moves with it.
    func testTheEndAlertFollowsTheLaptop() throws {
        let bench = try makeBench(now: start)
        let controller = bench.controller
        func at(_ minute: Int) -> Date { start.addingTimeInterval(TimeInterval(minute * 60)) }
        controller.start(block: bench.block)
        let id = try XCTUnwrap(controller.timer?.id)
        XCTAssertEqual(controller.endAlertAt, at(50))
        follow(bench, server(id, minutes: 75))
        XCTAssertEqual(controller.endAlertAt, at(75), "made longer")
        follow(bench, server(id, minutes: 75, paused: 0))
        XCTAssertNil(controller.endAlertAt, "paused")
        follow(bench, server("lap", minutes: 80))
        XCTAssertNil(controller.endAlertAt, "resumed there: the laptop's own, which may stop while the phone sleeps")
        follow(bench, nil)
        XCTAssertNil(controller.timer)

        controller.start(block: bench.block)
        follow(bench, server(try XCTUnwrap(controller.timer?.id)))
        XCTAssertEqual(controller.endAlertAt, at(60))
        follow(bench, nil)
        XCTAssertNil(controller.endAlertAt, "stopped")

        controller.start(block: bench.block)
        XCTAssertNotNil(controller.endAlertAt)
        bench.block.state = Block.stateDone
        controller.stopIfFinished([bench.block])
        XCTAssertNil(controller.endAlertAt, "completed")
    }

    /// The server took the start, the sync after it was lost, and the laptop ended the timer meanwhile.
    func testATimerTheServerTookGoesWhenItNamesNone() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        bench.controller.startTaken("another")
        follow(bench, nil)
        XCTAssertNotNil(bench.controller.timer)
        bench.controller.startTaken(bench.controller.timer?.id)
        follow(bench, nil)
        XCTAssertNil(bench.controller.timer)
        XCTAssertNil(bench.controller.endAlertAt)
    }

    /// Its block was ended on the laptop: the timer goes with its alert, and nothing more is sent for it.
    func testARefusedStartTakesTheTimerAway() throws {
        let bench = try makeBench(now: start)
        bench.controller.start(block: bench.block)
        let id = try XCTUnwrap(bench.controller.timer?.id)
        bench.controller.refused(.startTimer(id: "older", blockId: "b1"))
        XCTAssertNotNil(bench.controller.timer, "another one's")
        bench.controller.refused(.startTimer(id: id, blockId: "b1"))
        XCTAssertNil(bench.controller.timer)
        XCTAssertNil(bench.controller.endAlertAt)
        XCTAssertEqual(try types(bench.queue), ["start_timer"])
        XCTAssertEqual(try bench.queue.pending().first?.targetTitle, bench.block.title, "so the message can name it")
    }

    func testATimerOnABlockThePhoneDoesNotHaveIsLeftAlone() throws {
        let bench = try makeBench(now: start)
        follow(bench, server("lap", "elsewhere"))
        XCTAssertNil(bench.controller.timer)
    }

    /// A server that counts the timers gives a late start the whole length, from the whole minute; an
    /// older one, what is left of the block (testStartQueuesStartTimerAndShowsTheTimer).
    func testALateStartKeepsTheWholeLengthWhenTheServerCounts() throws {
        let late = start.addingTimeInterval(30)
        let bench = try makeBench(now: start)
        let controller = FocusTimerController(defaults: nil, systemFeatures: false, now: { late })
        controller.actions = BlockActions(queue: bench.queue)
        controller.followsServer = { true }
        controller.start(block: bench.block)
        XCTAssertEqual(controller.timer?.startedAt, start)
        XCTAssertEqual(controller.timer?.plannedMinutes, 60)
        XCTAssertEqual(try bench.queue.pending().first?.dataObject["minutes"] as? Int, 60)
    }

    /// A was started late and paused by starting B on the laptop. Opened here after its planned end, it
    /// runs on at once, with the time the server says it had left.
    func testOpeningAStartedBlockPastItsEndResumesIt() throws {
        let late = start.addingTimeInterval(80 * 60)
        let bench = try makeBench(now: start)
        let controller = FocusTimerController(defaults: nil, systemFeatures: false, now: { late })
        controller.actions = BlockActions(queue: bench.queue)
        controller.followsServer = { true }
        let other = Block(id: "b2", day: "2027-01-15", startAt: bench.block.startAt, endAt: bench.block.endAt, title: "B", kind: "study")
        let find: (String) -> Block? = { $0 == "b2" ? other : bench.block }
        controller.follow(server("lap", "b2", from: 60), block: find, isWaiting: false)

        controller.start(block: bench.block, resuming: true)
        let mine = try XCTUnwrap(controller.timer)
        XCTAssertNotEqual(mine.isUntold, true)
        XCTAssertEqual(try types(bench.queue), ["stop_timer", "start_timer"])
        controller.follow(server("lap", "b2", from: 60), block: find, isWaiting: bench.queue.timerWaits)
        XCTAssertEqual(controller.timer?.blockId, "b1", "B does not come back over it")
        // Only a guess until the server answers, so its overrun is not sent.
        controller.extend()
        XCTAssertEqual(try bench.queue.pending().last?.dataObject["minutes"] as? Int, 25)

        controller.follow(server(mine.id, from: 45, minutes: 85), block: find, isWaiting: false)
        XCTAssertEqual(controller.timer?.id, mine.id)
        XCTAssertEqual(controller.timer?.minutesLeft(at: late), 50)
        XCTAssertNil(controller.timer?.isUntold)
    }

    func testClockLeftCountsSeconds() {
        let timer = state(planned: 25)
        XCTAssertEqual(timer.clockLeft(at: start), "25:00")
        XCTAssertEqual(timer.clockLeft(at: start.addingTimeInterval(23)), "24:37")
        XCTAssertEqual(timer.clockLeft(at: start.addingTimeInterval(25 * 60)), "0:00")
        XCTAssertEqual(timer.clockLeft(at: start.addingTimeInterval(40 * 60)), "0:00")
        var long = timer
        long.extend(by: 50)
        XCTAssertEqual(long.clockLeft(at: start), "1:15:00")
    }

    // MARK: - The dial

    func testAQuarterTurnAddsFifteen() {
        var turn = DialTurn()
        XCTAssertFalse(turn.move(angle: 0.25, left: 15), "the first touch only takes hold")
        for angle in [0.3, 0.35, 0.4, 0.45, 0.5] { _ = turn.move(angle: angle, left: 15) }
        XCTAssertEqual(turn.end(left: 15), 15)
        XCTAssertNil(turn.minutes)
    }

    func testACancelledTurnAddsNothingToTheNextTouch() {
        var turn = DialTurn()
        _ = turn.move(angle: 0.25, left: 15)
        _ = turn.move(angle: 0.5, left: 15)
        turn.cancel()
        _ = turn.move(angle: 0.9, left: 15)
        XCTAssertEqual(turn.end(left: 15), 0)
    }

    func testTheDialTurnsPastTheTop() {
        var turn = DialTurn()
        _ = turn.move(angle: 0.9, left: 54)
        _ = turn.move(angle: 0.1, left: 54)
        XCTAssertEqual(turn.minutes ?? 0, 66, accuracy: 0.001)
    }
}
