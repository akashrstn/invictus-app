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
    @Query private var settings: [Setting]
    @Query private var syncStates: [SyncState]

    @State private var showingSettings = false
    @State private var showingSearch = false
    @State private var showingSmallTasks = false
    @State private var showingNight = false
    /// Blocks tapped open or shut, against what is open by default.
    @State private var toggled: Set<String> = []
    /// Collapse all / Open all: what a block is by default before any single tap.
    @State private var openMode: OpenMode = .auto

    /// A fixed moment for snapshots; nil follows the clock.
    private let fixedNow: Date?

    init(now: Date? = nil) {
        self.fixedNow = now
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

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
        .fullScreenCover(isPresented: $showingNight) {
            NightView(onClose: { showingNight = false })
                .environment(model)
                .modelContainer(model.container)
        }
    }

    private func page(now: Date) -> some View {
        let dayKey = DayKey.key(for: now)
        let today = todayBlocks(dayKey: dayKey)
        let due = TimelineLayout.dueSoon(deadlines, today: dayKey)
        let footer = TimelineLayout.footerLine(smallTasks: openSmallTasks.count, stuck: 0)
        return ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                if showingSearch {
                    SearchStub()
                }
                header(dayKey: dayKey, warning: model.signatureClock?.isWarning(now: now) ?? false)
                if let banner = bannerText(dayKey: dayKey) {
                    BannerCard(text: banner)
                }
                if showsNightEntry(now: now) {
                    NightEntryRow { showingNight = true }
                }
                if today.isEmpty {
                    PlanningStub()
                } else {
                    openButtons
                    timeline(today, dayKey: dayKey, now: now)
                }
                if !due.isEmpty {
                    DueSection(deadlines: due, today: dayKey) { deadline in
                        model.engine?.perform(deadline.ticked ? .untickDeadline(deadline.key) : .tickDeadline(deadline.key))
                    }
                }
                if let footer {
                    Button { showingSmallTasks = true } label: {
                        Text(footer)
                            .font(.system(size: Tokens.Text.sm))
                            .foregroundStyle(palette.muted)
                            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today.footer")
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
            // Room for the floating tab bar and the +.
            .padding(.bottom, 160)
        }
        .refreshable {
            showingSearch = true
            await model.refresh()
        }
    }

    // MARK: - Pieces

    private func header(dayKey: String, warning: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s3) {
            Text(TodayView.title(dayKey: dayKey))
                .font(.display(Tokens.Text.xxxl))
                .foregroundStyle(palette.ink)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.today")
            Spacer(minLength: 0)
            GearButton(warning: warning) { showingSettings = true }
        }
    }

    private func timeline(_ today: [Block], dayKey: String, now: Date) -> some View {
        let items = today.compactMap { block -> TimelineLayout.Item? in
            guard let start = block.start, let end = block.end else { return nil }
            return TimelineLayout.Item(id: block.id, start: start, end: end, finished: block.isFinished)
        }
        let layout = TimelineLayout(items: items,
                                    dayStart: TimelineLayout.railStart(firstStart: items.first?.start, day: dayKey))
        let current = TimelineLayout.currentIndex(items, now: now)
        let firstOpen = TimelineLayout.firstOpenIndex(items, now: now)
        let byId = Dictionary(today.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return TimelineColumn(
            layout: layout,
            now: now,
            block: { index in
                let item = items[index]
                let role: BlockCard.Role = index == current ? .current : (index == firstOpen ? .firstOpen : .plain)
                let open = TodayView.isOpen(role: role, finished: item.finished, mode: openMode,
                                            tapped: toggled.contains(item.id))
                if let block = byId[item.id] {
                    BlockCard(block: block, height: layout.slots[index].height, role: role, expanded: open,
                              now: now, startIsPrimary: current == nil, actions: blockActions(dayKey: dayKey),
                              onToggle: { toggle(item.id) })
                }
            }
        )
    }

    /// The block buttons, through BlockActions on the engine's queue.
    private func blockActions(dayKey: String) -> BlockCardActions {
        guard let engine = model.engine else { return BlockCardActions() }
        let actions = BlockActions(engine: engine)
        return BlockCardActions(
            // Start and Open timer both open the focus timer (Start also marks the block started).
            start: { id in model.startTimer(blockId: id) },
            done: { id in actions.done(id) },
            undo: { id in actions.notDone(id) },
            notNeeded: { id in actions.notNeeded(id) },
            replan: { actions.replanFromNow(day: dayKey) },
            openTimer: { id in model.startTimer(blockId: id) }
        )
    }

    /// How blocks open: `auto` opens the current and the next open block; `collapsed` only the
    /// current one; `open` every block not ticked off, and the current one.
    enum OpenMode { case auto, collapsed, open }

    /// A tap flips a block against its mode's default.
    static func isOpen(role: BlockCard.Role, finished: Bool, mode: OpenMode, tapped: Bool) -> Bool {
        let byDefault: Bool
        switch mode {
        case .auto: byDefault = role != .plain
        case .collapsed: byDefault = role == .current
        case .open: byDefault = role == .current || !finished
        }
        return byDefault != tapped
    }

    private var openButtons: some View {
        HStack(spacing: Tokens.Space.s2) {
            Spacer(minLength: 0)
            Button("Collapse all") { setOpenMode(.collapsed) }
                .accessibilityIdentifier("today.collapseAll")
            Button("Open all") { setOpenMode(.open) }
                .accessibilityIdentifier("today.openAll")
        }
        .font(.system(size: Tokens.Text.sm, weight: .semibold))
        .foregroundStyle(palette.muted)
        .buttonStyle(.plain)
        .frame(minHeight: Tokens.Size.target)
    }

    private func setOpenMode(_ mode: OpenMode) {
        withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
            openMode = mode
            toggled = []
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

    private var openSmallTasks: [SmallTask] {
        smallTasks.filter { $0.state == SmallTask.stateOpen }.sorted { $0.title < $1.title }
    }

    /// A special date's line: the setting "banner.<day key>", or the night feed's special date
    /// for today, when there is one.
    private func bannerText(dayKey: String) -> String? {
        let key = "banner." + dayKey
        if let value = settings.first(where: { $0.key == key })?.value, !value.isEmpty { return value }
        let night = NightPayload.fromCache(syncStates.first?.nightJSON)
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

    /// With the lock on the row still shows from 18:00, so tomorrow can be planned before 22:00.
    static func showsNightEntry(now: Date, lockOn: Bool, fixture: Bool) -> Bool {
        if fixture { return true }
        let hour = DayKey.calendar.component(.hour, from: now)
        return hour >= 18 || hour < 4
    }

    /// "Wednesday 2 December" for a day key.
    static func title(dayKey: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = DayKey.timeZone
        formatter.dateFormat = "EEEE d MMMM"
        guard let noon = DayKey.date(day: dayKey, hour: 12, minute: 0) else { return dayKey }
        return formatter.string(from: noon)
    }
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
                .font(.system(size: 22, weight: .semibold))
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

/// Search pulls down from the top. A disabled field until search arrives.
struct SearchStub: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s2) {
            Image(systemName: "magnifyingglass")
            Text("Search comes in a later update")
            Spacer()
        }
        .font(.system(size: Tokens.Text.md))
        .foregroundStyle(palette.muted)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.target)
        .background(Capsule().fill(palette.paper3))
        .opacity(Tokens.Alpha.disabled)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("search.stub")
    }
}
