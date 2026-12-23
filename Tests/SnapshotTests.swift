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
    static func write<V: View>(_ view: V, name: String) -> [UIImage] {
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
    private func filledModel(plannerTasks: Bool = false) async throws -> AppModel {
        let container = try makeContainer(inMemory: true)
        let server = FixtureServer(supportsPlannerTasks: plannerTasks)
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

    private func assertRendered(_ images: [UIImage], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(images.count, 2, "light and dark", file: file, line: line)
        for image in images {
            XCTAssertEqual(image.size.width, Snapshot.size.width, file: file, line: line)
            XCTAssertEqual(image.size.height, Snapshot.size.height, file: file, line: line)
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

    // MARK: - Night 4

    /// Puts a changed night into the cache, as a sync would.
    private func setNight(_ model: AppModel, _ change: (inout NightPayload) -> Void) throws {
        let context = model.container.mainContext
        let state = try SyncState.current(in: context)
        var night = NightPayload.fromCache(state.nightJSON)
        change(&night)
        state.nightJSON = night.cacheData()
        try context.save()
    }

    private func night(_ model: AppModel, step: NightStep, wish: String = "") -> some View {
        NightView(step: step, wish: wish, onClose: {}).environment(model).modelContainer(model.container)
    }

    func testNightReview() async throws {
        let model = try await filledModel()
        XCTAssertTrue(NightPayload.fromCache(try SyncState.current(in: model.container.mainContext).nightJSON).hasDay)
        assertRendered(Snapshot.write(night(model, step: .review), name: "night-1-review"))
    }

    /// Module A's chunk is picked (placed at 10:00, area colour and tick); the others neutral with a length chip.
    func testNightChunks() async throws {
        let model = try await filledModel()
        assertRendered(Snapshot.write(night(model, step: .chunks), name: "night-2-chunks"))
    }

    func testNightMealsGymWishes() async throws {
        let model = try await filledModel()
        assertRendered(Snapshot.write(night(model, step: .extras, wish: "A long walk"), name: "night-3-extras"))
    }

    func testNightInbox() async throws {
        let model = try await filledModel()
        assertRendered(Snapshot.write(night(model, step: .inbox), name: "night-4-inbox"))
    }

    func testNightRefused() async throws {
        let model = try await filledModel()
        try setNight(model) { night in
            night.plan = NightPlanStatus(state: "refused", reasons: FixtureServer.refusedReasons, inboxVersion: 1)
        }
        assertRendered(Snapshot.write(night(model, step: .inbox), name: "night-refused"))
    }

    func testNightPlanned() async throws {
        let model = try await filledModel()
        try setNight(model) { night in
            night.plan = NightPlanStatus(state: "accepted", reasons: [], inboxVersion: 1)
        }
        assertRendered(Snapshot.write(night(model, step: .review), name: "night-planned"))
    }

    /// Place a chunk: Module A's placed chunk at 10:00 to 11:30, the 14:00 lab, the gaps around
    /// them, and the 30 minute chunk outlined "Here" at 08:00.
    func testPlaceChunkSheet() async throws {
        let model = try await filledModel()
        let context = model.container.mainContext
        let night = NightPayload.fromCache(try SyncState.current(in: context).nightJSON)
        let chunk = try XCTUnwrap(night.chunks.first { $0.id == "cmodb-01" })
        let picks = try context.fetch(FetchDescriptor<Pick>())
        let busy = NightSlots.busy(day: night.day, blocks: [], picks: picks, chunks: night.chunks,
                                   events: night.events)
        XCTAssertEqual(busy.count, 2)
        let view = PlaceChunkSheet(chunk: chunk, day: night.day, busy: busy, chosen: 8 * 60)
        assertRendered(Snapshot.write(view, name: "night-place-chunk"))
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
