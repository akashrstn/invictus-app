import XCTest
import SwiftData
@testable import Invictus

/// What the one card on the Lock Screen shows, and what its buttons do. No Live Activity is made here.
@MainActor
final class CardPlanTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Int) -> Date { base.addingTimeInterval(TimeInterval(minutes * 60)) }

    private func block(_ id: String, _ from: Int, _ to: Int, title: String = "Module A", kind: String = "study",
                       link: String = "none", state: String = Block.statePlanned) -> Block {
        Block(id: id, day: DayKey.key(for: at(from)), startAt: ISOTime.string(from: at(from)), endAt: ISOTime.string(from: at(to)),
              title: title, kind: kind, linkType: link, link: link == "routine" ? title : nil, state: state)
    }

    private func timer(on id: String, from: Int, minutes: Int) -> FocusTimerState {
        FocusTimerState(id: "t-" + id, blockId: id, title: "Module A", firstStep: "Open the book", area: "education",
                        areaHex: "#3FAFF3", startedAt: at(from), plannedMinutes: minutes, extendedMinutes: 0)
    }

    private func plan(_ blocks: [Block], timer: FocusTimerState? = nil, rest: GymRest? = nil, at minute: Int,
                      steps: [String] = [], ticked: Set<Int> = []) -> CardPlan {
        CardPlan.make(blocks: blocks, timer: timer, rest: rest, light: { _ in [] }, now: at(minute)) { _ in
            steps.isEmpty ? nil : CardPlan.Steps(info: RoutineInfo(name: "R", steps: steps), ticked: ticked)
        }
    }

    func testTheRunningBlockLeadsAndTheNextWaitsForItsTime() {
        let made = plan([block("a", 0, 60, state: "started"), block("b", 90, 120)], timer: timer(on: "a", from: 0, minutes: 60), at: 10)
        XCTAssertEqual(made.now?.kind, .block)
        XCTAssertEqual(made.now?.blockId, "a")
        XCTAssertEqual(made.now?.endsAt, at(60))
        XCTAssertEqual(made.due?.blockId, "b")
        XCTAssertEqual(made.due?.startedAt, at(90))
    }

    /// One thing at a time: nothing comes up over a block that is still running, nor right behind it.
    func testNothingIsDueWhileABlockRunsIntoIt() {
        let blocks = [block("a", 0, 60, state: "started"), block("b", 60, 90)]
        XCTAssertNil(plan(blocks, timer: timer(on: "a", from: 0, minutes: 60), at: 10).due)
        // He ends it: the one whose time has come is the card.
        blocks[0].state = Block.stateDone
        let after = plan(blocks, at: 62)
        XCTAssertEqual(after.now?.kind, .due)
        XCTAssertEqual(after.now?.blockId, "b")
    }

    func testAShiftAsksForNothing() {
        let made = plan([block("s", 0, 60, kind: "fixed"), block("t", 90, 120, kind: "fixed")], at: 10)
        XCTAssertEqual(made, CardPlan())
    }

    func testAShortBlockStillAsksForHalfAnHour() {
        let water = [block("w", 0, 1, title: "Afternoon Water", kind: "health", link: "routine")]
        XCTAssertEqual(plan(water, at: 20).now?.detail, "Routine · 1 Min")
        XCTAssertNil(plan(water, at: 31).now)
    }

    func testARoutineShowsTheFirstStepNotTicked() {
        let morning = [block("m", 0, 30, title: "Morning Routine", kind: "health", link: "routine", state: "started")]
        let running = timer(on: "m", from: 0, minutes: 30)
        let card = plan(morning, timer: running, at: 5, steps: ["Water", "Teeth", "Face"], ticked: [1]).now
        XCTAssertEqual(card?.kind, .steps)
        XCTAssertEqual(card?.place, "Morning")
        XCTAssertEqual(card?.title, "Teeth")
        XCTAssertEqual(card?.detail, "Next: Face")
        XCTAssertEqual(card?.step, 2)
        XCTAssertEqual(plan(morning, timer: running, at: 5, steps: ["Water", "Teeth"], ticked: [1]).now?.detail, "Last Step")
        XCTAssertEqual(plan(morning, timer: running, at: 5, steps: ["Water", "Teeth"], ticked: [1, 2]).now?.kind, .block)
    }

    func testMedicationIsNotNamedOnTheLockScreen() throws {
        let morning = [block("m", 0, 30, title: "Morning", kind: "health", link: "routine", state: "started")]
        let card = try XCTUnwrap(plan(morning, timer: timer(on: "m", from: 0, minutes: 30), at: 5,
                                      steps: ["Water", "Take the tablets"]).now)
        XCTAssertTrue(card.isPrivate, "the next step names it")
        let locked = card.forLockScreen
        XCTAssertEqual(locked.title, "Next Step")
        XCTAssertNil(locked.detail)
        XCTAssertEqual(card.title, "Water", "the open phone still says it")
        XCTAssertFalse(PrivateWords.found(in: "Tabletop game"))
    }

    func testARestTakesTheCardAndGivesItBack() {
        let gym = [block("g", 0, 60, title: "Gym: Pull", kind: "health", link: "split", state: "started")]
        let set = GymNextSet(split: "Pull", slot: "row", exercise: "Cable row", setNo: 3, load: "50 kg × 10 Reps")
        let rest = GymRest(exercise: "Cable row", setNo: 2, next: "Set 3 of Cable row", startedAt: at(10), seconds: 120, set: set)
        let resting = plan(gym, timer: timer(on: "g", from: 0, minutes: 60), rest: rest, at: 11).now
        XCTAssertEqual(resting?.kind, .rest)
        XCTAssertEqual(resting?.title, "Set 3 of Cable row")
        XCTAssertEqual(resting?.detail, "50 kg × 10 Reps")
        XCTAssertEqual(plan(gym, timer: timer(on: "g", from: 0, minutes: 60), at: 11).now?.kind, .block)
        XCTAssertEqual(plan(gym, timer: timer(on: "g", from: 0, minutes: 60), rest: rest, at: 30).now?.kind, .block, "long over")
    }

    func testTheShownListKeepsTheNewest() {
        var ids = RecentIds()
        for n in 0..<20 { ids.insert("\(n)") }
        XCTAssertEqual(ids.ids.count, RecentIds.limit)
        XCTAssertTrue(ids.contains("19"))
        XCTAssertFalse(ids.contains("0"))
    }

    // MARK: - The buttons

    private func makeModel(_ block: Block) throws -> (AppModel, ActionQueue) {
        let container = try makeContainer(inMemory: true)
        container.mainContext.insert(block)
        try container.mainContext.save()
        let model = AppModel(container: container,
                             options: LaunchOptions(arguments: ["-unpaired"], environment: ["XCTestConfigurationFilePath": "x"]),
                             tokens: TokenStore(useKeychain: false))
        let server = FixtureServer()
        let queue = ActionQueue(context: container.mainContext,
                                api: APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil }))
        model.focus.actions = BlockActions(queue: queue)
        model.routines.perform = { try? queue.enqueue($0) }
        return (model, queue)
    }

    private func blockNow(_ link: String = "none") -> Block {
        let now = AppClock.now()
        return Block(id: "b1", day: DayKey.key(for: now), startAt: ISOTime.string(from: now.addingTimeInterval(-600)),
                     endAt: ISOTime.string(from: now.addingTimeInterval(3000)), title: "Morning", kind: "health", linkType: link,
                     link: link == "routine" ? "Morning" : nil)
    }

    func testStartMoreAndDoneFromTheCard() async throws {
        let block = blockNow()
        let (model, _) = try makeModel(block)
        await model.press(.start, blockId: "b1", step: 0)
        XCTAssertEqual(block.state, Block.stateStarted)
        await model.press(.more, blockId: "another", step: 0)
        XCTAssertEqual(model.focus.timer?.extendedMinutes, 0, "an old card for another block changes nothing")
        await model.press(.more, blockId: "b1", step: 0)
        XCTAssertEqual(model.focus.timer?.extendedMinutes, 25)
        await model.press(.done, blockId: "b1", step: 0)
        XCTAssertEqual(block.state, Block.stateDone)
        XCTAssertNil(model.focus.timer)
    }

    func testNextTicksTheStepAndTheLastOneEndsTheRoutine() async throws {
        let block = blockNow("routine")
        let (model, _) = try makeModel(block)
        model.routines.serverUpdate(RoutinesPayload(routines: [RoutineInfo(name: "Morning", steps: ["Water", "Teeth"])],
                                                    canAdd: false, short: [], runs: []))
        await model.press(.start, blockId: "b1", step: 0)
        await model.press(.next, blockId: "b1", step: 1)
        XCTAssertTrue(model.routines.isTicked(routine: "Morning", day: block.day, step: 1))
        // The same button pressed twice before the card moved on: still ticked.
        await model.press(.next, blockId: "b1", step: 1)
        XCTAssertTrue(model.routines.isTicked(routine: "Morning", day: block.day, step: 1))
        XCTAssertEqual(block.state, Block.stateStarted)
        await model.press(.next, blockId: "b1", step: 2)
        XCTAssertEqual(block.state, Block.stateDone)
    }

    // MARK: - The shared folder's name

    private func provision(groups: [String]) throws -> Data {
        let plist: [String: Any] = ["Entitlements": ["com.apple.security.application-groups": groups]]
        let xml = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        return Data([0x30, 0x82, 0x00]) + xml + Data([0x00, 0xFF])
    }

    /// SideStore signs the group with the team's id on its end, and iOS knows it only by that.
    func testTheSharedFolderHasTheNameItWasSignedWith() throws {
        let signed = AppGroup.plainName + ".EXAMPLE123"
        XCTAssertEqual(AppGroup.name(fromProvision: try provision(groups: ["group.example.other", signed])), signed)
        XCTAssertEqual(AppGroup.name(fromProvision: try provision(groups: [signed, AppGroup.plainName])), AppGroup.plainName)
        XCTAssertNil(AppGroup.name(fromProvision: try provision(groups: ["group.example.other"])))
        XCTAssertNil(AppGroup.name(fromProvision: Data("no plist".utf8)))
    }

    func testLinksFromTheCard() throws {
        XCTAssertEqual(CardLink(CardLink.log.url), .log)
        XCTAssertNil(CardLink(try XCTUnwrap(URL(string: "https://example.invalid/log"))))
        XCTAssertNil(CardLink(try XCTUnwrap(URL(string: "invictus://elsewhere"))))
    }
}
