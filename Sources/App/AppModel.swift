import Foundation
import Observation
import SwiftData
import SwiftUI
import UIKit

/// What the whole app shares: the store, the token, and the sync engine once paired.
/// The engine is made for one server address, so pairing makes a new one.
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let options: LaunchOptions
    let tokens: TokenStore
    /// When the app's signature runs out; nil if it cannot be read.
    let signatureClock: SignatureClock?

    private(set) var engine: SyncEngine? = nil
    /// The server this phone pairs with, as saved; kept after unpairing so only a code is needed.
    private(set) var serverAddress: String? = nil

    /// The focus timer, one at a time; kept across launches.
    let focus: FocusTimerController

    /// The Gym tab's data and the session being logged (N10).
    let gym: GymStore
    let rest: GymRestTimer
    /// The Money tab's cached totals (N14). Fixture mode and unit tests keep nothing on disk.
    let money: MoneyStore
    /// The goals' cached minutes (the You page). Fixture mode and unit tests keep nothing on disk.
    let goals: GoalsStore
    /// Routine notes and the steps ticked on this phone (N11).
    let routines: RoutinesStore
    /// The meal plan, swaps, Ate it and What should I eat (N12).
    let meals: MealsStore
    /// The Sunday week screen's state (N9).
    let week: WeekStore
    /// Capture from the +, the share sheet and the capture intent, and the undo toast (N6).
    let capture: CaptureCenter

    /// "Lunch moved to 14:00" with Undo, at the foot of the screen.
    let undo: UndoCenter

    /// The 22:00 lock holds the screen (night or week screen): a block push lands there and
    /// does not start a timer. Set by LockGate.
    var lockHoldsScreen = false

    /// The bedtime notification was tapped: Today opens Plan tomorrow and puts this back to false.
    var planTomorrowRequested = false

    /// Not while the lock holds the screen: it shows Plan tomorrow itself, and a request left waiting
    /// would open it again afterwards.
    func requestPlanTomorrow() {
        if !lockHoldsScreen { planTomorrowRequested = true }
    }

    /// Log Set on the card: the Gym tab opens on this set and puts it back to nil.
    var gymRequest: GymNextSet?
    /// A tap on the Gym widget.
    var wantsGym = false

    /// The card on the Lock Screen and in the Dynamic Island; nil in tests that do not ask for it.
    private let card: LiveCard?

    /// The tab in front is Gym, which is dark in both appearances. Set by TabShell.
    var showsDarkTab = false

    @ObservationIgnored private var isActive = false
    /// Local notifications; nil in fixture mode and when hosting unit tests (no permission prompt there).
    private let notifications: NotificationScheduler?

    init(container: ModelContainer, options: LaunchOptions, tokens: TokenStore,
         signatureClock: SignatureClock? = SignatureClock.forBundle(.main),
         notifications: NotificationScheduler? = nil) {
        self.container = container
        self.options = options
        self.tokens = tokens
        self.signatureClock = signatureClock
        if let notifications {
            self.notifications = notifications
        } else {
            self.notifications = (options.fixtureServer || options.isUnitTestHost)
                ? nil : NotificationScheduler(center: SystemNotificationCenter())
        }
        self.card = options.isUnitTestHost || (options.fixtureServer && !options.liveCard) ? nil : LiveCard()
        // No notification in fixture mode or unit tests; nothing kept in unit tests.
        self.focus = FocusTimerController(defaults: options.isUnitTestHost ? nil : UserDefaults.standard,
                                          systemFeatures: !(options.fixtureServer || options.isUnitTestHost))
        // Unit tests and fixture runs keep their captures in a folder of their own, emptied at
        // launch, so a test never sends what another left behind.
        if options.isUnitTestHost || options.fixtureServer {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FixtureCaptures", isDirectory: true)
            if options.resetState || options.isUnitTestHost { try? FileManager.default.removeItem(at: folder) }
            self.capture = CaptureCenter(outbox: CaptureOutbox(folder: folder))
        } else {
            self.capture = CaptureCenter()
        }

        self.money = MoneyStore(cacheURL: (options.fixtureServer || options.isUnitTestHost) ? nil : MoneyStore.defaultCacheURL)
        self.goals = GoalsStore(cacheURL: (options.fixtureServer || options.isUnitTestHost) ? nil : GoalsStore.defaultCacheURL)
        self.routines = RoutinesStore(container: container)
        self.meals = MealsStore(container: container)
        self.week = WeekStore(container: container)
        // On fixtures it stays longer: a UI test on a slow simulator needs the time to press Undo.
        self.undo = UndoCenter(lasts: options.fixtureServer ? .seconds(20) : .seconds(6))

        self.gym = GymStore(container: container)
        // As the focus timer, but a fixture run keeps nothing either: one test's rest is not the next's.
        let plain = options.fixtureServer || options.isUnitTestHost
        self.rest = GymRestTimer(defaults: plain ? nil : UserDefaults.standard, systemFeatures: !plain)

        let context = container.mainContext
        let state = try? SyncState.current(in: context)
        if options.fixtureServer && !options.unpaired {
            // Fixture mode is paired from the start; its tokens live only as long as the process.
            let fixture = FixtureServer.shared
            if options.fixtureOffline { fixture.goOfflineAfterFirstSync() }
            tokens.save(fixture.issueToken())
            if state?.serverURL != fixture.baseURL.absoluteString { state?.marker = 0 }
            state?.serverURL = fixture.baseURL.absoluteString
            if state?.deviceId == nil { state?.deviceId = "fixture-device" }
        }
        try? context.save()
        serverAddress = state?.serverURL
        rest.onChange = { [weak self] in self?.refreshCardSoon() }

        if tokens.token != nil, let text = serverAddress, let url = URL(string: text) {
            startEngine(url)
        }
    }

    /// Paired, and the server has not turned the token away.
    var isPaired: Bool {
        guard let engine else { return false }
        return !engine.needsPairing
    }

    var lastSyncedAt: Date? { engine?.lastSyncedAt }

    // MARK: - Pairing

    /// Fixture mode always talks to the fixture server, whatever was typed.
    func endpoint(for address: String) -> URL? {
        options.fixtureServer ? FixtureServer.shared.baseURL : ServerAddress.url(from: address)
    }

    /// POST pair/request: the server pushes a new code to the phone.
    func requestCode(address: String) async throws {
        guard let url = endpoint(for: address) else { throw PairingFailure.badAddress }
        let api = APIClient(baseURL: url, session: makeSession(), token: { nil })
        try await api.requestCode()
    }

    /// POST pair; on success the token goes to the Keychain, the address and device id to
    /// SyncState, and a new engine starts syncing.
    func pair(address: String, code: String) async throws {
        guard let url = endpoint(for: address) else { throw PairingFailure.badAddress }
        let api = APIClient(baseURL: url, session: makeSession(), token: { nil })
        let answer = try await api.pair(code: code, deviceName: UIDevice.current.name)
        tokens.save(answer.token)

        let context = container.mainContext
        let state = try SyncState.current(in: context)
        // Another server: start from nothing.
        if state.serverURL != url.absoluteString { state.marker = 0 }
        state.serverURL = url.absoluteString
        state.deviceId = answer.deviceId
        try context.save()
        startEngine(url)
    }

    /// Forgets the token. The cache and the address stay.
    func unpair() {
        stopEngine()
        tokens.clear()
        money.set(nil)
        goals.set(nil)
        card?.show(CardPlan())
        let context = container.mainContext
        if let state = try? SyncState.current(in: context) {
            state.deviceId = nil
            try? context.save()
        }
    }

    // MARK: - Triggers

    func scenePhaseChanged(_ phase: ScenePhase) {
        isActive = (phase == .active)
        if isActive {
            engine?.sceneBecameActive()
            rebuildSchedule()
            refreshCard()
            // The share sheet or the capture intent may have left captures in the outbox.
            Task { await capture.drain() }
        } else {
            engine?.sceneBecameInactive()
            capture.saveUnsent()
        }
    }

    /// Midnight, another time zone, or the clock was set: the alerts were counted from the old time.
    func clockChanged() {
        rebuildSchedule()
    }

    /// Pull to refresh: a full sync, so the cache matches the server exactly.
    func refresh() async {
        await engine?.syncNow(force: true, full: true)
    }

    /// Start or Open timer on a block, and the "Start timer" button on its notification: marks a
    /// planned block started, then shows the focus timer for it (start_timer is queued once).
    func startTimer(blockId: String) {
        if lockHoldsScreen { return }
        guard let block = (try? container.mainContext.fetch(FetchDescriptor<Block>()))?
            .first(where: { $0.id == blockId }), !block.isFinished,
              // A shift or a lecture has no timer, whichever button or alert asked.
              block.kind != "fixed" else { return }
        let resuming = block.state == Block.stateStarted
        if block.state == Block.statePlanned {
            focus.actions?.start(blockId)
            Haptics.play(.start)
        }
        focus.start(block: block, resuming: resuming)
    }

    // MARK: - The card and the widget

    /// A button on the card or a widget, pressed with the app shut or not. It stays awake until the card
    /// shows the change and, for a few seconds, for the server to hear of it; the queue keeps it if not.
    func press(_ press: CardPress, blockId: String, step: Int) async {
        switch press {
        case .start: startTimer(blockId: blockId)
        case .done: finishFromCard(blockId)
        case .more: if (focus.timer?.blockId ?? "") == blockId { focus.extend() }
        case .next: tickFromCard(blockId, step: step)
        case .skip: rest.stop()
        case .pause: if focus.timer?.blockId == blockId, canPauseTimer { focus.pause() }
        case .resume: if (focus.timer?.blockId ?? "") == blockId { focus.resume() }
        }
        refreshSchedule()
        refreshCard()
        await card?.settle()
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(200))
            if engine?.isSyncing != true { break }
        }
    }

    /// "Show Laptop Timer" in Shortcuts: a sync, then the card, with the app shut and the phone locked. iOS
    /// takes the time from the app when this returns, so it waits until the sync is in, 20 seconds at most;
    /// with one already running, `syncNow` returns at once and that one goes round again.
    func showLaptopTimer() async {
        guard let engine else { return }
        let asked = SyncAsked()
        Task {
            await engine.syncNow(force: true)
            asked.returned = true
        }
        for _ in 0..<100 {
            try? await Task.sleep(for: .milliseconds(200))
            if asked.returned, !engine.isSyncing { break }
        }
        refreshCard()
        await card?.settle()
    }

    private final class SyncAsked { var returned = false }

    /// The card can be older than the day: a block ended elsewhere is left as it is.
    private func finishFromCard(_ id: String) {
        if id.isEmpty {
            focus.done()
        } else if let block = cachedBlock(id), !block.isFinished {
            finishBlock(id)
        }
    }

    /// Next: this step ticked. After the last one, or the one that does the block's Done, the block is done.
    private func tickFromCard(_ id: String, step: Int) {
        guard let block = cachedBlock(id), !block.isFinished, let info = routines.payload.steps(for: block),
              info.steps.indices.contains(step - 1) else { return }
        if !routines.isTicked(routine: info.name, day: block.day, step: step) {
            routines.toggle(routine: info, day: block.day, step: step)
        }
        if info.doneStep == step || routines.tickedCount(info, day: block.day) == info.steps.count { finishBlock(id) }
    }

    /// The link to the timer was tapped, so for this long one that comes with a sync opens, from any tab.
    static let timerAskLasts: TimeInterval = 30
    @ObservationIgnored private var timerAskedAt: Date?

    /// A tap on the card, a widget or the server's message, not on a button.
    func open(_ url: URL) {
        switch CardLink(url) {
        case .timer:
            if focus.timer != nil { focus.isPresented = true }
            timerAskedAt = Date()
            Task { await engine?.syncNow(force: true) }
        case .log: openGymSet()
        case .add: CaptureIntentBridge.requestOpen()
        case .gym:
            focus.close()
            wantsGym = true
        case nil: break
        }
    }

    /// The set the rest leads to; the Gym tab when there is none any more.
    func openGymSet() {
        focus.close()
        if let set = rest.rest?.set { gymRequest = set } else { wantsGym = true }
    }

    @ObservationIgnored private var cardWaits = false

    /// A step ticked, a rest begun: one refresh for all that changes in one go.
    private func refreshCardSoon() {
        if cardWaits { return }
        cardWaits = true
        Task { @MainActor [weak self] in
            self?.cardWaits = false
            self?.refreshCard()
        }
    }

    private func refreshCard() {
        guard let card, isPaired else { return }
        let blocks = (try? container.mainContext.fetch(FetchDescriptor<Block>())) ?? []
        let plan = CardPlan.make(
            blocks: blocks, timer: focus.timer, rest: rest.rest,
            light: { [gym] split in
                GymAccent.light(for: split, index: gym.payload.splits.firstIndex { $0.name == split } ?? 0).hexes
            },
            now: AppClock.now(), canPause: canPauseTimer,
            steps: { [routines] block in
                routines.payload.steps(for: block).map { info in
                    CardPlan.Steps(info: info, ticked: Set((1...max(1, info.steps.count)).filter {
                        routines.isTicked(routine: info.name, day: block.day, step: $0)
                    }))
                }
            })
        card.show(plan.shifted(by: -AppClock.offset))
    }

    // MARK: - Ending a block

    /// Done, the same from Today, a block's steps and the timer's own screen: the timer on it stops, a
    /// meal counts as eaten, and Undo puts back what was there.
    func finishBlock(_ id: String) { end(id, as: .done(id)) }

    /// Not needed, from the same places.
    func removeBlock(_ id: String) { end(id, as: .notNeeded(id)) }

    /// The rest of the day free: each comes off as Not needed does, and the timer on one of them stops.
    func freeBlocks(_ ids: [String]) {
        guard let engine else { return }
        for id in ids {
            guard let block = cachedBlock(id), !block.isFinished else { continue }
            if focus.timer?.blockId == id {
                endedTimer = focus.timer
                focus.notNeeded()
            } else {
                _ = engine.enqueueOnly(.notNeededBlock(id))
            }
        }
        // An Undo still on offer could be about a block that has just gone.
        undo.clear()
        Task { await engine.syncNow() }
    }

    /// And back again, planned as they were.
    func returnBlocks(_ ids: [String]) {
        guard let engine else { return }
        for id in ids { _ = engine.enqueueOnly(.untickBlock(id)) }
        Task { await engine.syncNow() }
    }

    /// The timer that ran on the block he ended last, if one did: when it really ran, which can be away
    /// from its planned time. Today asks by it what to do with the blocks it ran into.
    @ObservationIgnored private(set) var endedTimer: FocusTimerState?

    private func end(_ id: String, as intent: BlockIntent) {
        guard let actions = focus.actions else { return }
        let block = cachedBlock(id)
        let running = focus.timer?.blockId == id ? focus.timer : nil
        timerAskedAt = nil // what comes next has not been asked for
        endedTimer = running
        let wasStarted = block?.state == Block.stateStarted
        let isDone = intent == .done(id)
        if running == nil {
            actions.perform(intent)
        } else if isDone {
            focus.done()
        } else {
            focus.notNeeded()
        }
        // Replaced by a sync a moment ago: nothing to name or put back.
        guard let block else { return }
        if isDone { markMeal(block, eaten: true) }
        let title = block.title
        undo.show(isDone ? "\(title) is done." : "\(title) is off the day.", about: id) { [weak self] in
            self?.putBack(id, wasStarted: wasStarted, timer: running)
        }
    }

    /// Not done after all: planned again.
    func reopenBlock(_ id: String) { putBack(id, wasStarted: false, timer: nil) }

    private func putBack(_ id: String, wasStarted: Bool, timer: FocusTimerState?) {
        guard let actions = focus.actions else { return }
        let block = cachedBlock(id)
        if let block, block.state == Block.stateDone { markMeal(block, eaten: false) }
        // A Done is taken back first, on its card and its board too; then it is started as it was.
        if !wasStarted || block?.state != Block.stateNotNeeded { actions.notDone(id) }
        // The timer first: a block started after it keeps the time already spent, on the server too.
        if let timer { focus.restore(timer) }
        if wasStarted { actions.start(id) }
    }

    private func markMeal(_ block: Block, eaten: Bool) {
        guard block.linkType == "recipe" else { return }
        meals.ateFromBlock(day: block.day, recipe: block.link, title: block.title, done: eaten)
    }

    private func cachedBlock(_ id: String) -> Block? {
        (try? container.mainContext.fetch(FetchDescriptor<Block>()))?.first { $0.id == id }
    }

    /// Sets a day's times (nil: back to the usual one). The server then moves what it should, and
    /// the sync that follows brings it. With a `line` it says so, with Undo.
    func setDayTimes(_ changes: [ActionDraft.DayTimeField: String?], day: String, line: String? = nil) {
        guard let engine else { return }
        let row = (try? container.mainContext.fetch(FetchDescriptor<DaySetting>()))?.first { $0.day == day }
        var fresh: [ActionDraft.DayTimeField: String?] = [:]
        var before: [ActionDraft.DayTimeField: String?] = [:]
        for (field, time) in changes {
            let was = field == .wake ? row?.wakeTime : row?.sleepTime
            if was == time { continue }
            fresh.updateValue(time, forKey: field)
            before.updateValue(was, forKey: field)
        }
        if fresh.isEmpty { return }
        if let wake = fresh[.wake] {
            // Up already and only now setting a later time: the day stays open, on the phone at once.
            let setting = (try? container.mainContext.fetch(FetchDescriptor<Setting>()))?
                .first { $0.key == OpenDay.settingKey }?.value
            if DayTimes.wouldClose(day, before: row?.wakeTime, after: wake, setting: setting, now: AppClock.now()) {
                _ = engine.enqueueOnly(.setSetting(key: OpenDay.settingKey, value: day))
            }
        }
        engine.perform(.setDayTimes(fresh, day: day))
        // Offline too: the bedtime notification must not wait for a sync.
        refreshSchedule()
        guard let line else { return }
        undo.show(line) { [weak self] in
            self?.engine?.perform(.setDayTimes(before, day: day))
            self?.refreshSchedule()
        }
    }

    /// After every successful sync.
    private func syncFinished() {
        // Online again: an image waiting in the outbox can go now.
        if capture.waiting > 0 { Task { await capture.drain() } }
        followServer()
        stopEndedTimer()
        refreshSchedule()
        refreshCard()
    }

    /// The timer as the sync named it, from a server that can.
    private func followServer() {
        guard let engine, engine.can.contains("timer") else { return }
        let before = focus.timer?.id
        focus.follow(engine.serverTimer, block: { cachedBlock($0) }, isWaiting: engine.queue.timerWaits)
        if let id = focus.timer?.id, id != before, let asked = timerAskedAt, Date().timeIntervalSince(asked) < AppModel.timerAskLasts {
            focus.isPresented = true
        }
    }

    /// Pause is offered: a server that counts it, on a block he has started.
    var canPauseTimer: Bool {
        guard focus.followsServer(), let timer = focus.timer, timer.isUntold != true, timer.pausedAt == nil,
              !timer.isOver(at: AppClock.now()), let id = timer.blockId else { return false }
        return cachedBlock(id)?.state == Block.stateStarted
    }

    @ObservationIgnored private var refreshWaits = false

    /// A block changed here. Pushing ten blocks along queues ten moves in one go: one rebuild is
    /// enough, just after them.
    private func refreshScheduleSoon() {
        if refreshWaits { return }
        refreshWaits = true
        Task { @MainActor [weak self] in
            self?.refreshWaits = false
            self?.stopEndedTimer()
            self?.refreshSchedule()
            self?.refreshCard()
        }
    }

    /// The laptop, or Plan tomorrow's list, ended the block the timer runs on.
    private func stopEndedTimer() {
        guard focus.timer != nil else { return }
        focus.stopIfFinished((try? container.mainContext.fetch(FetchDescriptor<Block>())) ?? [])
    }

    /// The alerts and the widget again, also when nothing they show has changed: with no signal there is
    /// no sync to do it, and the 7 days of alerts run from the last time. Not before the first sync:
    /// that is when he is asked whether alerts are allowed.
    private func rebuildSchedule() {
        guard engine?.lastSyncedAt != nil else { return }
        lastScheduleSignature = nil
        refreshSchedule()
    }

    /// After a sync, and when a block or a day's times are changed here (online or not): the pending
    /// notifications are rebuilt from the cached blocks (and the focus timer's and the gym rest's end
    /// notifications put back), and the widget gets its new blocks.
    private func refreshSchedule() {
        let context = container.mainContext
        let blocks = (try? context.fetch(FetchDescriptor<Block>())) ?? []
        // Most syncs (one after every tap) change nothing the notifications or the widget show.
        let night = engine?.night ?? .empty
        let dayRows = (try? context.fetch(FetchDescriptor<DaySetting>())) ?? []
        let settings = (try? context.fetch(FetchDescriptor<Setting>())) ?? []
        let dayTimes = DayTimes(rows: dayRows, settings: settings)
        let known = PlanKnowledge(night: night, lock: (try? context.fetch(FetchDescriptor<LockCache>()))?.first,
                                  openDay: OpenDay.shown(settings: settings, days: dayRows, now: Date()),
                                  queued: engine?.queue.plannedDays ?? [])
        let goal = engine.flatMap { WidgetSync.goal(from: $0.queue.planner.rows, now: Date()) }
        let more = engine.map {
            WidgetSync.more(rows: $0.queue.planner.rows, meals: meals.payload, gym: gym.payload, dates: night.specialDates, restart: $0.restart, blocks: blocks, now: Date())
        }
        let signature = AppModel.scheduleSignature(blocks: blocks, specialDates: night.specialDates, now: Date(),
                                                   known: known, dayTimes: dayTimes, timer: focus.timer) + "\(goal as Any)\(more as Any)"
        if signature == lastScheduleSignature { return }
        lastScheduleSignature = signature
        if let notifications {
            notifications.schedule(blocks: blocks, now: Date(), specialDates: night.specialDates,
                                   known: known, dayTimes: dayTimes)
            focus.rescheduleEnd()
            rest.rescheduleEnd()
        }
        // The home screen widget's blocks (not when hosting unit tests).
        if !options.isUnitTestHost {
            WidgetSync.write(blocks: blocks, timer: focus.timer, goal: goal, more: more, now: Date())
        }
    }

    /// What the notifications and the widget are built from: each block's id, day, times, state,
    /// title, link and first step, the special dates, his wake times and bedtime reminders, what is
    /// known about the days ahead, the timer's times, and today's day key (so a new day rebuilds them).
    @ObservationIgnored private var lastScheduleSignature: String?

    static func scheduleSignature(blocks: [Block], specialDates: [SpecialDate], now: Date,
                                  known: PlanKnowledge = PlanKnowledge(),
                                  dayTimes: DayTimes = DayTimes(),
                                  timer: FocusTimerState? = nil) -> String {
        let today = DayKey.key(for: now)
        let wakes = (0...NotificationPlan.dailyDays).map { dayTimes.wake(DayKey.key(today, addingDays: $0)) ?? "" }
        var parts = [today, known.through ?? "", known.openDay ?? ""] + wakes + known.plannedDays.sorted()
        parts += known.skippedDays.sorted().map { "skip\u{1F}" + $0 }
        for b in blocks.sorted(by: { $0.id < $1.id }) {
            parts.append([b.id, b.day, b.startAt, b.endAt, b.state, b.title, b.kind, b.linkType, b.firstStep ?? ""].joined(separator: "\u{1F}"))
        }
        for d in specialDates { parts.append("special\u{1F}\(d.date)\u{1F}\(d.title)") }
        for n in dayTimes.nudges(after: now) { parts.append("bed\u{1F}\(n.day)\u{1F}\(ISOTime.string(from: n.at))") }
        if let timer {
            let moments: [Date?] = [timer.startedAt, timer.endsAt, timer.pausedAt]
            let times: [String] = moments.map { String($0?.timeIntervalSince1970 ?? 0) }
            parts.append((["timer", timer.id] + times).joined(separator: "\u{1F}"))
        }
        return parts.joined(separator: "\u{1E}")
    }

    // MARK: - Engine

    private func makeSession() -> URLSession {
        options.fixtureServer ? FixtureServer.session() : URLSession.shared
    }

    private func startEngine(_ url: URL) {
        stopEngine()
        let store = tokens
        let api = APIClient(baseURL: url, session: makeSession(), token: { store.token })
        let made = SyncEngine(container: container, api: api)
        made.onSynced = { [weak self] in self?.syncFinished() }
        made.queue.onBlocksChanged = { [weak self] in self?.refreshScheduleSoon() }
        made.queue.onApplied = { [weak self] action, result in
            self?.capture.actionApplied(type: action.type, result: result)
            if action.type == "set_day_times" { SentOn.keep(result.sentOn) }
            if action.type == "start_timer" { self?.focus.startTaken(action.dataObject["id"] as? String) }
        }
        capture.engine = made
        engine = made
        focus.actions = BlockActions(engine: made)
        focus.followsServer = { [weak made] in made?.can.contains("timer") ?? false }
        focus.onChange = { [weak self] in self?.refreshScheduleSoon() }
        let gymStore = gym
        made.onTimers = { [weak self] rows in self?.focus.serverTimers(rows) }
        made.onGym = { payload in gymStore.serverUpdate(payload) }
        gym.perform = { [weak made] draft in made?.perform(draft) }
        money.fetch = { try await api.money() }
        goals.fetch = { try await api.goals() }
        let routineStore = routines
        made.onRoutines = { payload in routineStore.serverUpdate(payload) }
        routines.perform = { [weak self, weak made] draft in
            made?.perform(draft)
            self?.refreshCardSoon()
        }
        let mealStore = meals
        made.onMeals = { payload in mealStore.serverUpdate(payload) }
        meals.perform = { [weak made] draft in made?.perform(draft) }
        made.queue.onRefused = { [weak self] draft, later in
            routineStore.refused(draft, later: later)
            mealStore.refused(draft, later: later)
            self?.focus.refused(draft)
            // An Undo still on offer is for a change that never counted. No Undo is ever about a
            // timer or a gym session, and the app stops those by itself.
            if !["stop_timer", "end_gym_session"].contains(draft.type) { self?.undo.clear() }
        }
        let weekStore = week
        made.onWeek = { payload in weekStore.serverUpdate(payload) }
        week.perform = { [weak made] draft in made?.perform(draft) }
        serverAddress = url.absoluteString
        made.startNetworkMonitor()
        if isActive { made.sceneBecameActive() }
    }

    private func stopEngine() {
        capture.engine = nil
        engine?.sceneBecameInactive()
        engine?.stopNetworkMonitor()
        engine = nil
        focus.actions = nil
        focus.onChange = nil
        focus.followsServer = { false }
        gym.perform = nil
        money.fetch = nil
        goals.fetch = nil
        routines.perform = nil
        meals.perform = nil
        week.perform = nil
    }
}
