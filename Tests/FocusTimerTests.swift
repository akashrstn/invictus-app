import XCTest
import SwiftData
import SwiftUI
import WebKit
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

    /// The same moment over each moving picture ("timer-trail-dark.png" and so on).
    func testSceneSnapshots() {
        for scene in TimerScene.allCases where scene != .dial {
            XCTAssertNotNil(scene.poster, "no first picture for \(scene.rawValue)")
            let view = FocusTimerView(state: state(planned: 90), fixedNow: start.addingTimeInterval(32 * 60), scene: scene)
            XCTAssertEqual(Snapshot.write(view, name: "timer-\(scene.rawValue)").count, 2)
        }
    }

    /// Each picture really draws in a web view, from the files in the app.
    func testScenesDraw() async throws {
        let page = SceneFiles.page()
        page.frame = CGRect(origin: .zero, size: Snapshot.size)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.addSubview(page)
        window.isHidden = false
        defer { window.isHidden = true }
        let moment = Date()
        for kind in TimerScene.allCases where kind != .dial {
            var last = "no answer"
            for _ in 0..<120 {
                try await Task.sleep(for: .milliseconds(250))
                guard (try? await page.evaluateJavaScript("typeof Scene === 'object'")) as? Bool == true else { continue }
                if last == "no answer" {
                    let call = SceneFiles.call(kind, from: moment.addingTimeInterval(-600), to: moment.addingTimeInterval(900), calm: false)
                    _ = try? await page.evaluateJavaScript(call + ";1")
                }
                last = (try? await page.evaluateJavaScript("JSON.stringify(Scene.state())")) as? String ?? "asked"
                if last.contains("\"drawn\":true") { break }
            }
            print("scene \(last)")
            XCTAssertTrue(last.contains("\"drawn\":true"), "\(kind.rawValue) drew nothing: \(last)")
            // It fades in over 0.6 s.
            try await Task.sleep(for: .seconds(1))
            if let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !folder.isEmpty,
               let image = try? await page.takeSnapshot(configuration: nil), let data = image.pngData() {
                try? data.write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("scene-\(kind.rawValue).png"))
            }
        }
    }

    func testScenePickAndFiles() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "scene.tests"))
        defaults.removePersistentDomain(forName: "scene.tests")
        XCTAssertEqual(TimerScene.picked(for: .education, in: defaults), .trail)
        TimerScene.tide.save(for: .education, in: defaults)
        XCTAssertEqual(TimerScene.picked(for: .education, in: defaults), .tide)
        XCTAssertEqual(TimerScene.picked(for: .applications, in: defaults), .wind)
        XCTAssertNil(SceneFiles.file(for: try XCTUnwrap(URL(string: "invictus-scene://app/../Info.plist"))))
        let film = try XCTUnwrap(SceneFiles.file(for: try XCTUnwrap(URL(string: "invictus-scene://app/shots.js"))))
        XCTAssertTrue(FileManager.default.fileExists(atPath: film.path))
        XCTAssertEqual(SceneFiles.type(of: "mn.webp"), "image/webp")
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
                                          "untick_block", "start_block", "start_timer"])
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
        XCTAssertEqual(try types(queue).suffix(3), ["not_needed_block", "start_block", "start_timer"])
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
