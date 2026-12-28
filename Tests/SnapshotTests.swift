import XCTest
import SwiftUI
import SwiftData
import UIKit
@testable import Invictus

/// Renders a view as an iPhone screen (393 x 852 points, scale 2), light and dark.
/// With SNAPSHOT_DIR set (CI), writes `<name>-light.png` and `<name>-dark.png` there;
/// without it the images are still rendered, which proves the view renders.
@MainActor
enum Snapshot {
    static let size = CGSize(width: 393, height: 852)

    @discardableResult
    static func write<V: View>(_ view: V, name: String, size: CGSize = Snapshot.size) -> [UIImage] {
        var images: [UIImage] = []
        let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        for (scheme, suffix) in [(ColorScheme.light, "light"), (ColorScheme.dark, "dark")] {
            let content = view
                .environment(\.isSnapshot, true)
                .environment(\.colorScheme, scheme)
                .frame(width: size.width, height: size.height)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            renderer.proposedSize = ProposedViewSize(size)
            guard let image = renderer.uiImage else { continue }
            images.append(image)
            if let folder, let data = image.pngData() {
                let directory = URL(fileURLWithPath: folder, isDirectory: true)
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try? data.write(to: directory.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        return images
    }
}

@MainActor
final class SnapshotTests: XCTestCase {
    private let day: TimeInterval = 86_400

    /// A store filled from the fixture server (in-process, no network), and a model on it.
    private func filledModel(plannerTasks: Bool = false, tomorrow: Bool = false, away: Bool = false,
                             now: @escaping () -> Date = { AppClock.now() }) async throws -> AppModel {
        let container = try makeContainer(inMemory: true)
        let server = FixtureServer(supportsPlannerTasks: plannerTasks, tomorrow: tomorrow, away: away, now: now)
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: container, api: api)
        await engine.syncNow()
        XCTAssertFalse(try container.mainContext.fetch(FetchDescriptor<Block>()).isEmpty)
        return AppModel(container: container,
                        options: LaunchOptions(arguments: [], environment: [:]),
                        tokens: TokenStore(useKeychain: false),
                        signatureClock: SignatureClock(expiry: Date().addingTimeInterval(1.5 * day)))
    }

    private func assertRendered(_ images: [UIImage], size: CGSize = Snapshot.size, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(images.count, 2, "light and dark", file: file, line: line)
        for image in images {
            XCTAssertEqual(image.size.width, size.width, file: file, line: line)
            XCTAssertEqual(image.size.height, size.height, file: file, line: line)
        }
    }

    func testTabShellToday() async throws {
        let model = try await filledModel()
        let view = TabShell(selection: .today).environment(model).modelContainer(model.container)
        assertRendered(Snapshot.write(view, name: "today"))
    }

    /// Today on the fixture day at 08:20 London time: Module A is current, the shift opened with Start.
    func testTodayMorning() async throws {
        let model = try await filledModel()
        let day = DayKey.key(for: Date())
        let morning = try XCTUnwrap(DayKey.date(day: day, hour: 8, minute: 20))
        let view = TodayView(now: morning).environment(model).modelContainer(model.container)
        assertRendered(Snapshot.write(view, name: "today-morning"))
    }

    /// Back after some quiet days, in the gap before the gym: the welcome back stands where the Now card does.
    func testTodayWelcomeBack() async throws {
        let moment = try XCTUnwrap(DayKey.date(day: DayKey.key(for: Date()), hour: 16, minute: 10))
        let model = try await filledModel(away: true, now: { moment })
        let payload = RestartPayload.fromCache(try SyncState.current(in: model.container.mainContext).restartJSON)
        let back = try XCTUnwrap(WelcomeBack.make(payload, blocks: try model.container.mainContext.fetch(FetchDescriptor<Block>()),
                                                  day: DayKey.key(for: moment), now: moment, until: moment.addingTimeInterval(6 * 3600)))
        let view = WelcomeBackCard(back: back, today: DayKey.key(for: moment), onStart: { _ in }, onElse: {}, onNotNow: {})
            .padding(Tokens.Space.s4)
        assertRendered(Snapshot.write(view, name: "today-back"))
    }

    /// Free the rest of today: the sheet at 08:20 with a study block on, and the card that stands there after.
    func testFreeRest() async throws {
        let moment = try XCTUnwrap(DayKey.date(day: DayKey.key(for: Date()), hour: 8, minute: 20))
        let model = try await filledModel(now: { moment })
        let day = DayKey.key(for: moment)
        let blocks = try model.container.mainContext.fetch(FetchDescriptor<Block>()).filter { $0.day == day }
        let rest = try XCTUnwrap(RestOfDay.make(blocks, day: day, now: moment, summary: NowSummary.make(blocks, now: moment),
                                                routines: model.routines.payload))
        assertRendered(Snapshot.write(FreeRestSheet(rest: rest) { _ in }, name: "free-rest"))
        let ideas = [NightChunk(id: "guitar-02", board: "Guitar", code: "GTR", title: "Guitar: second chord shape", min: 45,
                                first: "Tune the guitar", kind: "life"),
                     NightChunk(id: "hill-01", board: "Adventures", code: "", title: "Pick a hill walk", min: 30, first: "", kind: "life",
                                boardId: "adventures"),
                     NightChunk(id: "book-01", board: "Reading", code: "", title: "The next chapter", min: 0, first: "", kind: "life")]
        let card = RestCard(next: (title: "Free evening", start: moment.addingTimeInterval(3 * 3600)), returning: 1) {}
            .padding(Tokens.Space.s4)
        assertRendered(Snapshot.write(card, name: "rest-card"))
        let list = FeelLikeItList(ideas: ideas, free: FreeTime(start: moment, end: moment.addingTimeInterval(3 * 3600))) { _ in }
            .padding(Tokens.Space.s4)
        assertRendered(Snapshot.write(list, name: "feel-like-it"))
    }

    /// The day times: the morning question, the two tiles before he set any, the single row after,
    /// and the row for a block past an early bedtime.
    func testDayTimes() async throws {
        let model = try await filledModel()
        let context = model.container.mainContext
        let day = DayKey.key(for: Date())
        let tomorrow = DayKey.key(day, addingDays: 1)
        let morning = try XCTUnwrap(DayKey.date(day: day, hour: 8, minute: 20))
        context.insert(DaySetting(day: day, wakeTime: "08:30", sleepTime: "21:00"))
        try context.save()
        UserDefaults.standard.removeObject(forKey: DayTimesKeys.morningAnswered)
        UserDefaults.standard.removeObject(forKey: DayTimesKeys.kept)
        let view = VStack(spacing: Tokens.Space.s5) {
            MorningTimesCard(day: day, now: morning)
            DayTimesCard(day: tomorrow, now: morning)
            DayTimesCard(day: day, now: morning)
            OverflowRow(day: day, now: morning)
            Spacer(minLength: 0)
        }
        .padding(Tokens.Space.s4)
        .environment(model)
        .modelContainer(model.container)
        assertRendered(Snapshot.write(view, name: "day-times"))
    }

    /// Small tasks from the fixture: the library book carried 5 days (flagged) and the guitar,
    /// with a title typed and Education picked, so Add is live.
    func testSmallTasks() async throws {
        let model = try await filledModel()
        let view = SmallTasksView(now: Date(), title: "Buy stamps", area: "Education")
            .environment(model)
            .modelContainer(model.container)
        assertRendered(Snapshot.write(view, name: "small-tasks"))
    }

    func testTasks() async throws {
        let model = try await filledModel(plannerTasks: true)
        XCTAssertEqual(try SyncState.current(in: model.container.mainContext).plannerTasksEnabled, true)
        for list in PlannerTaskList.allCases {
            let view = SmallTasksView(list: list)
                .environment(model)
                .modelContainer(model.container)
            assertRendered(Snapshot.write(view, name: "tasks-\(list.rawValue)"))
        }
    }

    func testGym() async throws {
        let model = try await filledModel()
        let view = TabShell(selection: .gym).environment(model).modelContainer(model.container)
        assertRendered(Snapshot.write(view, name: "gym"))
    }

    /// Resting after a set: the bar on the exercise and on the set screen, with last time beside each set.
    func testGymResting() async throws {
        let model = try await filledModel()
        let pull = try XCTUnwrap(model.gym.payload.split(named: "Pull"))
        let row = pull.slots[0]
        model.gym.log(exercise: "Cable row", setNo: 1, reps: 10, weight: 52.5, split: "Pull")
        model.rest.start(exercise: "Cable row", setNo: 1, next: model.gym.whatIsNext(after: row, in: pull))
        let screens: [(String, AnyView)] = [
            ("gym-exercise", AnyView(GymExerciseScreen(split: pull, slot: row, route: .constant(.exercise(slot: row.key))))),
            ("gym-log", AnyView(GymLogSetScreen(split: pull, slot: row, setNo: 2, route: .constant(.log(slot: row.key, setNo: 2))))),
        ]
        for (name, screen) in screens {
            let view = screen.background(Tokens.Palette.dark.paper).environment(\.colorScheme, .dark)
                .environment(model).modelContainer(model.container)
            assertRendered(Snapshot.write(view, name: name))
        }
        model.rest.stop()
    }

    func testMoney() async throws {
        let model = try await filledModel()
        let payload = try moneyPayload()
        model.money.set(.init(payload: payload, fetchedAt: Date()))
        let view = TabShell(selection: .money).environment(model).modelContainer(model.container)
        assertRendered(Snapshot.write(view, name: "money"))
        model.money.set(nil)
    }

    func testMoneyAccounts() throws {
        let view = MoneyAccountsPage(payload: try moneyPayload(), back: {})
        assertRendered(Snapshot.write(view, name: "money-accounts"))
    }

    /// The You page on the fixture's invented minutes: a hit target with its tick, a running timer,
    /// a goal partly from a block marked done without a timer, and one not started. The page is
    /// taller than the screen, so its top and its foot (Settings) are two pictures.
    func testGoals() async throws {
        let model = try await filledModel()
        let json = FixtureGoals.payload(today: MoneyFormat.today(Date()))
        let payload = try GoalsPayload.decode(JSONSerialization.data(withJSONObject: json))
        model.goals.set(.init(payload: payload, fetchedAt: Date()))
        for (name, edge) in [("you", Alignment.top), ("you-foot", Alignment.bottom)] {
            let view = YouPage(goals: model.goals, refreshSoon: true)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: Snapshot.size.width, height: Snapshot.size.height, alignment: edge)
            assertRendered(Snapshot.write(view, name: name))
        }
        model.goals.set(nil)
    }

    private func moneyPayload() throws -> MoneyPayload {
        let json = FixtureMoney.payload(today: MoneyFormat.today(Date()))
        return try MoneyPayload.decode(JSONSerialization.data(withJSONObject: json))
    }

    func testPairing() async throws {
        let model = try await filledModel()
        let view = PairingView(form: PairingForm(address: "https://example.invalid", code: "123456"))
            .environment(model)
        assertRendered(Snapshot.write(view, name: "pairing"))
    }

    func testSettingsWithTheWarning() {
        let now = Date()
        let view = SettingsView(serverAddress: "https://example.invalid",
                                lastSynced: now.addingTimeInterval(-300),
                                version: "0.0.1 (1)",
                                clock: SignatureClock(expiry: now.addingTimeInterval(1.5 * day)),
                                now: now)
        assertRendered(Snapshot.write(view, name: "settings"))
    }

    func testSettingsEarlyInTheWeek() {
        let now = Date()
        let view = SettingsView(serverAddress: "https://example.invalid",
                                lastSynced: now.addingTimeInterval(-60 * 60 * 3),
                                version: "0.0.1 (1)",
                                clock: SignatureClock(expiry: now.addingTimeInterval(6 * day)),
                                now: now)
        assertRendered(Snapshot.write(view, name: "settings-calm"))
    }

    // MARK: - Plan tomorrow

    /// The screen drawn whole: taller than a phone, as a snapshot does not scroll.
    private func writeNight(_ model: AppModel, open: Set<NightFold> = [], height: CGFloat, name: String,
                            textSize: DynamicTypeSize = .large) {
        let size = CGSize(width: Snapshot.size.width, height: height)
        let view = NightView(open: open, onClose: {})
            .environment(model)
            .modelContainer(model.container)
            .dynamicTypeSize(textSize)
        assertRendered(Snapshot.write(view, name: name, size: size), size: size)
    }

    /// Tomorrow holds only its routines and the 14:00 lab: the free slots, and what waits below.
    func testNightPlan() async throws {
        let model = try await filledModel(plannerTasks: true, tomorrow: true)
        XCTAssertTrue(NightPayload.fromCache(try SyncState.current(in: model.container.mainContext).nightJSON).hasDay)
        writeNight(model, height: 1500, name: "night-plan")
    }

    /// Nothing on tomorrow yet: the server's event shows all the same.
    func testNightEmptyDay() async throws {
        writeNight(try await filledModel(), height: 1300, name: "night-empty")
    }

    /// Review, meals and gym, and the ideas inbox, all open.
    func testNightFolds() async throws {
        let model = try await filledModel(tomorrow: true)
        writeNight(model, open: Set(NightFold.allCases), height: 4200, name: "night-folds")
    }

    /// The largest text: rows grow with their titles and never lie over each other.
    func testNightLargestText() async throws {
        let model = try await filledModel(plannerTasks: true, tomorrow: true)
        writeNight(model, height: 4200, name: "night-largest-text", textSize: .accessibility5)
    }

    // MARK: - Stage 2 previews (N4 task 13)

    func testCapturePreview() {
        assertRendered(Snapshot.write(CapturePreview(), name: "stage2-capture"))
        assertRendered(Snapshot.write(CapturePreview(kind: .task, text: ""), name: "stage2-capture-task"))
    }

    func testReviewInboxPreview() {
        assertRendered(Snapshot.write(ReviewInboxPreview(), name: "stage2-review-inbox"))
    }

    func testUndoToastPreview() {
        assertRendered(Snapshot.write(UndoToastPreview(), name: "stage2-undo-toast"))
    }
}
