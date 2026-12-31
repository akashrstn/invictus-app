import XCTest
import SwiftUI
import SwiftData
import UIKit
import WidgetKit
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

    /// The workout from its first set to the end: the set, a pair, the rest, the recap, the sheets.
    func testGymWorkout() async throws {
        let model = try await filledModel()
        let pull = try XCTUnwrap(model.gym.payload.split(named: "Pull"))
        let arms = try XCTUnwrap(model.gym.payload.split(named: "Arms and core"))
        let row = pull.slots[0]
        func write<V: View>(_ screen: V, _ name: String) {
            let view = screen.background(Tokens.Palette.dark.paper).environment(\.colorScheme, .dark)
                .environment(model).modelContainer(model.container)
            assertRendered(Snapshot.write(view, name: name))
        }
        func workout(_ split: GymSplit, _ spot: GymSpot) -> GymWorkoutScreen {
            GymWorkoutScreen(split: split, spot: .constant(spot), close: {}, finish: {})
        }
        write(GymDayScreen(split: arms, picked: .constant(nil), open: { _ in }, train: {}, finish: {}), "gym-day")
        write(workout(arms, GymSpot(slot: arms.slots[0].key, setNo: 1)), "gym-pair")
        write(GymExerciseScreen(split: pull, slot: row, back: {}, open: { _ in }), "gym-exercise")
        write(GymKeypad(field: .weight, start: 52.5, recent: [47.5, 50, 52.5], use: { _ in }), "gym-keypad")
        write(GymSwapSheet(split: arms, slot: arms.slots[0], pick: { _ in }, skip: {}), "gym-swap")

        model.gym.log(exercise: "Cable row", setNo: 1, reps: 10, weight: 52.5, split: "Pull")
        let second = GymSpot(slot: row.key, setNo: 2)
        write(workout(pull, second), "gym-set")
        let next = try XCTUnwrap(model.gym.nextSet(at: second, in: pull))
        model.rest.start(exercise: "Cable row", setNo: 1, next: "Set 2 of Cable row", set: next, planned: 90)
        write(workout(pull, second), "gym-rest")
        for setNo in 2...3 { model.gym.log(exercise: "Cable row", setNo: setNo, reps: 10, weight: 52.5, split: "Pull") }
        write(GymDayScreen(split: pull, picked: .constant(nil), open: { _ in }, train: {}, finish: {}), "gym-running")
        write(GymRecapScreen(split: pull, back: {}, done: {}), "gym-recap-early")
        for slot in pull.slots.dropFirst() { model.gym.skip(slot, split: "Pull") }
        write(GymRecapScreen(split: pull, back: {}, done: {}), "gym-recap")
        model.rest.stop()
    }

    // MARK: - The card and the widgets

    private static let study = BlockArea.education.light.hexes, health = BlockArea.free.light.hexes

    private func item(_ id: String, _ title: String, _ place: String, _ symbol: String, _ from: Double, _ to: Double,
                      _ light: [String], now: Date) -> WidgetSnapshot.Item {
        WidgetSnapshot.Item(title: title, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval(to * 60),
                            areaHex: light[1], firstStep: nil, id: id, place: place, symbol: symbol, light: light)
    }

    /// The Lock Screen card in each of its states. iOS cuts anything over 160 points.
    func testLiveCards() throws {
        let now = Date()
        var block = CardState(kind: .block, id: "a", blockId: "a", title: "Read the brief and list the deliverables", place: "ABCD0001",
                              detail: "Open the brief", symbol: "book", light: SnapshotTests.study,
                              startedAt: now.addingTimeInterval(-720), endsAt: now.addingTimeInterval(1104))
        var steps = block
        steps.kind = .steps
        steps.title = "Brush teeth"; steps.place = "Morning"; steps.detail = "Next: SPF"; steps.symbol = "sun.max"
        steps.light = SnapshotTests.health; steps.step = 2; steps.steps = 4
        var hidden = steps
        hidden.title = "Take the tablets"; hidden.isPrivate = true
        var rest = block
        rest.kind = .rest; rest.title = "Set 3 of Cable row"; rest.place = "Gym: Pull"; rest.detail = "50 kg × 10 Reps"
        rest.symbol = "dumbbell"; rest.light = GymAccent.light(for: "Pull").hexes; rest.endsAt = now.addingTimeInterval(84)
        var due = block
        due.kind = .due; due.title = "Afternoon Water"; due.place = "Routine"; due.detail = "Routine · 1 Min"
        due.symbol = "drop"; due.light = SnapshotTests.health
        block.isPrivate = false
        var pausable = block
        pausable.canPause = true
        var paused = block
        paused.kind = .paused; paused.pausedAt = now
        let cards: [(CardState, Bool)] = [(block, false), (pausable, false), (paused, false), (block, true), (due, false), (steps, false), (hidden, false), (rest, false), (rest, true)]
        for (index, card) in cards.enumerated() {
            let view = LiveCardView(card: card.0, isOver: card.1).frame(width: 371)
            let host = UIHostingController(rootView: view)
            XCTAssertLessThanOrEqual(host.sizeThatFits(in: CGSize(width: 371, height: 1000)).height, 160, "card \(index)")
        }
        let sheet = VStack(spacing: 14) {
            ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                LiveCardView(card: card.0, isOver: card.1).frame(width: 371).clipShape(RoundedRectangle(cornerRadius: 26))
            }
        }
        let size = CGSize(width: 393, height: 1480)
        assertRendered(Snapshot.write(sheet, name: "live-cards", size: size), size: size)
    }

    func testDayWidgets() throws {
        let day = DayKey.key(for: Date())
        let now = try XCTUnwrap(DayKey.date(day: day, hour: 10, minute: 56))
        let items = [item("a", "Read the brief and list the deliverables", "ABCD0001", "book", -40, 19, SnapshotTests.study, now: now),
                     item("b", "Afternoon Water", "Routine", "drop", 314, 315, SnapshotTests.health, now: now),
                     item("c", "Gym: Pull", "Gym", "dumbbell", 394, 454, SnapshotTests.health, now: now),
                     item("d", "Dinner", "Meal", "fork.knife", 484, 514, SnapshotTests.health, now: now)]
        var full = WidgetSnapshot.make(items: items, at: now)
        full.ruler = items.map { WidgetSnapshot.Span(start: $0.start, end: $0.end, hex: $0.areaHex) }
        var free = WidgetSnapshot.make(items: Array(items.dropFirst()), at: now)
        free.ruler = full.ruler
        func face(_ snapshot: WidgetSnapshot?, _ family: WidgetFamily, _ width: CGFloat, _ height: CGFloat) -> some View {
            DayWidgetView(snapshot: snapshot, date: now, family: family)
                .padding(16)
                .frame(width: width, height: height)
                .background { DayWidgetView.background(snapshot, at: now, family: family) }
                .clipShape(RoundedRectangle(cornerRadius: 24))
        }
        func glance(_ snapshot: WidgetSnapshot, _ family: WidgetFamily, _ width: CGFloat) -> some View {
            GlanceView(snapshot: snapshot, date: now, family: family).frame(width: width, height: family == .accessoryInline ? 26 : 72)
        }
        let sheet = VStack(spacing: 16) {
            face(full, .systemMedium, 338, 158)
            face(free, .systemMedium, 338, 158)
            HStack(spacing: 16) { face(full, .systemSmall, 158, 158); face(free, .systemSmall, 158, 158) }
            HStack(spacing: 16) {
                face(WidgetSnapshot.make(items: [], at: now), .systemSmall, 158, 158)
                face(nil, .systemSmall, 158, 158)
            }
            face(full, .systemLarge, 338, 354)
            VStack(spacing: 8) {
                glance(full, .accessoryInline, 300)
                HStack(spacing: 14) { glance(full, .accessoryCircular, 72); glance(full, .accessoryRectangular, 160) }
                HStack(spacing: 14) { glance(free, .accessoryCircular, 72); glance(free, .accessoryRectangular, 160) }
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(Color(white: 0.2))
        }
        let size = CGSize(width: 393, height: 1400)
        assertRendered(Snapshot.write(sheet, name: "day-widgets", size: size), size: size)
    }

    /// The widgets he chose, light and dark, on a full day and an empty one.
    func testHomeWidgets() throws {
        let now = try XCTUnwrap(DayKey.date(day: "2027-01-14", hour: 14, minute: 7)), today = WidgetDay.start(of: now)
        func one(_ title: String, _ from: Double, _ to: Double, _ area: String, _ step: String? = nil) -> WidgetSnapshot.Item {
            var item = item(title, title, "Example Module", "book", from, to, SnapshotTests.study, now: now)
            item.area = area; item.firstStep = step
            return item
        }
        var lab = one("Lab, Room 2.14", 95, 155, "neutral")
        lab.fixed = true; lab.starts = false
        func snapshot(_ items: [WidgetSnapshot.Item], done: [String]) -> WidgetSnapshot {
            var made = WidgetSnapshot.make(items: items, at: now)
            made.ruler = done.map { WidgetSnapshot.Span(start: now, end: now, hex: "#1F606B", done: true, area: $0) }
            made.more = WidgetSnapshot.More(meals: [WidgetSnapshot.Meal(slot: "Dinner", at: now.addingTimeInterval(4 * 3600), name: "Example Pasta Bake with Greens", note: "To Cook")],
                                            dates: [WidgetSnapshot.Day(day: today.addingTimeInterval(86400), title: "A Friend’s Birthday")],
                                            gym: WidgetSnapshot.Gym(name: "Day A", day: today, first: "Weighted Pull-Up", sets: "2 × 8", others: 4),
                                            ideas: ["Rock Climbing"], lessons: [WidgetSnapshot.Lesson(name: "Social", step: "Pick a piece.")],
                                            back: WidgetSnapshot.Back(day: today, step: "Open the example brief."))
            made.focus = [(-3, 130), (-2, 95), (-1, 170), (0, 85)].map { WidgetSnapshot.FocusDay(day: today.addingTimeInterval($0.0 * 86400), minutes: $0.1) }
            made.goal = WidgetSnapshot.Goal(title: "Example Exam", due: today.addingTimeInterval(15 * 86400), done: 7, total: 20)
            return made
        }
        let full = snapshot([one("Problem Sheet", 13, 73, "education", "Copy out question 3."), lab, one("Climbing", 200, 260, "adventures")], done: ["education", "neutral", "interests", "education", "adventures"])
        var on = one("Read the brief and list the deliverables", -20, 40, "education", "Open the brief at the marking table.")
        on.started = true
        let busy = snapshot([on, lab, one("Applications", 170, 200, "applications"), one("Reading", 210, 240, "interests"), one("Gym", 250, 310, "free")], done: ["education"])
        let empty = WidgetSnapshot.make(items: [], at: now), book = ReadingLog.Book(page: 212, began: now.addingTimeInterval(-12 * 86400), before: 202)
        func face(_ kind: HomeWidget, _ snapshot: WidgetSnapshot?, book: ReadingLog.Book? = nil, at date: Date) -> some View {
            let view = HomeWidgetView(kind: kind, snapshot: snapshot, book: book, date: date)
            return view.frame(width: kind.isWide ? 338 : 158, height: 158).background { HomeWidgetBackground(view: view) }.clipShape(RoundedRectangle(cornerRadius: 24))
        }
        func pair(_ left: HomeWidget, _ right: HomeWidget, _ day: WidgetSnapshot?, _ date: Date) -> some View {
            HStack(spacing: 22) { face(left, day, at: date); face(right, day, at: date) }
        }
        func sheet(_ day: WidgetSnapshot?, book: ReadingLog.Book?, at date: Date) -> some View {
            VStack(spacing: 12) {
                face(.next, day, at: date)
                pair(.battery(hours: 4), .petals, day, date)
                face(.leave(travel: 30), day, at: date)
                face(.path, day, at: date)
                pair(.free, .week, day, date)
                face(.reading(book: "Example Mechanics", pages: 476), day, book: book, at: date)
                pair(.meal, .tomorrow, day, date)
                pair(.fresh, .learn, day, date)
                face(.gym, day, at: date)
                face(day?.more == nil ? .back : .rest, day ?? full, at: date)
            }
            .padding(14)
        }
        let size = CGSize(width: 1500, height: 1740), pale = Color(white: 0.85), night = Color(white: 0.02)
        let all = HStack(spacing: 0) {
            sheet(full, book: book, at: now).background(pale).environment(\.colorScheme, .light)
            sheet(full, book: book, at: now).background(night).environment(\.colorScheme, .dark)
            sheet(busy, book: nil, at: now.addingTimeInterval(65 * 60)).background(pale).environment(\.colorScheme, .light)
            sheet(empty, book: nil, at: now).background(night).environment(\.colorScheme, .dark)
        }
        assertRendered(Snapshot.write(all, name: "home-widgets", size: size), size: size)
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
