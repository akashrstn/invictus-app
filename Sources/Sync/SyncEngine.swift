import Foundation
import Network
import Observation
import SwiftData

/// Keeps the cache in step with the server. `syncNow` sends the queued actions first, then asks
/// for what changed since the saved marker. It runs when the app comes to the front, when the
/// network comes back, and every 5 minutes while the app is in front. In front it also asks every few
/// seconds which timer runs, so that one started on the laptop shows here by itself.
@MainActor
@Observable
final class SyncEngine {
    static let interval: TimeInterval = 300
    /// Between two looks at the timer, and after one that got no answer.
    static let timerInterval: TimeInterval = 4
    static let timerRetry: TimeInterval = 20

    /// True after a request got no answer; false again after one that did.
    private(set) var isOffline = false
    /// True after the server answered but the sync failed (an error status, or an answer that could
    /// not be read), so the day on screen may be old. False again after the next good sync.
    private(set) var syncFailed = false
    private(set) var lastSyncedAt: Date?
    /// True after a 401: the phone has to be paired again.
    private(set) var needsPairing = false
    private(set) var isSyncing = false
    /// The night screen's data from the last sync (kept in SyncState, so it shows offline).
    private(set) var night: NightPayload = .empty
    /// The welcome back after a gap, while there is one (kept in SyncState too).
    private(set) var restart: RestartPayload?
    /// What the server can do beyond the usual, as its last answer said: "missed_day" is a day and a time
    /// for a block sent on.
    private(set) var can: Set<String> = []
    /// The timer the last sync named, when the server can.
    private(set) var serverTimer: ServerTimer?

    let queue: ActionQueue

    /// The review inbox without what he has already dealt with here: the list, and every count of it.
    var toSort: [ReviewEntry] {
        let choices = queue.reviewChoices
        return night.reviewItems.filter { !choices.covers($0) }
    }

    /// What was sorted on its own, without the ones he has undone here.
    var sortedAlone: [SortedCapture] {
        let choices = queue.reviewChoices
        return night.sorted.filter { !choices.undone.contains($0.id) }
    }

    /// One line for the screen when the server dropped an action. The screen clears it.
    var notice: String? {
        get { queue.notice }
        set { queue.notice = newValue }
    }

    /// The notice is in front of him: from now on it may clear itself.
    func noticeSeen() { queue.noticeSeen() }

    private let context: ModelContext
    /// Kept so the store outlives its context: a context whose container is gone crashes.
    let container: ModelContainer
    /// The API, also used directly for reads that are not synced (N7: the audit log; N16: search
    /// and the Stuck list, online only).
    let api: APIClient
    private let now: () -> Date
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var pathWasSatisfied = true
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    /// Called after every sync that reached the server and wrote its answer (notifications hang off it).
    @ObservationIgnored var onSynced: (@MainActor () -> Void)?
    /// Called with the focus timers a sync brings (FocusTimerController takes them). Not when the server
    /// names the timer itself: `serverTimer` is then the truth.
    @ObservationIgnored var onTimers: (@MainActor ([TimerRow]) -> Void)?
    /// Called with each gym object a sync brings (GymStore takes it).
    @ObservationIgnored var onGym: (@MainActor (GymPayload) -> Void)?
    /// Called with each routines object a sync brings (RoutinesStore takes it, N11).
    @ObservationIgnored var onRoutines: (@MainActor (RoutinesPayload) -> Void)?
    /// Called with each meals object a sync brings (MealsStore takes it, N12).
    @ObservationIgnored var onMeals: (@MainActor (MealsPayload) -> Void)?
    /// Called with each week object a sync brings (WeekStore takes it, N9).
    @ObservationIgnored var onWeek: (@MainActor (WeekPayload) -> Void)?

    init(container: ModelContainer, api: APIClient, now: @escaping () -> Date = { AppClock.now() }) {
        let context = container.mainContext
        self.context = context
        self.container = container
        self.api = api
        self.now = now
        self.queue = ActionQueue(context: context, api: api, now: now)
        let saved = (try? context.fetch(FetchDescriptor<SyncState>()))?.first
        self.lastSyncedAt = saved?.lastSyncedAt
        self.night = NightPayload.fromCache(saved?.nightJSON)
        self.restart = RestartPayload.fromCache(saved?.restartJSON)
        self.can = Set((saved?.can ?? "").split(separator: ",").map(String.init))
    }

    // MARK: - Sync

    /// Flushes the queue, then pulls changes. Never throws: the outcome is in `isOffline`,
    /// `syncFailed`, `needsPairing`, `lastSyncedAt` and `notice`.
    /// `full` asks for everything (since 0): rows the phone has that the server does not send are
    /// dropped, which clears anything an earlier sync left behind.
    func syncNow(force: Bool = false, full: Bool = false) async {
        // A tap while a sync runs must not wait for the next trigger (up to 5 minutes): the
        // running sync goes round once more and sends it.
        if isSyncing {
            rerun = true
            pendingForce = pendingForce || force
            pendingFull = pendingFull || full
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        var passForce = force, passFull = full
        repeat {
            rerun = false
            pendingForce = false
            pendingFull = false
            // In a task of its own: locking the phone cancels the one that asked, and a request cut off
            // half way read as offline.
            await Task { [passForce, passFull] in
                await self.syncOnce(force: passForce, full: passFull)
            }.value
            // A rerun carries what the call made meanwhile asked for (a pull to refresh is full).
            passForce = pendingForce
            passFull = pendingFull
        } while rerun
    }

    @ObservationIgnored private var rerun = false
    @ObservationIgnored private var pendingForce = false
    @ObservationIgnored private var pendingFull = false
    @ObservationIgnored private var checkedPlannerTasks = false
    @ObservationIgnored private var checkedDayTimes = false
    @ObservationIgnored private var checkedBoards = false
    // Each payload as it was last written to SyncState: an equal one is not encoded again.
    @ObservationIgnored private var nightWritten = Written<NightPayload>()
    @ObservationIgnored private var gymWritten = Written<GymPayload>()
    @ObservationIgnored private var routinesWritten = Written<RoutinesPayload>()
    @ObservationIgnored private var mealsWritten = Written<MealsPayload>()
    @ObservationIgnored private var weekWritten = Written<WeekPayload>()

    private func syncOnce(force: Bool, full: Bool) async {
        do {
            try await queue.flush(force: force)
            let state = try SyncState.current(in: context)
            var response = try await api.sync(since: full ? 0 : state.marker, database: state.databaseId)
            if state.plannerTasksEnabled != true, response.full != true {
                if response.changed?.tasks != nil || response.gone?.tasks != nil {
                    // A delta can advertise tasks, but the phone still needs the complete list.
                    response = try await api.sync(since: 0)
                } else if !checkedPlannerTasks, let probe = try? await api.sync(since: 0),
                          probe.changed?.tasks != nil {
                    // An upgraded phone can have a current marker before it has ever fetched tasks.
                    response = probe
                }
            }
            if state.dayTimesLoaded != true, response.full != true, !checkedDayTimes,
               response.settings?[DayTimes.usualWakeKey] != nil {
                // This phone synced before it knew day times: a change-only answer leaves out the ones
                // already set (on the laptop), so it asks for everything once.
                response = try await api.sync(since: 0)
                checkedDayTimes = true
            }
            if response.full != true, !checkedBoards, try hasBlockWithoutPlace() {
                // Blocks kept from before the server sent each card's board and module: a change-only answer never
                // names them again, so it asks for everything once.
                response = try await api.sync(since: 0)
            }
            checkedBoards = true
            if response.full != true, !queue.planner.isLoaded, response.changed?.events != nil {
                // The first answer with the planner's own tables: the phone needs all of each.
                response = try await api.sync(since: 0)
            }
            try apply(response)
            checkedPlannerTasks = true
            isOffline = false
            syncFailed = false
            needsPairing = false
            onSynced?()
        } catch is CancellationError {
            // Says nothing about the network or the server.
        } catch {
            switch error as? APIError {
            case .some(.offline): isOffline = true
            case .some(.unauthorised): needsPairing = true
            default:
                isOffline = false
                syncFailed = true
            }
        }
    }

    /// POST /uploads for a capture's image (N6). Throws APIError.offline with no network.
    func upload(_ image: Data, contentType: String) async throws -> String {
        do {
            let name = try await api.upload(image, contentType: contentType)
            isOffline = false
            return name
        } catch {
            if (error as? APIError) == .offline { isOffline = true }
            throw error
        }
    }

    /// Queues an action without starting a sync (the caller syncs once after a batch).
    func enqueueOnly(_ draft: ActionDraft) -> Bool {
        (try? queue.enqueue(draft)) != nil
    }

    /// Queues an action (the cache shows it at once) and tries to send it.
    func perform(_ draft: ActionDraft) {
        do {
            try queue.enqueue(draft)
        } catch {
            return
        }
        Task { await self.syncNow() }
    }

    /// Writes a sync answer into the cache and saves the new marker.
    /// It runs on the main actor after every tap, so it does only what the answer asks for: a
    /// table with no rows in the delta and none gone is not read, and a value is written only when
    /// it differs (an equal write still marks the row changed, which saves it again and redraws
    /// every list that shows its table).
    /// All of it or none: the queued changes come off the cache first, so a failure half way would leave
    /// his ticks gone from the screen.
    func apply(_ response: SyncResponse) throws {
        if context.hasChanges { try context.save() }
        do {
            try write(response)
        } catch {
            context.rollback()
            throw error
        }
    }

    /// For tests: runs before the answer is saved, and may throw.
    @ObservationIgnored var beforeSave: (() throws -> Void)?

    private func write(_ response: SyncResponse) throws {
        let full = response.full ?? false
        let changed = response.changed
        let gone = response.gone
        try queue.rewindOptimistic()

        // Blocks
        if SyncEngine.touches(changed?.blocks, gone?.blocks, full: full) {
            let rows = changed?.blocks ?? []
            var cached: [String: Block] = [:]
            for item in try context.fetch(FetchDescriptor<Block>()) { cached[item.id] = item }
            var incoming = Set<String>()
            for row in rows {
                incoming.insert(row.id)
                if let item = cached[row.id] {
                    SyncEngine.fill(item, from: row)
                } else {
                    let item = Block(id: row.id, day: row.day ?? "", startAt: row.startAt ?? "",
                                     endAt: row.endAt ?? "", title: row.title ?? "", kind: row.kind ?? "fixed")
                    SyncEngine.fill(item, from: row)
                    context.insert(item)
                    cached[row.id] = item
                }
            }
            // A block placed on the phone and still queued is not on the server yet: it stays.
            let mine = try queue.queuedTargetIds(kind: QueuedAction.targetNewBlock, createdOnly: true)
            let remove = full ? Set(cached.keys).subtracting(incoming) : Set((gone?.blocks ?? []).map { $0.text })
            for id in remove.subtracting(mine) {
                if let item = cached[id] { context.delete(item) }
            }
        }

        // Small tasks
        if SyncEngine.touches(changed?.smallTasks, gone?.smallTasks, full: full) {
            let rows = changed?.smallTasks ?? []
            var cached: [String: SmallTask] = [:]
            for item in try context.fetch(FetchDescriptor<SmallTask>()) { cached[item.id] = item }
            var incoming = Set<String>()
            for row in rows {
                incoming.insert(row.id)
                let item: SmallTask
                if let found = cached[row.id] {
                    item = found
                } else {
                    item = SmallTask(id: row.id, title: row.title ?? "", area: row.area ?? "")
                    context.insert(item)
                    cached[row.id] = item
                }
                SyncEngine.set(item, \.title, row.title ?? item.title)
                SyncEngine.set(item, \.area, row.area ?? item.area)
                SyncEngine.set(item, \.module, row.module)
                SyncEngine.set(item, \.createdDay, row.createdDay ?? item.createdDay)
                SyncEngine.set(item, \.state, row.state ?? item.state)
                SyncEngine.set(item, \.carriedDays, row.carriedDays ?? item.carriedDays)
                SyncEngine.set(item, \.source, row.source)
                SyncEngine.set(item, \.changedAt, row.changedAt)
            }
            // A task made on the phone and still queued is not on the server yet: it stays.
            let mine = try queue.queuedTargetIds(kind: QueuedAction.targetSmallTask, createdOnly: true)
            let remove = full ? Set(cached.keys).subtracting(incoming) : Set((gone?.smallTasks ?? []).map { $0.text })
            for id in remove.subtracting(mine) {
                if let item = cached[id] { context.delete(item) }
            }
        }

        if changed?.tasks != nil || gone?.tasks != nil {
            try applyPlannerTasks(changed?.tasks, gone: gone?.tasks ?? [], full: full)
        }

        // Wake and sleep times by day. An older server sends no key, and the cache stays.
        if changed?.daySettings != nil || gone?.daySettings != nil {
            var cached: [String: DaySetting] = [:]
            for item in try context.fetch(FetchDescriptor<DaySetting>()) { cached[item.day] = item }
            let rows = changed?.daySettings ?? []
            for row in rows {
                let item: DaySetting
                if let found = cached[row.day] {
                    item = found
                } else {
                    item = DaySetting(day: row.day)
                    context.insert(item)
                    cached[row.day] = item
                }
                item.wakeTime = row.wakeTime
                item.sleepTime = row.sleepTime
                item.changedAt = row.changedAt
                item.version = row.version
            }
            var remove = Set((gone?.daySettings ?? []).map(\.text))
            if full, changed?.daySettings != nil { remove.formUnion(Set(cached.keys).subtracting(rows.map(\.day))) }
            // Emptied, not deleted: an empty row means the usual times, and a queued change may be
            // about to go back on top of it.
            for day in remove {
                cached[day]?.wakeTime = nil
                cached[day]?.sleepTime = nil
            }
        }

        // Inbox picks
        if SyncEngine.touches(changed?.inboxPicks, gone?.inboxPicks, full: full) {
            let rows = changed?.inboxPicks ?? []
            var cached: [String: Pick] = [:]
            for item in try context.fetch(FetchDescriptor<Pick>()) { cached[item.id] = item }
            var incoming = Set<String>()
            for row in rows {
                incoming.insert(row.id)
                let item: Pick
                if let found = cached[row.id] {
                    item = found
                } else {
                    item = Pick(id: row.id)
                    context.insert(item)
                    cached[row.id] = item
                }
                SyncEngine.set(item, \.day, row.day)
                SyncEngine.set(item, \.title, row.title)
                SyncEngine.set(item, \.area, row.area)
                SyncEngine.set(item, \.state, row.state)
                SyncEngine.set(item, \.changedAt, row.changedAt)
                SyncEngine.set(item, \.type, row.type)
                SyncEngine.set(item, \.ref, row.ref)
                SyncEngine.set(item, \.text, row.text)
                SyncEngine.set(item, \.removedAt, row.removedAt)
                SyncEngine.set(item, \.slotStart, row.slotStart)
                SyncEngine.set(item, \.slotMin, row.slotMin)
            }
            // A pick made on the phone and still queued is not on the server yet: it stays.
            let mine = try queue.queuedTargetIds(kind: QueuedAction.targetPick, createdOnly: true)
            let remove = full ? Set(cached.keys).subtracting(incoming) : Set((gone?.inboxPicks ?? []).map { $0.text })
            for id in remove.subtracting(mine) {
                if let item = cached[id] { context.delete(item) }
            }
        }

        var settingsFromServer = Set<String>()
        // Settings: the top-level object is written into this table too.
        if SyncEngine.touches(changed?.settings, gone?.settings, full: full) || response.settings?.isEmpty == false {
            let rows = changed?.settings ?? []
            var cached: [String: Setting] = [:]
            for item in try context.fetch(FetchDescriptor<Setting>()) { cached[item.key] = item }
            var incoming = Set<String>()
            for row in rows {
                incoming.insert(row.key)
                let value = row.value?.text ?? ""
                if let item = cached[row.key] {
                    SyncEngine.set(item, \.value, value)
                    SyncEngine.set(item, \.changedAt, row.changedAt)
                } else {
                    let item = Setting(key: row.key, value: value, changedAt: row.changedAt)
                    context.insert(item)
                    cached[row.key] = item
                }
            }
            let mine = try queue.queuedTargetIds(kind: QueuedAction.targetSetting, createdOnly: false)
            let remove = full ? Set(cached.keys).subtracting(incoming) : Set((gone?.settings ?? []).map { $0.text })
            // The top-level settings object (night_lock) wins over the table and is never removed by it.
            let top = response.settings ?? [:]
            for key in remove.subtracting(mine).subtracting(top.keys) {
                if let item = cached[key] {
                    context.delete(item)
                    cached[key] = nil
                }
            }
            settingsFromServer = incoming.union(top.keys)
            for (key, value) in top {
                if let item = cached[key] {
                    SyncEngine.set(item, \.value, value.text)
                } else {
                    let item = Setting(key: key, value: value.text)
                    context.insert(item)
                    cached[key] = item
                }
            }
        }

        // Deadlines: the optional feed holds the whole list when it is there.
        if response.deadlines != nil || SyncEngine.touches(changed?.deadlineTicks, gone?.deadlineTicks, full: false) {
            var cached: [String: Deadline] = [:]
            for item in try context.fetch(FetchDescriptor<Deadline>()) { cached[item.key] = item }
            if let rows = response.deadlines {
                var incoming = Set<String>()
                for row in rows {
                    incoming.insert(row.key)
                    if let item = cached[row.key] {
                        SyncEngine.set(item, \.title, row.title)
                        SyncEngine.set(item, \.due, row.due)
                        SyncEngine.set(item, \.ticked, row.ticked)
                    } else {
                        let item = Deadline(key: row.key, title: row.title, due: row.due, ticked: row.ticked)
                        context.insert(item)
                        cached[row.key] = item
                    }
                }
                for key in Set(cached.keys).subtracting(incoming) {
                    if let item = cached[key] {
                        context.delete(item)
                        cached[key] = nil
                    }
                }
            } else {
                // No list (an older server): ticks still move the deadlines already cached.
                for tick in changed?.deadlineTicks ?? [] {
                    if let item = cached[tick.deadlineKey] { SyncEngine.set(item, \.ticked, tick.isTicked) }
                }
                for key in (gone?.deadlineTicks ?? []).map({ $0.text }) {
                    if let item = cached[key] { SyncEngine.set(item, \.ticked, false) }
                }
            }
        }

        let moment = now()
        if let lock = response.lock {
            try LockCache.store(lock, in: context, at: moment)
        }
        let state = try SyncState.current(in: context)
        if changed?.tasks != nil || gone?.tasks != nil { SyncEngine.set(state, \.plannerTasksEnabled, true) }
        if full, changed?.daySettings != nil { SyncEngine.set(state, \.dayTimesLoaded, true) }
        SyncEngine.set(state, \.marker, response.marker)
        SyncEngine.set(state, \.databaseId, response.database)
        state.lastSyncedAt = moment
        SyncEngine.set(state, \.serverURL, api.baseURL.absoluteString)
        // The night screen's data: missing means empty (an older server).
        let nightNow = response.night ?? .empty
        if !nightWritten.holds(nightNow, in: state.nightJSON) {
            state.nightJSON = nightNow.cacheData()
            nightWritten = Written(payload: nightNow, data: state.nightJSON)
        }
        var restartNow = response.restart
        restartNow?.day = response.lock?.today ?? DayKey.key(for: moment)
        if RestartPayload.fromCache(state.restartJSON) != restartNow { state.restartJSON = restartNow?.cacheData() }
        // The gym object: kept as it was when the server sends none (an older server).
        if let gym = response.gym {
            if !gymWritten.holds(gym, in: state.gymJSON) {
                state.gymJSON = gym.cacheData()
                gymWritten = Written(payload: gym, data: state.gymJSON)
            }
        }
        // The routines object: kept as it was when the server sends none (an older server).
        if let routines = response.routines {
            if !routinesWritten.holds(routines, in: state.routinesJSON) {
                state.routinesJSON = routines.cacheData()
                routinesWritten = Written(payload: routines, data: state.routinesJSON)
            }
        }
        if let meals = response.meals {
            if !mealsWritten.holds(meals, in: state.mealsJSON) {
                state.mealsJSON = meals.cacheData()
                mealsWritten = Written(payload: meals, data: state.mealsJSON)
            }
        }
        // The week object (N9): kept as it was when the server sends none (an older server).
        if let week = response.week {
            if !weekWritten.holds(week, in: state.weekJSON) {
                state.weekJSON = week.cacheData()
                weekWritten = Written(payload: week, data: state.weekJSON)
            }
        }
        // The planner's own tables. A full answer without them: the server does not send them (any more).
        let plannerSent = changed?.events != nil || gone?.events != nil
        let plannerNow: PlannerRows? = if full {
            changed?.events == nil ? nil : queue.planner.server.merging(changed, gone: gone, full: true)
        } else {
            queue.planner.isLoaded && plannerSent ? queue.planner.server.merging(changed, gone: gone, full: false) : nil
        }
        let takesPlanner = full || plannerNow != nil
        if takesPlanner, plannerNow != queue.planner.server || !queue.planner.isLoaded || state.plannerJSON == nil {
            SyncEngine.set(state, \.plannerJSON, plannerNow.flatMap(PlannerStore.cacheData))
        }
        let canNow = response.can ?? []
        SyncEngine.set(state, \.can, canNow.joined(separator: ","))
        // Fresh server rows went in above; what is still queued goes back on top of them.
        try beforeSave?()
        try queue.reapplyOptimistic(settingsFromServer: settingsFromServer)
        try context.save()
        lastSyncedAt = moment
        if takesPlanner { queue.planner.take(plannerNow, waiting: try queue.pending()) }
        // Only now: a store that saves something of its own must not save half an answer.
        if night != nightNow { night = nightNow }
        queue.reviewListArrived()
        let namesTimer = canNow.contains("timer")
        if !namesTimer, let timers = changed?.timerSessions, !timers.isEmpty { onTimers?(timers) }
        let timerNow = namesTimer ? response.timer : nil
        if serverTimer != timerNow { serverTimer = timerNow }
        if restart != restartNow { restart = restartNow }
        if can != Set(canNow) { can = Set(canNow) }
        if let gym = response.gym { onGym?(gym) }
        if let routines = response.routines { onRoutines?(routines) }
        if let meals = response.meals { onMeals?(meals) }
        if let week = response.week { onWeek?(week) }
    }

    private func applyPlannerTasks(_ rows: [PlannerTaskRow]?, gone: [LooseText], full: Bool) throws {
        guard SyncEngine.touches(rows, gone, full: full) else { return }
        var cached: [String: PlannerTask] = [:]
        for task in try context.fetch(FetchDescriptor<PlannerTask>()) { cached[task.id] = task }
        for row in rows ?? [] {
            let task: PlannerTask
            if let found = cached[row.id] {
                task = found
            } else {
                task = PlannerTask(id: row.id, list: row.list, title: row.title)
                context.insert(task)
                cached[row.id] = task
            }
            SyncEngine.set(task, \.list, row.list)
            SyncEngine.set(task, \.title, row.title)
            SyncEngine.set(task, \.area, row.area)
            SyncEngine.set(task, \.module, row.module)
            SyncEngine.set(task, \.dueDay, row.dueDay)
            SyncEngine.set(task, \.doneAt, row.doneAt)
            SyncEngine.set(task, \.anchor, row.anchor)
            SyncEngine.set(task, \.sortRank, row.sortRank)
            SyncEngine.set(task, \.version, row.version)
            SyncEngine.set(task, \.changedAt, row.changedAt)
            SyncEngine.set(task, \.deletedAt, row.deletedAt)
        }
        var remove = Set(gone.map(\.text))
        if full, let rows {
            remove.formUnion(Set(cached.keys).subtracting(rows.map(\.id)))
        }
        let queuedAdds = try queue.queuedTargetIds(kind: QueuedAction.targetPlannerTask, createdOnly: true)
        for id in remove.subtracting(queuedAdds) {
            if let task = cached[id] { context.delete(task) }
        }
    }

    private func hasBlockWithoutPlace() throws -> Bool {
        // The two came to the server together, and every card has a board, so the board tells for both.
        let waiting = FetchDescriptor<Block>(predicate: #Predicate<Block> { $0.chunkId != nil && $0.board == nil })
        return try context.fetchCount(waiting) > 0
    }

    private static func fill(_ item: Block, from row: BlockRow) {
        set(item, \.planId, row.planId ?? item.planId)
        set(item, \.day, row.day ?? item.day)
        set(item, \.startAt, row.startAt ?? item.startAt)
        set(item, \.endAt, row.endAt ?? item.endAt)
        set(item, \.title, row.title ?? item.title)
        set(item, \.kind, row.kind ?? item.kind)
        set(item, \.chunkId, row.chunkId)
        set(item, \.linkType, row.linkType ?? "none")
        set(item, \.link, row.link)
        set(item, \.state, row.state ?? item.state)
        set(item, \.firstStep, row.firstStep)
        set(item, \.changedAt, row.changedAt)
        set(item, \.board, row.board)
        set(item, \.lane, row.lane)
    }

    /// Writes a value only when it differs from the one the row holds.
    private static func set<Row: AnyObject, Value: Equatable>(_ row: Row, _ path: ReferenceWritableKeyPath<Row, Value>,
                                                              _ value: Value) {
        if row[keyPath: path] != value { row[keyPath: path] = value }
    }

    /// Whether an answer has anything for a table: rows that changed, ids that went, or a full
    /// sync (which drops every row it does not name, so the table has to be read).
    private static func touches<Row, Id>(_ rows: [Row]?, _ gone: [Id]?, full: Bool) -> Bool {
        full || rows?.isEmpty == false || gone?.isEmpty == false
    }

    /// A payload as it was last written to SyncState, with the bytes written. The cache holds a
    /// payload when both still match: bytes another writer replaced (GymStore's accepted target)
    /// do not, so the server's object goes over them as before.
    private struct Written<Payload: Equatable> {
        var payload: Payload?
        var data: Data?

        func holds(_ fresh: Payload, in cached: Data?) -> Bool {
            payload == fresh && data == cached
        }
    }

    // MARK: - Triggers

    /// Call when scenePhase becomes active: syncs now and every 5 minutes while in front.
    func sceneBecameActive() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            await self?.syncNow(force: true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(SyncEngine.interval * 1_000_000_000))
                if Task.isCancelled { return }
                await self?.syncNow()
            }
        }
        watchTask?.cancel()
        watchTask = Task { [weak self] in
            var wait = SyncEngine.timerInterval
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled { return }
                let answered = await self?.checkTimer() ?? false
                wait = answered ? SyncEngine.timerInterval : SyncEngine.timerRetry
            }
        }
    }

    /// Asks which timer runs, and syncs when it is not the one the last sync named. False when no
    /// answer came. Asks nothing of a server that cannot tell.
    @discardableResult
    func checkTimer() async -> Bool {
        guard can.contains("timer"), !isSyncing, !needsPairing else { return true }
        do {
            if try await api.timer() != serverTimer {
                await syncNow()
                return !isOffline && !syncFailed
            }
            return true
        } catch {
            return false
        }
    }

    /// Call when scenePhase leaves active: stops the 5 minute timer and the looks at the focus timer. A
    /// sync under way finishes.
    func sceneBecameInactive() {
        timerTask?.cancel()
        timerTask = nil
        watchTask?.cancel()
        watchTask = nil
    }

    /// Watches the network; when it comes back, the queue is flushed and a sync runs.
    func startNetworkMonitor() {
        guard monitor == nil else { return }
        let watcher = NWPathMonitor()
        watcher.pathUpdateHandler = { [weak self] path in
            let satisfied = (path.status == .satisfied)
            Task { @MainActor in
                self?.networkChanged(satisfied: satisfied)
            }
        }
        watcher.start(queue: DispatchQueue(label: "sync.network-monitor"))
        monitor = watcher
    }

    func stopNetworkMonitor() {
        monitor?.cancel()
        monitor = nil
    }

    /// The network came or went. Coming back flushes the queue at once, backoff or not.
    func networkChanged(satisfied: Bool) {
        let returned = satisfied && !pathWasSatisfied
        pathWasSatisfied = satisfied
        if !satisfied {
            isOffline = true
        } else if returned {
            Task { await self.syncNow(force: true) }
        }
    }
}
