import SwiftUI
import SwiftData

/// Today: one layout for the morning and the rest of the day. The date (with the gear), a
/// banner on a special date, the timeline (a thin rail at true scale with a now marker, the
/// day's blocks beside it), "Due" for the next 3 days, and a quiet line that opens Small tasks.
/// With no blocks for today it shows the planning sheet stub instead of the timeline.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var blocks: [Block]
    @Query private var deadlines: [Deadline]
    @Query private var smallTasks: [SmallTask]
    @Query private var plannerTasks: [PlannerTask]
    @Query private var syncStates: [SyncState]
    @Query private var settings: [Setting]

    @State private var showingSettings = false
    @State private var showingSearch = false
    @Environment(\.lockBanner) private var lockBanner
    @State private var showingSmallTasks = false
    @State private var showingNight = false
    /// The routine block opened to its steps (N11).
    @State private var routineBlockId: String?
    /// Blocks tapped open or shut, against what is open by default.
    @State private var toggled: Set<String> = []
    /// Collapse all / Open all: what a block is by default before any single tap.
    @State private var openMode: OpenMode = .auto
    /// The replan sheet, and his choices in it: kept after a cancel or a refused replan, so
    /// opening it again shows what he chose (a draft is never lost).
    @State private var showingReplan = false
    @State private var showingEarlier = false
    @State private var justFinished: Set<String> = []
    @State private var replanChoices: [String: ReplanChoice] = [:]
    /// "Moved 2 blocks" for a few seconds after he confirms.
    @State private var replannedLine: String?

    /// A fixed moment for snapshots; nil follows the clock.
    private let fixedNow: Date?

    init(now: Date? = nil) {
        self.fixedNow = now
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    private var finishedById: [String: Bool] {
        Dictionary(blocks.map { ($0.id, $0.isFinished) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        Group {
            if let fixedNow {
                page(now: fixedNow)
            } else {
                TimelineView(.everyMinute) { context in
                    page(now: AppClock.shifted(context.date))
                }
            }
        }
        .background(palette.paper.ignoresSafeArea())
        .sheet(isPresented: $showingSettings) {
            SettingsScreen()
                .environment(model)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingSmallTasks) {
            SmallTasksView()
                .environment(model)
                .modelContainer(model.container)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: Binding(get: { routineBlockId != nil }, set: { if !$0 { routineBlockId = nil } })) {
            routineSheet
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingReplan) {
            replanSheet
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        // A block he ticks off while Today is open stays in view (with its undo) rather than
        // folding away under Earlier at once; it folds the next time Today opens.
        .onChange(of: finishedById) { old, new in
            for (id, finished) in new where finished && old[id] == false { justFinished.insert(id) }
        }
        .onChange(of: model.focus.replanRequested, initial: true) { _, requested in
            guard requested else { return }
            model.focus.replanRequested = false
            openReplan()
        }
        .fullScreenCover(isPresented: $showingNight) {
            NightView(onClose: { showingNight = false })
                .environment(model)
                .modelContainer(model.container)
        }
    }

    private func page(now: Date) -> some View {
        let dayKey = DayKey.key(for: now)
        let today = todayBlocks(dayKey: dayKey)
        let summary = NowSummary.make(today, now: now)
        let due = TimelineLayout.dueSoon(deadlines, today: dayKey)
        let footer = taskFooter
        return ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                if showingSearch {
                    // N16: the search pull-down (Sources/Screens/Search/SearchPanel.swift).
                    SearchPanel(onClose: { showingSearch = false })
                }
                if let lockBanner {
                    // The lock's line for tonight (rows 4 and 5): part of the page, so it scrolls.
                    LockBanner(text: lockBanner.text, identifier: lockBanner.identifier)
                        .padding(.horizontal, -Tokens.Space.s4)
                }
                header(dayKey: dayKey, warning: model.signatureClock?.isWarning(now: now) ?? false)
                status
                if let banner = bannerText(dayKey: dayKey) {
                    BannerCard(text: banner)
                }
                lead(summary, blocks: today, now: now)
                if !summary.missed.isEmpty {
                    MissedRow(titles: summary.missed.compactMap { id in today.first { $0.id == id }?.title },
                              urgent: !summary.isCurrentLead,
                              onReplan: { openReplan() })
                }
                if showsNightEntry(now: now) {
                    NightEntryRow { showingNight = true }
                }
                if !today.isEmpty {
                    VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                        dayHeading
                        // Only blocks still to come count: a missed block is not "left".
                        let ahead = TodayView.blocksAhead(today, now: now)
                        if !ahead.isEmpty {
                            DaySummaryRow(left: ahead.count, freeFrom: ahead.compactMap(\.end).max())
                                .padding(.bottom, Tokens.Space.s1)
                        }
                        // A fixed block's Now card has no buttons, so its card stays open below.
                        let featured = summary.featuredId.flatMap { id in
                            today.first { $0.id == id }?.kind == "fixed" ? nil : id
                        }
                        // Finished blocks already over fold into one line; Open all shows them.
                        let earlier = today.filter {
                            $0.isFinished && !justFinished.contains($0.id) && ($0.end.map { $0 <= now } ?? false)
                        }
                        let folded = !earlier.isEmpty && !showingEarlier && openMode != .open
                        if !earlier.isEmpty {
                            EarlierRow(titles: earlier.map(\.title), open: !folded) {
                                withAnimation(Motion.state(reduceMotion)) { showingEarlier.toggle() }
                            }
                        }
                        let shown = folded ? today.filter { block in !earlier.contains { $0.id == block.id } } : today
                        if !shown.isEmpty {
                            timeline(shown, dayKey: dayKey, now: now, featured: featured)
                        }
                    }
                }
                if !due.isEmpty {
                    DueSection(deadlines: due, today: dayKey) { deadline in
                        model.engine?.perform(deadline.ticked ? .untickDeadline(deadline.key) : .tickDeadline(deadline.key))
                    }
                }
                if let footer {
                    Button { showingSmallTasks = true } label: {
                        Text(footer)
                            .scaledFont(Tokens.Text.sm)
                            .foregroundStyle(palette.muted)
                            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today.footer")
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s2)
            // Room for the floating tab bar and the +.
            .padding(.bottom, 160)
        }
        .refreshable {
            // Pulling down syncs and opens search, which stays open until its close button.
            showingSearch = true
            await model.refresh()
        }
    }

    /// The Now card, or what stands in for it when nothing is on or next.
    @ViewBuilder
    private func lead(_ summary: NowSummary, blocks: [Block], now: Date) -> some View {
        switch summary.lead {
        case .current(let id), .next(let id):
            if let block = blocks.first(where: { $0.id == id }) {
                let isCurrent = summary.lead == .current(id: id)
                NowCard(block: block, isCurrent: isCurrent, now: now,
                        onPrimary: { model.startTimer(blockId: block.id) },
                        onDone: {
                    model.focus.actions?.done(block.id)
                    if block.linkType == "recipe" { model.meals.ateFromBlock(day: block.day, recipe: block.link, title: block.title) }
                },
                        onSteps: model.routines.payload.hasSteps(block) ? { routineBlockId = block.id } : nil,
                        quiet: !isCurrent && !summary.missed.isEmpty)
                    .id(block.id)
                    .transition(.opacity)
            }
        case .dayDone:
            QuietCard(title: "That's today done",
                      detail: TodayView.dayDoneDetail(now: now, tomorrowPlanned: blocks.contains { $0.day > summaryDay(now) }),
                      identifier: "today.dayDone")
        case .noPlan:
            PlanningStub()
        }
    }

    /// The quiet status line: a dropped change first, then a replan just made, then offline.
    @ViewBuilder
    private var status: some View {
        if let notice = model.engine?.notice {
            StatusLine(text: notice, symbol: "exclamationmark.circle", identifier: "today.notice", warning: true,
                       onTap: { withAnimation(Motion.state(reduceMotion)) { model.engine?.notice = nil } })
                .transition(.opacity)
        } else if let replannedLine {
            StatusLine(text: replannedLine, symbol: "checkmark.circle", identifier: "today.replanned")
                .transition(.opacity)
        } else if let engine = model.engine, engine.isOffline {
            let waiting = engine.queue.pendingCount
            StatusLine(text: waiting == 0 ? "Offline. Showing what the phone last had."
                       : "Offline. \(waiting == 1 ? "1 change waits" : "\(waiting) changes wait") to send.",
                       symbol: "wifi.slash", identifier: "today.status")
                .transition(.opacity)
        }
    }

    /// "Your day", then a full-width Compact / Detailed switch drawn like the tab bar: a cream
    /// capsule slides under the chosen side. Compact opens only the block that is on or next,
    /// Detailed opens every block still to do.
    private var dayHeading: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Text("Your day")
                .scaledDisplay(Tokens.Text.lg, relativeTo: .title3, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            DetailSwitch(detailed: openMode == .open) { detailed in
                setOpenMode(detailed ? .open : .auto)
            }
        }
    }

    enum DayDetail: Hashable { case compact, detailed }

    // MARK: - Pieces

    private func header(dayKey: String, warning: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s3) {
            Text(TodayView.title(dayKey: dayKey))
                .scaledDisplay(Tokens.Text.xxl, digits: false)
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                // The date is context, not the task: it stops growing at the largest standard
                // size so the Now card stays on the first screen at accessibility sizes.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.today")
            Spacer(minLength: 0)
            GearButton(warning: warning) { showingSettings = true }
        }
    }

    private func timeline(_ today: [Block], dayKey: String, now: Date, featured: String?) -> some View {
        // Read here, not inside the row closure, so Today redraws when the routines object lands
        // after the blocks (the Steps button on a meal or study block depends on it).
        let stepsPayload = model.routines.payload
        let items = today.compactMap { block -> TimelineLayout.Item? in
            guard let start = block.start, let end = block.end else { return nil }
            return TimelineLayout.Item(id: block.id, start: start, end: end, finished: block.isFinished)
        }
        let current = TimelineLayout.currentIndex(items, now: now).map { items[$0].id }
        let firstOpen = TimelineLayout.firstOpenIndex(items, now: now).map { items[$0].id }
        let timed = today.filter { block in items.contains { $0.id == block.id } }
        return AgendaList(blocks: timed, now: now) { block in
            let role: BlockCard.Role = block.id == current ? .current : (block.id == firstOpen ? .firstOpen : .plain)
            let open = TodayView.isOpen(role: role, finished: block.isFinished, mode: openMode,
                                        tapped: toggled.contains(block.id), featured: block.id == featured)
            BlockCard(block: block, height: 0, role: role, expanded: open,
                      now: now, startIsPrimary: current == nil, hasSteps: stepsPayload.hasSteps(block),
                      actions: blockActions(dayKey: dayKey),
                      onToggle: { toggle(block.id) })
        }
    }

    /// The steps sheet for the opened block (a routine, a task, or any block with steps); Done and
    /// Not done go through the block's own tick, so the timeline and the sheet agree.
    @ViewBuilder
    private var routineSheet: some View {
        if let id = routineBlockId, let block = blocks.first(where: { $0.id == id }) {
            // The block's own Done and Not done, so a meal's "Eat it" step marks it eaten too.
            let actions = blockActions(dayKey: block.day)
            RoutineSheet(block: block, routines: model.routines,
                         onDone: { actions.done($0) }, onUndo: { actions.undo($0) },
                         onClose: { routineBlockId = nil })
        }
    }

    /// The block buttons, through BlockActions on the engine's queue.
    private func blockActions(dayKey: String) -> BlockCardActions {
        guard let engine = model.engine else { return BlockCardActions() }
        let actions = BlockActions(engine: engine)
        return BlockCardActions(
            // Start and Open timer both open the focus timer (Start also marks the block started).
            start: { id in model.startTimer(blockId: id) },
            done: { id in
                actions.done(id)
                if let b = blocks.first(where: { $0.id == id }), b.linkType == "recipe" {
                    model.meals.ateFromBlock(day: b.day, recipe: b.link, title: b.title)
                }
            },
            undo: { id in
                let meal = blocks.first(where: { $0.id == id && $0.linkType == "recipe" && $0.state == Block.stateDone })
                actions.notDone(id)
                if let b = meal { model.meals.ateFromBlock(day: b.day, recipe: b.link, title: b.title, done: false) }
            },
            notNeeded: { id in actions.notNeeded(id) },
            replan: { openReplan() },
            openTimer: { id in model.startTimer(blockId: id) },
            openRoutine: { id in routineBlockId = id }
        )
    }

    /// How blocks open: `auto` opens the current and the next open block; `collapsed` only the
    /// current one; `open` every block not ticked off, and the current one. A block the Now card
    /// already shows (`featured`) stays shut by default in `auto` and `collapsed`, so its title,
    /// first step and Start are not on the screen twice.
    enum OpenMode { case auto, collapsed, open }

    /// A tap flips a block against its mode's default.
    static func isOpen(role: BlockCard.Role, finished: Bool, mode: OpenMode, tapped: Bool, featured: Bool = false) -> Bool {
        let byDefault: Bool
        switch mode {
        case .auto: byDefault = role != .plain && !featured
        case .collapsed: byDefault = role == .current && !featured
        case .open: byDefault = role == .current || !finished
        }
        return byDefault != tapped
    }

    private func setOpenMode(_ mode: OpenMode) {
        withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
            openMode = mode
            toggled = []
        }
    }

    // MARK: - Replan

    /// The planner on today's cached blocks at the app's current time.
    private var replanPlanner: ReplanPlanner {
        let now = fixedNow ?? AppClock.now()
        return ReplanPlanner.forDay(blocks, day: DayKey.key(for: now), now: now)
    }

    /// Opens the sheet on the suggestion (Now where it fits, else Later or Keep), keeping his
    /// earlier choices for blocks still missed.
    private func openReplan() {
        let planner = replanPlanner
        var choices = planner.suggestedChoices()
        for (id, choice) in replanChoices where choices[id] != nil { choices[id] = choice }
        replanChoices = choices
        showingReplan = true
    }

    /// The sheet follows the clock minute by minute, so a Now slot never starts in the past by
    /// the time he confirms (the server refuses the whole replan if one does).
    private var replanSheet: some View {
        TimelineView(.everyMinute) { context in
            let now = fixedNow ?? AppClock.shifted(context.date)
            let planner = ReplanPlanner.forDay(blocks, day: DayKey.key(for: now), now: now)
            ReplanSheet(
                planner: planner,
                choices: $replanChoices,
                offline: model.engine?.isOffline ?? false,
                onConfirm: { _ in
                    // Worked out again at the moment of the tap, from the same choices.
                    let current = replanPlanner
                    confirmReplan(current.preview(replanChoices), day: DayKey.key(for: current.now))
                },
                onCancel: { showingReplan = false })
        }
    }

    /// Queues the replan (it moves the blocks on the phone at once) and closes the sheet. If the
    /// server refuses it, the queue puts the blocks back and says so; the choices stay for a retry.
    private func confirmReplan(_ entries: [ReplanPlanner.Entry], day: String) {
        guard ReplanPlanner.canConfirm(entries), let actions = model.focus.actions else { return }
        let moves = ReplanPlanner.moves(entries.filter { $0.choice != .keep })
        guard !moves.isEmpty, actions.perform(draft: .replanBlocks(day: day, moves: moves)) else { return }
        withAnimation(Motion.state(reduceMotion)) {
            showingReplan = false
            replannedLine = ReplanPlanner.doneLine(entries)
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            withAnimation(Motion.state(reduceMotion)) { replannedLine = nil }
        }
    }

    private func toggle(_ id: String) {
        withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
            if toggled.contains(id) {
                toggled.remove(id)
            } else {
                toggled.insert(id)
            }
        }
    }

    // MARK: - Data

    private func todayBlocks(dayKey: String) -> [Block] {
        blocks.filter { $0.day == dayKey }.sorted { lhs, rhs in
            let left = lhs.start ?? Date.distantFuture
            let right = rhs.start ?? Date.distantFuture
            return left == right ? lhs.id < rhs.id : left < right
        }
    }

    private var taskFooter: String? {
        if syncStates.first?.plannerTasksEnabled == true {
            // Keep the sheet reachable when only Shopping or Calls & emails has items.
            let count = PlannerTaskRules.openTodoCount(plannerTasks)
            switch count {
            case 0: return "Tasks"
            case 1: return "1 to-do"
            default: return "\(count) to-dos"
            }
        }
        return TimelineLayout.footerLine(smallTasks: openSmallTasks.count, stuck: 0)
    }

    private var openSmallTasks: [SmallTask] {
        smallTasks.filter { $0.state == SmallTask.stateOpen }.sorted { $0.title < $1.title }
    }

    /// A special date's line: the setting "banner.<day key>", or the night feed's special date
    /// for today, when there is one.
    private func bannerText(dayKey: String) -> String? {
        let key = "banner." + dayKey
        if let value = settings.first(where: { $0.key == key })?.value, !value.isEmpty { return value }
        // The engine already holds the decoded night feed; no JSON decode on every render.
        let night = model.engine?.night ?? .empty
        return TodayView.specialBanner(night: night, dayKey: dayKey)
    }

    /// The special date's title for a day, from the night feed.
    static func specialBanner(night: NightPayload, dayKey: String) -> String? {
        guard let title = night.specialDate(on: dayKey)?.title, !title.isEmpty else { return nil }
        return title
    }

    /// "Plan tomorrow" on Today from 18:00 (or always on the fixture server so tests can reach
    /// it). From 22:00 with the lock on, the lock shows the night screen itself.
    private func showsNightEntry(now: Date) -> Bool {
        let setting = settings.first(where: { $0.key == NightLockSwitch.settingKey })?.value
        let lockOn = NightLockSwitch.isOn(setting: setting, override: model.options.nightLock)
        return TodayView.showsNightEntry(now: now, lockOn: lockOn, fixture: model.options.fixtureServer)
    }

    private func summaryDay(_ now: Date) -> String { DayKey.key(for: now) }

    /// Blocks not ticked off that have not ended yet. Missed blocks (ended, not done) are left out,
    /// so "N blocks left" and "Free from" never contradict "That's today done".
    static func blocksAhead(_ today: [Block], now: Date) -> [Block] {
        today.filter { !$0.isFinished && ($0.end.map { $0 > now } ?? false) }
    }

    /// The line under "That's today done": no "opens from 18:00" once it is past 18:00 or
    /// tomorrow already has a plan.
    static func dayDoneDetail(now: Date, tomorrowPlanned: Bool) -> String {
        if tomorrowPlanned { return "Nothing left to start. Tomorrow is planned." }
        let hour = DayKey.calendar.component(.hour, from: now)
        if hour >= 18 || hour < 4 { return "Nothing left to start. Plan tomorrow below." }
        return "Nothing left to start. Tomorrow's plan opens from 18:00."
    }

    /// With the lock on the row still shows from 18:00, so tomorrow can be planned before 22:00.
    static func showsNightEntry(now: Date, lockOn: Bool, fixture: Bool) -> Bool {
        if fixture { return true }
        let hour = DayKey.calendar.component(.hour, from: now)
        return hour >= 18 || hour < 4
    }

    /// "Wednesday 2 December" for a day key.
    static func title(dayKey: String) -> String {
        guard let noon = DayKey.date(day: dayKey, hour: 12, minute: 0) else { return dayKey }
        return titleFormatter.string(from: noon)
    }

    private static let titleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = DayKey.timeZone
        formatter.dateFormat = "EEEE d MMMM"
        return formatter
    }()
}

/// The gear to Settings, with a crimson dot when the app's signature runs out soon.
struct GearButton: View {
    let warning: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            Image(systemName: "gearshape")
                .scaledFont(22, weight: .semibold)
                .foregroundStyle(palette.ink)
                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                .overlay(alignment: .topTrailing) {
                    if warning {
                        Circle()
                            .fill(Tokens.warning)
                            .frame(width: 10, height: 10)
                            .offset(x: -6, y: 6)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(warning ? "Settings, the app needs refreshing soon" : "Settings")
        .accessibilityIdentifier("gear")
    }
}
