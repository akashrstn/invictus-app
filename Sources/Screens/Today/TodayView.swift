import SwiftUI
import SwiftData

/// Today: one layout for the morning and the rest of the day. The date (with the You button), a
/// banner on a special date, the block on now as the one big card, the rest of the day as an
/// agenda he can swipe, drag and fill, "Due" for the next 3 days, and a quiet line that opens the
/// to-dos. The day is the one he has open (OpenDay), which can already be tomorrow.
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
    @Query private var dayRows: [DaySetting]
    @Query private var lockRows: [LockCache]

    @State private var showingYou = false
    /// The page You opens on: Special Days from a birthday's card.
    @State private var youStart: PlanRoute?
    @State private var changingDeadline: DeadlineDraft?
    @State private var showingSearch = false
    @Environment(\.lockBanner) private var lockBanner
    @State private var showingSmallTasks = false
    @State private var showingNight = false
    @State private var showingReview = false
    /// The routine block opened to its steps (N11).
    @State private var routineBlockId: String?
    /// Blocks tapped open or shut, against what is open by default.
    @State private var toggled: Set<String> = []
    /// Collapse all / Open all: what a block is by default before any single tap.
    @State private var openMode: OpenMode = .auto
    /// Also find a time for what waits behind the block he is on: he asked for it.
    @State private var replansWaiting = false
    @State private var showingEarlier = false
    @State private var justFinished: Set<String> = []
    /// "Moved 2 blocks" for a few seconds after he keeps the new times.
    @State private var replannedLine: String?
    /// The block whose other time he is choosing.
    @State private var rescheduleId: String?
    /// A block he ended late, with what comes after it in the way.
    @State private var ranOver: RanOver?
    /// The same, but ended on its Steps sheet: asked once that sheet has gone.
    @State private var ranOverAfterSteps: String?
    /// "Let me choose": the replan sheet opens once the question has gone.
    @State private var replanAfterRanOver = false
    /// The free slot he tapped.
    @State private var slot: Slot?
    @State private var sight = LeadSight()
    /// Set once he has swiped or dragged a block, so the hint goes.
    @AppStorage("today.moveHintSeen") private var moveHintSeen = false
    /// The day he answered the welcome back, with a start or with Not now.
    @AppStorage(TodayView.backAwayKey) private var backAwayDay = ""
    static let backAwayKey = "today.backAwayDay"
    /// "Free the rest of today": what he is asked about, and the day he freed (FreedDay).
    @State private var freeing: RestOfDay?
    @AppStorage(FreedDay.key) private var freedDay = ""
    @AppStorage(SentOn.key) private var sentOn = Data()
    @State private var pageTurn = 0

    struct RanOver: Identifiable {
        let id: String
        let title: String
        /// When it really began: its timer's start when that was away from its slot.
        let start: Date
    }

    struct Slot: Identifiable {
        let start: Date
        let end: Date
        var id: Date { start }
    }

    /// A fixed moment for snapshots; nil follows the clock.
    private let fixedNow: Date?

    init(now: Date? = nil) {
        self.fixedNow = now
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    private var stateById: [String: String] {
        Dictionary(blocks.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
    }

    /// The day on show: the clock's, or the one he opened early.
    private func openDay(_ now: Date) -> String {
        OpenDay.shown(setting: settings.first { $0.key == OpenDay.settingKey }?.value,
                      wake: dayRows.first { $0.day == DayKey.key(for: now) }?.wakeTime, now: now)
    }

    private var currentNow: Date { fixedNow ?? AppClock.now() }

    /// One of the sheets is up, with the undo messages under it. Not Plan tomorrow or You, which show them themselves.
    private var isCovered: Bool {
        let choosing = rescheduleId != nil || ranOver != nil || slot != nil || freeing != nil
        return choosing || showingSmallTasks || showingReview || routineBlockId != nil || changingDeadline != nil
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
        .sheet(isPresented: $showingYou, onDismiss: { youStart = nil }) {
            YouView(start: youStart, onClose: { showingYou = false })
                .environment(model)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $changingDeadline) { draft in
            DeadlineForm(draft: draft, rows: model.planner?.rows ?? PlannerRows())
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
        .sheet(isPresented: Binding(get: { routineBlockId != nil }, set: { if !$0 { routineBlockId = nil } }),
               onDismiss: stepsClosed) {
            routineSheet
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingReview) {
            reviewSheet
                .environment(model)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        // A block he ticks off while Today is open stays in view (with its undo) rather than
        // folding away at once; it folds the next time Today opens.
        .onChange(of: stateById) { old, new in statesChanged(from: old, to: new) }
        .fullScreenCover(isPresented: Binding(get: { rescheduleId != nil && picksDays }, set: { if !$0 { rescheduleId = nil } })) {
            whenPopup
                .presentationBackground(.clear)
        }
        // The pop-up fades in by itself, so the cover under it does not slide.
        .transaction(value: rescheduleId) { if picksDays { $0.disablesAnimations = true } }
        // A server that takes no day and time yet: the day's own times, or the first gap tomorrow.
        .sheet(isPresented: Binding(get: { rescheduleId != nil && !picksDays }, set: { if !$0 { rescheduleId = nil } })) {
            // Tall enough that "Move to" shows without a drag.
            rescheduleSheet
                .presentationDetents([.fraction(0.64), .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ranOver, onDismiss: ranOverClosed) { over in
            ranOverSheet(over)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $slot) { slot in
            FillSlotSheet(start: slot.start, end: slot.end, onClose: { self.slot = nil })
                .environment(model)
                .modelContainer(model.container)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $freeing) { rest in
            FreeRestSheet(rest: rest) { free($0, on: rest.day) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: model.focus.replanRequested, initial: true) { _, requested in
            guard requested else { return }
            model.focus.replanRequested = false
            openReplan()
        }
        .onChange(of: model.planTomorrowRequested, initial: true) { _, requested in
            guard requested else { return }
            model.planTomorrowRequested = false
            showingNight = true
        }
        .onChange(of: isCovered) { _, covered in model.undo.cover("today", covered) }
        .onDisappear { model.undo.cover("today", false) }
        .fullScreenCover(isPresented: $showingNight, onDismiss: stepsClosed) {
            // With tomorrow opened early it is still tomorrow he plans, not the day after it.
            NightView(openDay: min(openDay(currentNow), DayKey.key(for: currentNow)), onClose: { showingNight = false })
                .equatable()
                .environment(model)
                .modelContainer(model.container)
        }
    }

    private func page(now: Date) -> some View {
        let dayKey = openDay(now), clockDay = DayKey.key(for: now)
        // The old day still on show because it is before his wake time: nothing on it can change now.
        let isOver = dayKey < clockDay
        let today = todayBlocks(dayKey: dayKey)
        let summary = NowSummary.make(today, now: now, timer: model.focus.timer)
        let nextDay = OpenDay.following(dayKey, now: now)
        let nextPlanned = isPlanned(nextDay)
        let offersNewDay = OpenDay.canStartNew(shown: dayKey, now: now,
                                               anythingLeft: TodayView.anythingLeft(summary),
                                               nextIsPlanned: nextPlanned)
        let offersNight = TodayView.offersNight(dayKey: dayKey, clockDay: clockDay, nextPlanned: nextPlanned) && !isGettingFirstDay
        let nightFirst = showsNightEntry(now: now)
        let footer = taskFooter
        // The day he freed is calm until something that stayed is on.
        let freed = FreedDay(text: freedDay).flatMap { $0.day == dayKey && !summary.isCurrentLead ? $0 : nil }
        let back = freed != nil || offersNewDay || model.focus.timer != nil || backAwayDay == dayKey ? nil
            : WelcomeBack.make(model.engine?.restart, blocks: today, day: dayKey, now: now,
                               until: dayEnd(dayKey) ?? now)
        // What he missed shows at a new time. Not under the welcome back: he has just come back, and it asks
        // for one thing.
        let offers = back == nil && freed == nil && !isOver && (replansWaiting || !summary.missed.isEmpty)
        let planner = offers ? replanPlanner(at: now) : nil
        let entries = planner?.preview() ?? []
        let onNowBlock = summary.isCurrentLead ? today.first { $0.id == summary.featuredId } : nil
        // The ruler is always of the day by the clock, also while the old day still shows above it.
        let rulerDay = TodayView.rulerDay(shown: dayKey, clock: clockDay)
        let rulerBlocks = isOver ? todayBlocks(dayKey: rulerDay) : today
        let rulerSummary = isOver ? NowSummary.make(rulerBlocks, now: now, timer: model.focus.timer) : summary
        return ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                if showingSearch {
                    // N16: the search pull-down (Sources/Screens/Search/SearchPanel.swift).
                    SearchPanel(onClose: { withAnimation(Motion.state(reduceMotion)) { showingSearch = false } })
                        .transition(.opacity)
                }
                if let lockBanner {
                    // The lock's line for tonight (rows 4 and 5): part of the page, so it scrolls.
                    LockBanner(text: lockBanner.text, identifier: lockBanner.identifier)
                        .padding(.horizontal, -Tokens.Space.s4)
                }
                header(dayKey: dayKey, clockDay: clockDay, warning: model.signatureClock?.isWarning(now: now) ?? false,
                       offersNight: offersNight)
                status
                wishes(DayKey.dateKey(for: now))
                sentOnCard(clockDay)
                if let banner = bannerText(dayKey: dayKey) {
                    BannerCard(text: banner)
                }
                let newDay = NewDayCard(dayTitle: "\(TodayView.weekday(dayKey: nextDay)) Is \(nextPlanned ? "Planned" : "Next")") { startNewDay(nextDay) }
                if offersNewDay && freed == nil { newDay }
                TodayTimes(day: rulerDay, now: now, spans: rulerSpans(rulerBlocks),
                           left: TodayView.blocksAhead(rulerBlocks, now: now, summary: rulerSummary).count)
                if let freed {
                    let next = today.first { $0.id == summary.featuredId }
                    let returning = freed.canReturn(blocks, now: now)
                    RestCard(next: next.flatMap { block in block.start.map { (title: block.title, start: $0) } },
                             returning: returning.count) { bringBack(freed) }
                        .transition(.opacity)
                    let ideas = RestOfDay.ideas(model.engine?.night.chunks ?? [], blocks: blocks, day: dayKey)
                    if FeelLikeItList.isShown, !ideas.isEmpty, let free = FreeTime.now(today, now: now, until: dayEnd(dayKey) ?? now) {
                        FeelLikeItList(ideas: ideas, free: free) { enjoy($0) }
                            .transition(.opacity)
                    }
                    // Tomorrow can wait: under the rest, not above it.
                    if offersNewDay { newDay }
                } else if let back {
                    WelcomeBackCard(back: back, today: clockDay,
                                    onStart: { item in
                                        // A second tap before the card has gone would place it twice.
                                        guard backAwayDay != dayKey, let engine = model.engine else { return }
                                        backAwayDay = dayKey
                                        model.startTimer(blockId: engine.putNow(item, in: back, now: currentNow))
                                    },
                                    onElse: { slot = Slot(start: DayMoves.roundedUp(now.addingTimeInterval(60)), end: back.end) },
                                    onNotNow: { withAnimation(Motion.state(reduceMotion)) { backAwayDay = dayKey } })
                        .transition(.opacity)
                } else if !(offersNewDay && !TodayView.anythingLeft(summary)) {
                    // With tomorrow open already, the day after it is not "tomorrow".
                    lead(summary, blocks: today, now: now, tomorrowPlanned: nextPlanned && dayKey <= clockDay, offersNight: offersNight)
                }
                if syncStates.first?.plannerTasksEnabled == true { DayActionsSection(day: dayKey, tasks: plannerTasks) }
                // Only of the day by the clock: tomorrow opened early has no "rest of today".
                if back == nil, freed == nil, dayKey == clockDay,
                   let rest = RestOfDay.make(today, day: dayKey, now: now, summary: summary, routines: model.routines.payload,
                                               hobbies: RestOfDay.hobbies(plannerTasks)) {
                    FreeRestRow { freeing = rest }
                }
                if !isOver && freed == nil { OverflowRow(day: dayKey, now: now) }
                if nightFirst && offersNight {
                    NightEntryRow { showingNight = true }
                }
                if !today.isEmpty {
                    VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                        dayHeading(newTimes: entries.filter { $0.destination != .noRoom && $0.destination != .off }.count)
                        // The block on now is the big card above, so it is not in the list as well.
                        let onNow = summary.isCurrentLead ? summary.featuredId : nil
                        // Finished blocks already over fold into one line under the day, and so does what he
                        // took off it; Open all shows them.
                        let earlier = today.filter { isEarlier($0, now: now) }
                        let folded = !earlier.isEmpty && !showingEarlier && openMode != .open
                        let shown = TodayView.withNewTimes(folded ? today.filter { block in !earlier.contains { $0.id == block.id } } : today,
                                                           entries, day: dayKey)
                        if !shown.isEmpty {
                            if !moveHintSeen, shown.contains(where: { canMove($0) }) {
                                Text("Swipe a block right to reschedule it, or left to leave it for later. Hold it to drag it.")
                                    .scaledFont(Tokens.Text.sm)
                                    .foregroundStyle(palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityHidden(true)
                            }
                            timeline(shown, dayKey: dayKey, now: now, onNow: onNow, summary: summary, entries: entries)
                        }
                        if let planner, !entries.isEmpty {
                            NewTimesElsewhere(planner: planner, entries: entries) { entry in
                                newTime(entry, now: now)
                            }
                            if ReplanPlanner.canConfirm(entries) {
                                Button("Keep These Times") { keep(entries, planner: planner) }
                                    .buttonStyle(PillButtonStyle(primary: !summary.isCurrentLead))
                                    .padding(.top, Tokens.Space.s1)
                                    .accessibilityIdentifier("today.keepTimes")
                                    .accessibilityHint("Moves each missed block to its new time")
                            }
                        }
                        if !earlier.isEmpty {
                            EarlierRow(titles: earlier.filter { $0.state != Block.stateNotNeeded }.map(\.title),
                                       skipped: earlier.filter { $0.state == Block.stateNotNeeded }.count, open: !folded) {
                                withAnimation(Motion.state(reduceMotion)) { showingEarlier.toggle() }
                            }
                        }
                    }
                }
                let toSort = model.engine?.toSort.count ?? 0
                if toSort > 0 {
                    ReviewRow(count: toSort) { showingReview = true }
                }
                dueSection(clockDay)
                if !nightFirst && offersNight {
                    NightEntryRow { showingNight = true }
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
        // He frees the day from further down the page, and the card that says so is at the top: a new
        // page fades in there. (With a ScrollViewReader round this page the UI tests got stuck, cause not found.)
        .id(pageTurn)
        .refreshable {
            // Pulling down syncs and opens search, which stays open until its close button.
            withAnimation(Motion.state(reduceMotion)) { showingSearch = true }
            await model.refresh()
        }
        .statusBarPaper(palette.paper)
        .overlay(alignment: .top) {
            if let onNowBlock {
                NowPillOverlay(sight: sight, block: onNowBlock,
                               end: NowSummary.span(onNowBlock, timer: model.focus.timer, at: now)?.end, now: now)
            }
        }
    }

    /// A birthday, from midnight to midnight: one card each, until he swipes it off.
    @ViewBuilder
    private func wishes(_ date: String) -> some View {
        ForEach(model.planner?.rows.toWish(on: date) ?? []) { special in
            WishCard(special: special, onOpen: {
                youStart = .specialDays
                showingYou = true
            }, onDone: {
                Haptics.play(.done)
                withAnimation(Motion.state(reduceMotion)) { model.wish(special) }
            })
            .transition(.opacity)
        }
    }

    /// What a late start sent to later days, until he presses OK or those days have come and gone.
    @ViewBuilder
    private func sentOnCard(_ clockDay: String) -> some View {
        let blocks = SentOn.read(sentOn).filter { $0.day >= clockDay }
        if !blocks.isEmpty {
            SentOnCard(blocks: blocks, today: clockDay) {
                withAnimation(Motion.state(reduceMotion)) { sentOn = Data() }
            }
            .transition(.opacity)
        }
    }

    /// By the clock: opening tomorrow early makes nothing overdue.
    @ViewBuilder
    private func dueSection(_ clockDay: String) -> some View {
        if let planner = model.planner {
            let due = TimelineLayout.dueSoon(planner.rows.deadlines.values.compactMap(PlannerDue.init), today: clockDay)
            if !due.isEmpty {
                DueSection(deadlines: due, today: clockDay, onChange: { changingDeadline = DeadlineDraft($0.deadline) },
                           onDelete: { model.delete($0.deadline) }, onTick: { model.toggle($0.deadline) })
            }
        } else {
            let due = TimelineLayout.dueSoon(deadlines, today: clockDay)
            if !due.isEmpty {
                DueSection(deadlines: due, today: clockDay, onTick: { deadline in
                    model.engine?.perform(deadline.ticked ? .untickDeadline(deadline.key) : .tickDeadline(deadline.key))
                })
            }
        }
    }

    /// Something is over Today, so nothing on it needs to move.
    private var hidesLight: Bool {
        // The lower sheets leave the card in view, so its light goes on.
        showingYou || showingSmallTasks || showingNight || routineBlockId != nil || slot != nil
    }

    /// The day's blocks as the ruler shows them.
    private func rulerSpans(_ today: [Block]) -> [DayRuler.Span] {
        today.compactMap { block in
            guard block.state != Block.stateNotNeeded, let start = block.start, let end = block.end, end > start else { return nil }
            return DayRuler.Span(start: start, end: end, area: block.area)
        }
    }

    /// The Now card, or what stands in for it when nothing is on or next.
    @ViewBuilder
    private func lead(_ summary: NowSummary, blocks: [Block], now: Date, tomorrowPlanned: Bool, offersNight: Bool) -> some View {
        switch summary.lead {
        case .current(let id), .next(let id):
            if let block = blocks.first(where: { $0.id == id }) {
                let isCurrent = summary.lead == .current(id: id)
                SwipeCard(onRight: canMove(block) ? { rescheduleId = id } : nil,
                          onLeft: canRemove(block) ? { remove(id) } : nil, radius: NowCard.radius) {
                    NowCard(block: block, isCurrent: isCurrent, now: now,
                            timer: model.focus.timer?.blockId == block.id ? model.focus.timer : nil,
                            onPrimary: { model.startTimer(blockId: block.id) },
                            onDone: { blockActions().done(block.id) },
                            onSteps: model.routines.payload.hasSteps(block) ? { routineBlockId = block.id } : nil,
                            quiet: !isCurrent && !summary.missed.isEmpty)
                }
                .modifier(LitInSight(sight: sight, id: id, isCovered: hidesLight))
                .id(block.id)
                .transition(.opacity)
                .onScrollVisibilityChange(threshold: 0.12) { shown in sight.set(id, away: !shown) }
                .onDisappear { sight.set(id, away: false) }
            }
        case .dayDone:
            // Not "done" beside a list of what he missed.
            QuietCard(title: summary.missed.isEmpty ? "That's Today Done" : "Nothing Else Today",
                      detail: TodayView.dayDoneDetail(tomorrowPlanned: tomorrowPlanned, offersNight: offersNight),
                      identifier: "today.dayDone")
        case .noPlan where isGettingFirstDay:
            QuietCard(title: "Getting Your Day",
                      detail: model.engine?.isOffline == true ? "The server can't be reached yet." : "One moment.",
                      identifier: "today.first")
        case .noPlan:
            PlanningStub {
                let hour = now.addingTimeInterval(3600)
                slot = Slot(start: DayMoves.roundedUp(now.addingTimeInterval(60)), end: max(dayEnd(openDay(now)) ?? hour, hour))
            }
        }
    }

    /// Paired, and the first sync has not come back: an empty day would be a guess.
    private var isGettingFirstDay: Bool { model.engine.map { $0.lastSyncedAt == nil } ?? false }

    /// The quiet status line: a replan just made, then offline. A dropped change is said by the shell,
    /// above every screen.
    @ViewBuilder
    private var status: some View {
        if let replannedLine {
            StatusLine(text: replannedLine, symbol: "checkmark.circle", identifier: "today.replanned")
                .transition(.opacity)
        } else if let engine = model.engine, engine.isOffline {
            let waiting = engine.queue.pendingCount + model.capture.waiting
            StatusLine(text: waiting == 0 ? "Offline. Showing what the phone last had."
                       : "Offline. \(waiting == 1 ? "1 change waits" : "\(waiting) changes wait") to send.", // in a sentence
                       symbol: "wifi.slash", identifier: "today.status")
                .transition(.opacity)
        } else if model.engine?.syncFailed == true {
            StatusLine(text: "The server had a problem. Showing what the phone last had.",
                       symbol: "exclamationmark.triangle", identifier: "today.syncFailed", warning: true)
                .transition(.opacity)
        }
    }

    /// "Your day" and, beside it, how much each block shows. Compact opens only the block that is on
    /// or next, Detailed opens every block still to do.
    /// With what he missed on show at new times below, it says how many: quietly, but on the first screen.
    private func dayHeading(newTimes: Int) -> some View {
        HStack(alignment: .center, spacing: Tokens.Space.s3) {
            Text("Your Day")
                .scaledFont(Tokens.Text.md, weight: .medium)
                .foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
            if newTimes > 0 {
                Text(newTimes == 1 ? "1 New Time" : "\(newTimes) New Times")
                    .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("today.newTimes")
            }
            Spacer(minLength: 0)
            DetailSwitch(detailed: openMode == .open) { detailed in
                setOpenMode(detailed ? .open : .auto)
            }
        }
        .padding(.leading, Tokens.Space.s1)
    }

    enum DayDetail: Hashable { case compact, detailed }

    // MARK: - Pieces

    private func header(dayKey: String, clockDay: String, warning: Bool, offersNight: Bool) -> some View {
        HStack(alignment: .bottom, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(TodayView.title(dayKey: dayKey))
                    .scaledFont(15, weight: .medium, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("today.date")
                Text(TodayView.heading(dayKey: dayKey, clockDay: clockDay))
                    .scaledDisplay(Tokens.Text.xxxl, digits: false)
                    .foregroundStyle(palette.ink)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.today")
            }
            // The date is context, not the task: it stops growing at the largest standard
            // size so the Now card stays on the first screen at accessibility sizes.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if offersNight {
                    HeaderButton(symbol: "moon.stars", label: "Plan the Next Day", id: "today.moon") { showingNight = true }
                }
                YouButton(warning: warning) { showingYou = true }
            }
            .padding(.horizontal, Tokens.Space.s1)
            .card(Tokens.Radius.pill, fill: palette.paper3)
        }
    }

    private func timeline(_ today: [Block], dayKey: String, now: Date, onNow: String?, summary: NowSummary,
                          entries: [ReplanPlanner.Entry]) -> some View {
        // Read here, not inside the row closure, so Today redraws when the routines object lands
        // after the blocks (the Steps button on a meal or study block depends on it).
        let stepsPayload = model.routines.payload
        let items = today.compactMap { block -> TimelineLayout.Item? in
            guard let start = block.start, let end = block.end else { return nil }
            return TimelineLayout.Item(id: block.id, start: start, end: end, finished: block.isFinished)
        }
        let (current, firstOpen) = TimelineLayout.marks(items, onNow: onNow, now: now)
        let timed = today.filter { block in items.contains { $0.id == block.id } }
        // Tomorrow opened tonight: the night before its first block is not free time to fill.
        let early = dayKey > DayKey.key(for: now)
        let freeFrom = early ? DayTimes(rows: dayRows, settings: settings).wakeDate(dayKey) ?? timed.first?.start : nil
        return AgendaList(blocks: timed, now: now, hiddenId: onNow, freeFrom: freeFrom,
                          freeUntil: dayEnd(dayKey), timerEnd: model.focus.timer?.end(at: now), moves: moves(dayKey: dayKey)) { block in
            let role: BlockCard.Role = block.id == current ? .current : (block.id == firstOpen ? .firstOpen : .plain)
            let open = TodayView.isOpen(role: role, finished: block.isFinished, mode: openMode,
                                        tapped: toggled.contains(block.id), featured: block.id == summary.featuredId)
            BlockCard(block: block, height: 0, role: role, expanded: open,
                      now: now, startIsPrimary: current == nil, hasSteps: stepsPayload.hasSteps(block),
                      summary: summary, was: entries.first { $0.id == block.id }?.item.start,
                      actions: blockActions(),
                      onToggle: { toggle(block.id) })
        }
    }

    /// The steps sheet for the opened block (a routine, a task, or any block with steps); Done and
    /// Not done go through the block's own tick, so the timeline and the sheet agree.
    @ViewBuilder
    private var routineSheet: some View {
        if let id = routineBlockId, let block = blocks.first(where: { $0.id == id }) {
            // The block's own Done and Not done, so a meal's "Eat it" step marks it eaten too.
            let actions = blockActions()
            RoutineSheet(block: block, routines: model.routines,
                         onDone: { Haptics.play(.done); actions.done($0) }, onUndo: { actions.undo($0) },
                         onClose: { routineBlockId = nil })
        }
    }

    /// The block buttons, through BlockActions on the engine's queue.
    private func blockActions() -> BlockCardActions {
        guard model.engine != nil else { return BlockCardActions() }
        return BlockCardActions(
            // Whoever is pressed plays Done's haptic, each at its own moment.
            // Start and Open timer both open the focus timer (Start also marks the block started).
            start: { id in model.startTimer(blockId: id) },
            done: { id in
                withAnimation(Motion.state(reduceMotion)) { model.finishBlock(id) }
            },
            undo: { id in
                Haptics.play(.undo)
                withAnimation(Motion.state(reduceMotion)) { model.reopenBlock(id) }
            },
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
        withAnimation(Motion.state(reduceMotion)) {
            openMode = mode
            toggled = []
        }
    }

    // MARK: - Replan

    /// The server takes any day and time for a block sent on.
    private var picksDays: Bool { model.engine?.can.contains("missed_day") ?? false }

    private func replanPlanner(at now: Date) -> ReplanPlanner {
        let day = openDay(now)
        let routines = model.routines.payload
        return ReplanPlanner.forDay(blocks, day: day, now: now, bedtime: dayEnd(day), timer: model.focus.timer,
                                    withWaiting: replansWaiting, isRoutine: { NightPlan.isRoutine($0, routines) },
                                    picksDays: picksDays, other: { otherDay($0, now: now) })
    }

    /// Another day as the planner needs it: when he is up, the blocks it has, and the events that are not
    /// blocks on it yet.
    private func otherDay(_ day: String, now: Date) -> ReplanPlanner.Day {
        let times = DayTimes(rows: dayRows, settings: settings)
        let hours = NightPlan.window(day: day, wake: times.wake(day), sleep: times.sleep(day), now: now)
        var busy = QuickWhen.taken(blocks, day: day, timer: model.focus.timer, now: now)
        for event in model.planner?.rows.events(on: day) ?? [] {
            guard let from = event.startTime, let start = NightPlan.moment(from, day: day) else { continue }
            let end = event.endTime.flatMap { NightPlan.moment($0, day: day) } ?? start
            busy.append((start: start, end: end > start ? end : start.addingTimeInterval(3600)))
        }
        return ReplanPlanner.Day(hours: (start: hours.start, end: hours.end), busy: busy)
    }

    /// The day's blocks with the missed ones at their new times, in time order. One that goes to another day,
    /// or has no time yet, is under the list instead.
    static func withNewTimes(_ blocks: [Block], _ entries: [ReplanPlanner.Entry], day: String) -> [Block] {
        guard !entries.isEmpty else { return blocks }
        let kept = blocks.filter { block in !entries.contains { $0.id == block.id } }
        let moved = entries.compactMap { entry -> Block? in
            guard case let .slot(start, end) = entry.destination, DayKey.key(for: start) == day,
                  let block = blocks.first(where: { $0.id == entry.id }) else { return nil }
            return block.at(start, end, day: day)
        }
        return (kept + moved).sorted { ($0.start ?? .distantFuture, $0.id) < ($1.start ?? .distantFuture, $1.id) }
    }

    private static func atNewTime(_ block: Block, _ entry: ReplanPlanner.Entry) -> Block {
        guard case let .slot(start, end) = entry.destination else { return block }
        return block.at(start, end, day: DayKey.key(for: start))
    }

    /// A block whose new time is on another day, or that has none yet: the same card, with the same swipes.
    @ViewBuilder
    private func newTime(_ entry: ReplanPlanner.Entry, now: Date) -> some View {
        if let block = blocks.first(where: { $0.id == entry.id }) {
            let id = entry.id
            let shown = TodayView.atNewTime(block, entry)
            SwipeCard(onRight: canMove(block) ? { rescheduleId = id } : nil, onLeft: canRemove(block) ? { remove(id) } : nil) {
                BlockCard(block: shown, height: 0, role: .plain, expanded: toggled.contains(id), now: now,
                          hasSteps: model.routines.payload.hasSteps(block), was: entry.item.start,
                          actions: blockActions(), onToggle: { toggle(id) })
            }
        }
    }

    /// He asked to replan, from the timer or after a block ran over: what waits gets a new time too.
    private func openReplan() {
        withAnimation(Motion.state(reduceMotion)) { replansWaiting = true }
        guard replanPlanner(at: currentNow).preview().isEmpty else { return }
        replansWaiting = false
        model.undo.show("Nothing was missed. Swipe a block right to move it.", isInfo: true)
    }

    /// Every missed block to the time it shows. The phone moves them at once; if the server refuses one, the
    /// queue puts it back and says so.
    private func keep(_ offered: [ReplanPlanner.Entry], planner: ReplanPlanner) {
        // Read fresh: a second tap can come before the page is drawn again.
        let entries = ReplanPlanner.standing(offered, in: (try? model.container.mainContext.fetch(FetchDescriptor<Block>())) ?? blocks)
        guard ReplanPlanner.canConfirm(entries) else { return }
        // A time that has gone since the page was drawn: the page draws itself again within the minute.
        let minute = Date(timeIntervalSinceReferenceDate: (currentNow.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        let isLate = entries.contains { if case let .slot(start, _) = $0.destination { return start < minute } else { return false } }
        guard !isLate, let engine = model.engine else { return Haptics.play(.error) }
        Haptics.play(.drop)
        withAnimation(Motion.settle(reduceMotion)) {
            for draft in planner.drafts(entries) { _ = engine.enqueueOnly(draft) }
            replansWaiting = false
            replannedLine = ReplanPlanner.doneLine(entries)
        }
        Task { await engine.syncNow() }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            withAnimation(Motion.state(reduceMotion)) { replannedLine = nil }
        }
    }

    private func toggle(_ id: String) {
        withAnimation(Motion.state(reduceMotion)) {
            if toggled.contains(id) {
                toggled.remove(id)
            } else {
                toggled.insert(id)
            }
        }
    }

    /// When his day ends: the sleep time, or 23:00.
    private func dayEnd(_ day: String) -> Date? {
        DayTimes(rows: dayRows, settings: settings).sleepDate(day) ?? DayKey.date(day: day, hour: 23, minute: 0)
    }

    private var reviewSheet: some View {
        ScrollView {
            ReviewInboxSection(needs: model.engine?.toSort ?? [], done: model.engine?.sortedAlone ?? [])
                .padding(Tokens.Space.s4)
                .padding(.top, Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    // MARK: - Moving blocks

    /// Planned, not fixed, and on a day that is not over by the clock (the server moves nothing there).
    private func canMove(_ block: Block) -> Bool {
        block.state == Block.statePlanned && block.kind != "fixed" && block.day >= DayKey.key(for: currentNow)
    }
    private func canRemove(_ block: Block) -> Bool { !block.isFinished && block.kind != "fixed" }

    private func moves(dayKey: String) -> AgendaMoves {
        AgendaMoves(
            canMove: { canMove($0) },
            canRemove: { canRemove($0) },
            landing: { block, near in landing(block, near: near) },
            move: { block, start in move(block, to: start) },
            reschedule: { rescheduleId = $0.id },
            remove: { remove($0.id) },
            fill: { slot = Slot(start: $0, end: $1) },
            noRoom: { block in
                Haptics.play(.error)
                model.undo.show("There's no free time for \(block.title) that day.", isInfo: true)
            }
        )
    }

    /// Where a block lands near a moment on its own day, clear of everything else and not in the past.
    private func landing(_ block: Block, near: Date) -> Date? {
        guard let start = block.start, let end = block.end else { return nil }
        let now = currentNow
        return DayMoves.landing(near: near, length: end.timeIntervalSince(start),
                                busy: QuickWhen.busy(blocks, day: block.day, except: block.id, timer: model.focus.timer, now: now),
                                earliest: QuickWhen.earliest(on: block.day, now: now),
                                latest: QuickWhen.end(of: block.day, after: now))
    }

    private func move(_ shown: Block, to start: Date) {
        // A missed block is on show at the time offered to it; its own is what changes.
        let block = blocks.first { $0.id == shown.id } ?? shown
        guard let engine = model.engine, let from = block.start, let end = block.end, start != from else { return }
        let length = end.timeIntervalSince(from)
        let id = block.id, title = block.title
        moveHintSeen = true
        // The spring a dragged card lands on, so it and the rows around it move as one.
        withAnimation(Motion.settle(reduceMotion)) {
            engine.perform(.moveBlock(id, start: start, end: start.addingTimeInterval(length)))
        }
        // Its old time may have gone by now; the server takes no block into the past.
        let undo: (() -> Void)? = from > currentNow ? {
            guard AppClock.now() < from else { return }
            engine.perform(.moveBlock(id, start: from, end: end))
        } : nil
        model.undo.show("\(title) moved to \(TimelineLayout.clock(start)).", about: id, undo: undo)
    }

    private func moveToTomorrow(_ block: Block) {
        guard let engine = model.engine else { return }
        moveHintSeen = true
        let id = block.id, title = block.title
        let newId = UUID().uuidString.lowercased()
        let shown = openingTomorrow(for: block)
        let queued: String? = withAnimation(Motion.state(reduceMotion)) {
            try? engine.queue.enqueue(.missedTomorrow(id, newBlockId: newId, shown: shown)).id
        }
        guard let sent = queued else { return }
        Task { await engine.syncNow() }
        model.undo.show("\(title) moved to tomorrow.", about: id) {
            engine.perform(.undoMissedTomorrow(sent, blockId: id, newBlockId: newId))
        }
    }

    /// Its place tomorrow shows at once, also with no signal, so that time does not look free.
    private func openingTomorrow(for block: Block) -> DayMoves.Span? {
        let day = DayKey.key(block.day, addingDays: 1)
        let all = (try? model.container.mainContext.fetch(FetchDescriptor<Block>())) ?? blocks
        let held = all.filter { $0.day == day && $0.state != Block.stateNotNeeded }
        var busy = held.compactMap { other -> DayMoves.Span? in
            guard let start = other.start, let end = other.end else { return nil }
            return (start: start, end: end)
        }
        if let timer = model.focus.timer { busy.append(timer.span(at: AppClock.now())) }
        return NightPlan.opening(for: block, on: day, held: held, busy: busy, routines: model.routines.payload,
                                 times: DayTimes(rows: dayRows, settings: settings), now: AppClock.now())
    }

    /// By id, looked up fresh: it runs after the card has slid away, and a sync may have dropped the
    /// block by then.
    private func remove(_ id: String) {
        guard (try? model.container.mainContext.fetch(FetchDescriptor<Block>()))?.contains(where: { $0.id == id }) == true
        else { return }
        moveHintSeen = true
        withAnimation(Motion.state(reduceMotion)) { model.removeBlock(id) }
    }

    /// A routine that is there again tomorrow by itself.
    private func isDailyRoutine(_ block: Block) -> Bool {
        guard block.linkType == "routine" else { return false }
        return model.routines.payload.routine(named: block.link, title: block.title)?.isDaily ?? false
    }

    private func tomorrowAction(_ block: Block) -> (() -> Void)? {
        if isDailyRoutine(block) { return nil }
        return {
            Haptics.play(.drop)
            moveToTomorrow(block)
            rescheduleId = nil
        }
    }

    /// A day and a time for one block, over Today.
    @ViewBuilder
    private var whenPopup: some View {
        let planner = replanPlanner(at: currentNow)
        if let id = rescheduleId, let block = blocks.first(where: { $0.id == id }), let item = planner.items.first(where: { $0.id == id }) {
            WhenPopup(item: item, planner: planner, onSet: { start in
                rescheduleId = nil
                Haptics.play(.drop)
                if DayKey.key(for: start) == block.day { move(block, to: start) } else { send(block, to: start) }
            }, onCancel: { rescheduleId = nil })
        }
    }

    /// Onto another day at a time he picked.
    private func send(_ block: Block, to start: Date) {
        guard let engine = model.engine else { return }
        moveHintSeen = true
        let id = block.id, title = block.title, newId = UUID().uuidString.lowercased()
        let shown: DayMoves.Span = (start: start, end: start.addingTimeInterval(TimeInterval(block.minutes * 60)))
        let queued: String? = withAnimation(Motion.state(reduceMotion)) {
            try? engine.queue.enqueue(.missedTomorrow(id, newBlockId: newId, shown: shown, exact: true)).id
        }
        guard let sent = queued else { return }
        Task { await engine.syncNow() }
        let day = PlannerWords.near(DayKey.key(for: start), today: block.day)
        model.undo.show("\(title) moved to \(day == "Tomorrow" ? "tomorrow" : day), \(TimelineLayout.clock(start)).", about: id) {
            engine.perform(.undoMissedTomorrow(sent, blockId: id, newBlockId: newId))
        }
    }

    @ViewBuilder
    private var rescheduleSheet: some View {
        if let id = rescheduleId, let block = blocks.first(where: { $0.id == id }), let start = block.start, let end = block.end {
            // By the minute, so "next" is never a time that has just gone.
            TimelineView(.everyMinute) { context in
                let now = fixedNow ?? AppClock.shifted(context.date)
                // Later than it is now, so "next" always moves it.
                let from = max(QuickWhen.earliest(on: block.day, now: now), start.addingTimeInterval(DayMoves.step))
                let next = DayMoves.nextFree(length: end.timeIntervalSince(start), from: from,
                                             busy: QuickWhen.busy(blocks, day: block.day, except: id, timer: model.focus.timer, now: now),
                                             latest: QuickWhen.end(of: block.day, after: now))
                RescheduleSheet(title: block.title, minutes: Int(end.timeIntervalSince(start) / 60), start: start, nextFree: next,
                                landing: { landing(block, near: $0) },
                                onMove: { Haptics.play(.drop); move(block, to: $0); rescheduleId = nil },
                                onTomorrow: tomorrowAction(block))
            }
        }
    }

    // MARK: - The rest of the day free

    private func free(_ ids: [String], on day: String) {
        freeing = nil
        withAnimation(Motion.screen(reduceMotion)) {
            // First, so a block he was on does not ask what to do with the ones after it.
            let before = FreedDay(text: freedDay).flatMap { $0.day == day ? $0.ids : nil } ?? []
            freedDay = FreedDay(day: day, ids: before.filter { !ids.contains($0) } + ids).text
            pageTurn += 1
            model.freeBlocks(ids)
        }
    }

    /// Something he enjoys, put on now and started: he picks no time.
    private func enjoy(_ idea: NightChunk) {
        let now = currentNow
        let day = openDay(now)
        guard let free = FreeTime.now(todayBlocks(dayKey: day), now: now, until: dayEnd(day) ?? now) else {
            Haptics.play(.error)
            return
        }
        withAnimation(Motion.screen(reduceMotion)) {
            pageTurn += 1
            model.startTimer(blockId: model.place(chunk: idea, start: free.start, minutes: free.minutes(for: idea)))
        }
    }

    private func bringBack(_ freed: FreedDay) {
        let ids = freed.canReturn(blocks, now: currentNow).map(\.id)
        Haptics.play(.undo)
        withAnimation(Motion.screen(reduceMotion)) {
            freedDay = ""
            model.returnBlocks(ids)
        }
    }

    // MARK: - A block that ran over

    private func statesChanged(from old: [String: String], to new: [String: String]) {
        for (id, state) in new where state == Block.stateDone || state == Block.stateNotNeeded {
            guard let before = old[id], before != state else { continue }
            if state == Block.stateDone, before != Block.stateNotNeeded { justFinished.insert(id) }
            // Only a block he ended here: a tick from the laptop arrives long after the moment.
            let here = model.engine?.queue.takeEndedHere(id) ?? false
            if here, before == Block.stateStarted { askIfRanOver(id) }
        }
    }

    /// He ended a started block: if it ran into what comes next, ask what to do with the rest.
    private func askIfRanOver(_ id: String) {
        // He freed the day: nothing more to ask.
        if FreedDay(text: freedDay)?.day == openDay(currentNow) { return }
        // One sheet at a time.
        if routineBlockId != nil || showingNight {
            ranOverAfterSteps = id
            return
        }
        let now = currentNow
        guard let ended = blocks.first(where: { $0.id == id }), ended.isFinished,
              let start = ended.start, let end = ended.end,
              let ran = NowSummary.span(ended, timer: model.endedTimer, at: now), ended.day == openDay(now) else { return }
        let items = pushItems(day: ended.day)
        guard DayPush.shouldAsk(items, planned: (start: start, end: end), ran: ran, now: now) else { return }
        ranOver = RanOver(id: id, title: ended.title, start: DayPush.began(items, planned: (start: start, end: end), ran: ran))
    }

    private func stepsClosed() {
        guard let id = ranOverAfterSteps else { return }
        ranOverAfterSteps = nil
        askIfRanOver(id)
    }

    private func ranOverClosed() {
        guard replanAfterRanOver else { return }
        replanAfterRanOver = false
        openReplan()
    }

    private func pushItems(day: String) -> [DayPush.Item] {
        var items = todayBlocks(dayKey: day).compactMap { block -> DayPush.Item? in
            guard !block.isFinished, let from = block.start, let to = block.end else { return nil }
            return DayPush.Item(id: block.id, title: block.title, start: from, end: to, movable: canMove(block))
        }
        // A timer on another block: nothing is pushed onto the time it uses.
        if let timer = model.focus.timer {
            items.append(DayPush.Item(id: timer.id, title: timer.title, start: timer.startedAt, end: timer.end(at: currentNow), movable: false))
        }
        return items
    }

    /// The push after a block that ended, as it comes out at `now`.
    private func dayPush(after over: RanOver, reach: DayPush.Reach, now: Date) -> DayPush {
        guard let ended = blocks.first(where: { $0.id == over.id }) else {
            return DayPush(minutes: 0, moves: [], unplaced: [])
        }
        return DayPush.make(pushItems(day: ended.day), endedStart: over.start, now: QuickWhen.earliest(on: ended.day, now: now),
                            latest: QuickWhen.end(of: ended.day, after: now), reach: reach)
    }

    /// The sheet follows the clock while it is open.
    private func ranOverSheet(_ over: RanOver) -> some View {
        let ended = model.undo.toast(about: over.id).flatMap { $0.canUndo ? $0 : nil }
        return TimelineView(.everyMinute) { context in
            let now = fixedNow ?? AppClock.shifted(context.date)
            RanOverSheet(title: over.title,
                         everything: dayPush(after: over, reach: .everything, now: now),
                         overlaps: dayPush(after: over, reach: .overlapsOnly, now: now),
                         onPush: { push(after: over, reach: $0) },
                         onChoose: {
                             replanAfterRanOver = true
                             ranOver = nil
                         },
                         onLeave: { ranOver = nil },
                         endedLine: ended?.line,
                         onUndo: {
                             guard let ended else { return }
                             Haptics.play(.undo)
                             ranOver = nil
                             model.undo.undo(ended.id)
                         })
        }
    }

    private func push(after over: RanOver, reach: DayPush.Reach) {
        let push = dayPush(after: over, reach: reach, now: currentNow)
        // It no longer fits: the sheet stays, and shows so within the minute.
        guard let engine = model.engine, !push.moves.isEmpty, push.unplaced.isEmpty else {
            Haptics.play(.error)
            return
        }
        withAnimation(Motion.state(reduceMotion)) {
            for move in push.sendOrder { _ = engine.enqueueOnly(.moveBlock(move.id, start: move.start, end: move.end)) }
        }
        Haptics.play(.drop)
        Task { await engine.syncNow() }
        // A Done by mistake can still be taken back after the push.
        model.undo.show(push.moves.count == 1 ? "1 Block Moved" : "\(push.moves.count) Blocks Moved", keeping: over.id)
        ranOver = nil
    }

    private func startNewDay(_ day: String) {
        let before = openDay(currentNow)
        Haptics.play(.start)
        withAnimation(Motion.screen(reduceMotion)) {
            model.engine?.perform(.setSetting(key: OpenDay.settingKey, value: day))
            justFinished = []
            toggled = []
            showingEarlier = false
        }
        // The server takes the clock's own day back, but no earlier one.
        guard before >= DayKey.key(for: currentNow) else { return }
        model.undo.show("\(TodayView.weekday(dayKey: day)) Is Open") {
            model.engine?.perform(.setSetting(key: OpenDay.settingKey, value: before))
        }
    }

    /// By the same rule as the alerts.
    private func isPlanned(_ day: String) -> Bool {
        guard let engine = model.engine else { return false }
        return PlanKnowledge(night: engine.night, lock: lockRows.first, queued: engine.queue.plannedDays).isPlanned(day)
    }

    /// Plan tomorrow is there all day, also once tomorrow is planned, as he may still change it. Not with
    /// tomorrow opened early (the one after waits), nor where Start new day already opens a planned day
    /// before his wake time.
    static func offersNight(dayKey: String, clockDay: String, nextPlanned: Bool) -> Bool {
        dayKey == clockDay || (dayKey < clockDay && !nextPlanned)
    }

    /// Folded under Earlier: over and finished, or taken off the day.
    private func isEarlier(_ block: Block, now: Date) -> Bool {
        if block.state == Block.stateNotNeeded { return true }
        guard block.isFinished, !justFinished.contains(block.id), let end = block.end else { return false }
        return end <= now
    }

    /// Something is on or still to start.
    static func anythingLeft(_ summary: NowSummary) -> Bool { summary.featuredId != nil }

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
            case 1: return "1 To-Do"
            default: return "\(count) To-Dos"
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
        // A birthday has its own card, and stays gone once he has swiped it off.
        if [DayKey.key(for: currentNow), DayKey.dateKey(for: currentNow)].contains(dayKey), model.planner?.rows.events(on: dayKey).contains(where: \.isSpecial) == true { return nil }
        // The engine already holds the decoded night feed; no JSON decode on every render.
        let night = model.engine?.night ?? .empty
        return TodayView.specialBanner(night: night, dayKey: dayKey)
    }

    /// The special date's title for a day, from the night feed.
    static func specialBanner(night: NightPayload, dayKey: String) -> String? {
        guard let title = night.specialDate(on: dayKey)?.title, !title.isEmpty else { return nil }
        return title
    }

    /// "Plan tomorrow" is always there: above the day from 18:00 (and on the fixture server, so
    /// tests find it in one place), below it before that.
    private func showsNightEntry(now: Date) -> Bool {
        TodayView.showsNightEntry(now: now, fixture: model.options.fixtureServer)
    }

    /// Blocks not ticked off that have not ended yet, and with `summary` the one he is still on past its
    /// end and those waiting behind it. Missed blocks (ended, not done) are left out, so "N left" never
    /// contradicts "That's today done".
    static func blocksAhead(_ today: [Block], now: Date, summary: NowSummary? = nil) -> [Block] {
        var still = Set(summary?.waiting ?? [])
        if let summary, summary.isCurrentLead, let id = summary.featuredId { still.insert(id) }
        return today.filter { block in
            if block.isFinished { return false }
            return still.contains(block.id) || (block.end.map { $0 > now } ?? false)
        }
    }

    /// "Today" is the day by the clock only: tomorrow opened early, and yesterday before his wake time,
    /// go by their names.
    static func heading(dayKey: String, clockDay: String) -> String {
        dayKey == clockDay ? "Today" : weekday(dayKey: dayKey)
    }

    /// The day the ruler shows: before his wake time the old day is still on show, but it is the
    /// clock's day he gets up into. Its times and its blocks go together.
    static func rulerDay(shown: String, clock: String) -> String { max(shown, clock) }

    /// The line under "That's today done". `offersNight`: the Plan tomorrow row is on the page.
    static func dayDoneDetail(tomorrowPlanned: Bool, offersNight: Bool) -> String {
        if tomorrowPlanned { return "Nothing left to start. Tomorrow is planned." }
        return offersNight ? "Nothing left to start. Plan tomorrow below." : "Nothing left to start."
    }

    /// Whether "Plan tomorrow" sits above the day.
    static func showsNightEntry(now: Date, fixture: Bool) -> Bool {
        if fixture { return true }
        let hour = DayKey.calendar.component(.hour, from: now)
        return hour >= 18 || hour < 4
    }

    /// "Wednesday 2 December" for a day key.
    static func title(dayKey: String) -> String {
        guard let noon = DayKey.date(day: dayKey, hour: 12, minute: 0) else { return dayKey }
        return titleFormatter.string(from: noon)
    }

    /// "Thursday" for a day key.
    static func weekday(dayKey: String) -> String {
        String(title(dayKey: dayKey).prefix { $0 != " " })
    }

    private static let titleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = DayKey.timeZone
        formatter.dateFormat = "EEEE d MMMM"
        return formatter
    }()
}

/// One round icon in the header's pill.
struct HeaderButton: View {
    let symbol: String
    let label: String
    let id: String
    var dot = false
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .scaledFont(18, weight: .medium)
                // The pill keeps its size, so the symbol stops growing before it fills it.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Tokens.Palette.for(scheme).ink)
                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                .overlay(alignment: .topTrailing) {
                    if dot {
                        Circle()
                            .fill(Tokens.missedLine(scheme))
                            .frame(width: 8, height: 8)
                            .offset(x: -8, y: 9)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// The button to You (goals and Settings), with a red dot when the app's signature runs out soon.
struct YouButton: View {
    let warning: Bool
    let action: () -> Void

    var body: some View {
        HeaderButton(symbol: "person", label: warning ? "You, the app needs refreshing soon" : "You", id: "you", // spoken
                     dot: warning, action: action)
    }
}

/// Whether the big card has scrolled off the top. Kept apart from the page, so passing it redraws only
/// the pill and not the whole day in the middle of a scroll.
@MainActor
@Observable
final class LeadSight {
    private(set) var awayId: String?

    /// By block: the card that leaves must not speak for the one that takes its place.
    func set(_ id: String, away: Bool) {
        if away {
            if awayId != id { awayId = id }
        } else if awayId == id {
            awayId = nil
        }
    }
}

/// The card's light rests while nobody can see it.
private struct LitInSight: ViewModifier {
    let sight: LeadSight
    let id: String
    let isCovered: Bool
    @Environment(\.isFrontScreen) private var isFront

    func body(content: Content) -> some View {
        content.environment(\.isFrontScreen, isFront && !isCovered && sight.awayId != id)
    }
}

/// The small pill that keeps what is on now in sight once its card is away, on a fade of the page.
private struct NowPillOverlay: View {
    let sight: LeadSight
    let block: Block
    let end: Date?
    let now: Date
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let paper = Tokens.Palette.for(scheme).paper
        let shown = sight.awayId == block.id
        ZStack(alignment: .top) {
            if shown {
                LinearGradient(stops: [.init(color: paper, location: 0), .init(color: paper.opacity(0.86), location: 0.55),
                                       .init(color: paper.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 72)
                    .transition(.opacity)
                NowPill(block: block, end: end, now: now)
                    .padding(.top, Tokens.Space.s1)
                    .transition(reduceMotion ? .opacity : .offset(y: -16).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(Motion.settle(reduceMotion), value: shown)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What is on now, small, once its card has scrolled away: its colour, its name and the time left.
struct NowPill: View {
    let block: Block
    /// When it ends: its timer's end while one runs on it.
    let end: Date?
    let now: Date
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s2) {
            Circle()
                .fill(block.area == .neutral ? palette.muted : block.area.fill(palette))
                .frame(width: 8, height: 8)
            Text(block.title)
                .lineLimit(1)
                .foregroundStyle(palette.ink)
            if let end {
                Text(end > now ? TimelineLayout.durationText(minutes: Int((end.timeIntervalSince(now) / 60).rounded(.up))) + " Left" : "Over")
                    .foregroundStyle(palette.muted)
                    .fixedSize()
            }
        }
        .scaledFont(Tokens.Text.sm, weight: .medium, relativeTo: .subheadline, digits: true)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(height: 40)
        .frame(maxWidth: 300)
        .fixedSize(horizontal: true, vertical: false)
        // Paper, not glass: over a green block the glass turned bright cyan.
        .card(Tokens.Radius.pill, fill: palette.paper2)
        .shadow(color: .black.opacity(0.12), radius: 12, x: 0, y: 4)
    }
}
