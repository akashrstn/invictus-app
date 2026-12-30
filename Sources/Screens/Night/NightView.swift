import SwiftData
import SwiftUI

/// Plan tomorrow: the day after the one he has open, planned here and nowhere else. On top is that
/// day as it already stands (routines and fixed events too): blocks drag, swipe and move as on
/// Today, and a free slot can be tapped to fill. Below wait the next chunk of each board and the
/// open to-dos: one tap puts one in the first free time, its clock picks another. Everything goes
/// onto the day as he taps, so there is nothing to send at the end. Today in review, the meals and
/// gym, and the ideas inbox are folded under that.
/// The lock gate shows it as `NightView()`; Today opens it with a close button.
struct NightView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var blocks: [Block]
    @Query private var tasks: [PlannerTask]
    @Query private var picks: [Pick]
    @Query private var settings: [Setting]
    @Query private var dayRows: [DaySetting]
    @Query private var syncStates: [SyncState]

    @State private var open: Set<NightFold>
    /// The block whose other time he is choosing.
    @State private var rescheduleId: String?
    /// The free slot he tapped.
    @State private var slot: NightSlot?
    /// The waiting row whose clock he tapped.
    @State private var timing: NightRow?
    @State private var showingAllTasks = false
    @State private var sentPicks = false

    private let openDay: String?
    private let onClose: (() -> Void)?

    /// `openDay` is the day Today shows; nil works it out from the setting and the clock.
    init(openDay: String? = nil, open: Set<NightFold> = [], onClose: (() -> Void)? = nil) {
        self.openDay = openDay
        self.onClose = onClose
        _open = State(initialValue: open)
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    /// The engine holds the decoded night; the cache stands in where there is no engine.
    private var night: NightPayload { model.engine?.night ?? NightPayload.fromCache(syncStates.first?.nightJSON) }

    private var today: String {
        let now = AppClock.now()
        return openDay ?? OpenDay.shown(setting: settings.first { $0.key == OpenDay.settingKey }?.value,
                                        wake: dayRows.first { $0.day == DayKey.key(for: now) }?.wakeTime, now: now)
    }

    /// The day being planned.
    private var target: String { OpenDay.following(today, now: AppClock.now()) }

    /// The planned day as he would say it.
    private var nextWord: String {
        target == DayKey.key(DayKey.key(for: AppClock.now()), addingDays: 1) ? "Tomorrow" : TodayView.weekday(dayKey: target)
    }

    private var times: DayTimes { DayTimes(rows: dayRows, settings: settings) }

    // MARK: - Page

    var body: some View {
        // Worked out once a pass: every sync runs this again.
        let chunks = chunkRows, past = self.past, left = leftOver(past)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                header
                LeftOverDeck(items: left, nextDay: TodayView.weekday(dayKey: target), nextWord: nextWord,
                             onCarry: carry, onDrop: drop)
                    .animation(Motion.settle(reduceMotion), value: left)
                NightTimes(day: target)
                OverflowRow(day: target, now: AppClock.now(), nextDay: dayAfter)
                NightStatus()
                if let special = night.specialDate(on: target)?.title, !special.isEmpty {
                    BannerCard(text: special)
                }
                dayList
                waiting(chunks)
                folds(past)
                if onClose == nil { doneButton }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
            // Under the lock the + floats over the foot of the page.
            .padding(.bottom, onClose == nil ? 120 : Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
        .statusBarPaper(palette.paper)
        // Over the page, not in the foot: a message must not push what he is holding up the screen.
        .overlay(alignment: .bottom) { message }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if onClose != nil { foot(chunks) }
        }
        .animation(Motion.state(reduceMotion), value: model.undo.toast)
        .onAppear {
            // Only the newest message shows here: none may stay because the pile was open on Today.
            model.undo.close()
        }
        .task { sendWaitingPicks() }
        .sheet(isPresented: Binding(get: { rescheduleId != nil }, set: { if !$0 { rescheduleId = nil } })) {
            // Tall enough that "Move to" shows without a drag.
            rescheduleSheet
                .presentationDetents([.fraction(0.64), .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $slot) { slot in
            FillSlotSheet(start: slot.start, end: slot.end, onClose: { self.slot = nil })
                .environment(model)
                .modelContainer(model.container)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $timing) { row in
            NightTimeSheet(row: row, day: target,
                           openings: { NightPlan.openings(minutes: $0, window: window, busy: busy()) },
                           landing: { landing(near: $0, length: TimeInterval($1 * 60)) },
                           onPlace: { start, minutes in
                               timing = nil
                               place(row, at: start, minutes: minutes)
                           })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(TodayView.title(dayKey: target))
                    .scaledFont(15, weight: .medium, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("night.date")
                Text("Plan Tomorrow")
                    .scaledDisplay(Tokens.Text.xxxl, digits: false)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.night")
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            Spacer(minLength: 0)
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(palette.ink)
                        .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                        .card(Tokens.Radius.pill, fill: palette.paper3)
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Close")
                .accessibilityIdentifier("night.close")
            }
        }
    }

    /// The shell's own undo line is behind this screen when Today opened it, so the line shows here.
    @ViewBuilder
    private var message: some View {
        if onClose != nil, let toast = model.undo.toast {
            ToastLine(text: toast.line, id: "night.toast", actionTitle: toast.canUndo ? "Undo" : nil,
                      action: { model.undo.press(toast.id) })
                .id(toast.id)
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.bottom, Tokens.Space.s2)
                .transition(reduceMotion ? .opacity : .offset(y: 12).combined(with: .opacity))
        }
    }

    /// Always in reach.
    private func foot(_ chunkRows: [NightRow]) -> some View {
        VStack(spacing: Tokens.Space.s2) {
            if showsTray(chunkRows) {
                NightTray(rows: chunkRows, onPlace: { place($0) }, onTime: { timing = $0 })
            }
            doneButton
                .padding(.horizontal, Tokens.Space.s4)
        }
        .padding(.top, Tokens.Space.s3)
        .padding(.bottom, Tokens.Space.s2)
        .background {
            palette.paper.ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) { palette.ink.opacity(Tokens.Alpha.rule).frame(height: 1) }
        }
        .animation(Motion.settle(reduceMotion), value: chunkRows.map(\.id))
    }

    private var doneButton: some View {
        SlideToConfirm(title: "Slide to Set Tomorrow", id: "night.done", action: finish)
    }

    /// The boards' next chunks stay at the foot, in reach while he looks at the day. In the page itself
    /// at the largest text sizes and under the evening lock, where the + is at the foot.
    private func showsTray(_ chunkRows: [NightRow]) -> Bool {
        onClose != nil && !typeSize.isAccessibilitySize && !chunkRows.isEmpty
    }

    // MARK: - The day

    private var window: NightPlan.Window {
        NightPlan.window(day: target, wake: times.wake(target), sleep: times.sleep(target), now: AppClock.now())
    }

    private var dayList: some View {
        let hours = window
        let day = dayBlocks()
        return VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            NightHeading(text: "The Day", id: "night.day.heading")
            AgendaList(blocks: day, now: AppClock.now(), freeFrom: hours.start, freeUntil: hours.end,
                       timerEnd: model.focus.timer?.end(at: AppClock.now()), moves: moves) { block in
                // Tapping a block offers another time: nothing on it can be started or ticked yet.
                BlockCard(block: block, height: 0, role: .plain, expanded: false, now: AppClock.now(),
                          tapHint: canMove(block) ? "Reschedules It" : "",
                          onToggle: { if canMove(block) { rescheduleId = block.id } })
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("night.day")
        }
    }

    /// The day's blocks, without what he took off, and any event the day does not hold yet.
    private func dayBlocks() -> [Block] {
        let held = blocks.filter { $0.day == target && $0.state != Block.stateNotNeeded && $0.start != nil && $0.end != nil }
        let events = missingEvents(held).map { event in
            Block(id: event.id, day: target, startAt: ISOTime.string(from: event.start), endAt: ISOTime.string(from: event.end),
                  title: event.title, kind: "fixed")
        }
        return (held + events).sorted { lhs, rhs in
            let left = lhs.start ?? Date.distantFuture, right = rhs.start ?? Date.distantFuture
            return left == right ? lhs.id < rhs.id : left < right
        }
    }

    private func missingEvents(_ held: [Block]) -> [NightPlan.Event] {
        let night = self.night
        // The server sends the events of one day: the clock's tomorrow.
        guard night.day == target else { return [] }
        let fixed = held.filter { $0.kind == "fixed" }.compactMap { block -> (title: String, start: Date)? in
            block.start.map { (title: block.title, start: $0) }
        }
        return NightPlan.missingEvents(night.events.map { (title: $0.title, start: $0.start, end: $0.end) }, day: target, held: fixed)
    }

    /// The time already taken, read fresh from the store so quick taps never land on each other.
    private func busy(on other: String? = nil, except id: String? = nil) -> [DayMoves.Span] {
        let day = other ?? target
        let held = stored(on: day)
        let spans = held.filter { $0.id != id }.compactMap { block -> DayMoves.Span? in
            guard let start = block.start, let end = block.end else { return nil }
            return (start, end)
        }
        // A timer that runs past midnight, or into a day being planned while it is on.
        let running = model.focus.timer.map { [$0.span(at: AppClock.now())] } ?? []
        // The server only sends the events of the day being planned.
        if day != target { return spans + running }
        return spans + running + missingEvents(held).map { (start: $0.start, end: $0.end) }
    }

    private func stored(on day: String) -> [Block] {
        let all = (try? model.container.mainContext.fetch(FetchDescriptor<Block>())) ?? blocks
        return all.filter { $0.day == day && $0.state != Block.stateNotNeeded }
    }

    private func canMove(_ block: Block) -> Bool { block.state == Block.statePlanned && block.kind != "fixed" }
    private func canRemove(_ block: Block) -> Bool { !block.isFinished && block.kind != "fixed" }

    private var moves: AgendaMoves {
        AgendaMoves(
            canMove: { canMove($0) },
            canRemove: { canRemove($0) },
            landing: { block, near in landing(block, near: near) },
            move: { block, start in move(block, to: start) },
            reschedule: { rescheduleId = $0.id },
            remove: { remove($0) },
            fill: { slot = NightSlot(start: $0, end: $1) }
        )
    }

    /// Where something lands near a moment he chose himself: anywhere free on that day, before he
    /// wakes too.
    private func landing(near: Date, length: TimeInterval, except id: String? = nil) -> Date? {
        let now = AppClock.now()
        return DayMoves.landing(near: near, length: length, busy: busy(except: id), earliest: QuickWhen.earliest(on: target, now: now),
                                latest: QuickWhen.end(of: target, after: now))
    }

    private func landing(_ block: Block, near: Date) -> Date? {
        guard let start = block.start, let end = block.end else { return nil }
        return landing(near: near, length: end.timeIntervalSince(start), except: block.id)
    }

    private func move(_ block: Block, to start: Date) {
        guard let engine = model.engine, let from = block.start, let end = block.end, start != from else { return }
        let id = block.id, title = block.title
        // The spring a dragged card lands on, so it and the rows around it move as one.
        withAnimation(Motion.settle(reduceMotion)) {
            engine.perform(.moveBlock(id, start: start, end: start.addingTimeInterval(end.timeIntervalSince(from))))
        }
        model.undo.show("\(title) moved to \(TimelineLayout.clock(start)).", about: id) {
            engine.perform(.moveBlock(id, start: from, end: end))
        }
    }

    private func remove(_ block: Block) {
        guard let engine = model.engine, let start = block.start, let end = block.end else { return }
        let id = block.id, title = block.title
        let taskId = tasks.first { $0.title == block.link && $0.list == PlannerTaskList.todo.rawValue }?.id
        let minutes = Int(end.timeIntervalSince(start) / 60)
        let listed = withAnimation(Motion.state(reduceMotion)) { takeOff(id, engine: engine) }
        model.undo.show("\(title) is off the day.", about: id) {
            if listed, let taskId {
                model.place(taskId: taskId, start: start, minutes: minutes)
            } else {
                BlockActions(engine: engine).notDone(id)
            }
        }
    }

    /// True when it was a to-do and is back on the list; anything else is marked not needed.
    @discardableResult
    private func takeOff(_ blockId: String, engine: SyncEngine) -> Bool {
        if engine.queue.unplace(blockId) {
            Task { await engine.syncNow() }
            return true
        }
        BlockActions(engine: engine).notNeeded(blockId)
        return false
    }

    /// Off this day and onto the one after it. Not for a daily routine, which is there already.
    private func nextDayAction(_ block: Block) -> (() -> Void)? {
        if block.linkType == "routine", model.routines.payload.routine(named: block.link, title: block.title)?.isDaily == true { return nil }
        return {
            Haptics.play(.drop)
            sendOn(block, says: "\(block.title) moved to \(dayAfter).")
            rescheduleId = nil
        }
    }

    /// Onto the day after its own, in the first free time there. It shows there at once, also with no
    /// signal, so its time does not look free.
    private func sendOn(_ block: Block, says line: String) {
        guard let engine = model.engine else { return }
        let id = block.id, title = block.title
        let newId = UUID().uuidString.lowercased()
        let draft = ActionDraft.missedTomorrow(id, newBlockId: newId, shown: opening(after: block))
        let queued: String? = withAnimation(Motion.state(reduceMotion)) { try? engine.queue.enqueue(draft).id }
        guard let sent = queued else { return }
        Task { await engine.syncNow() }
        model.undo.show(line, about: id) {
            engine.perform(.undoMissedTomorrow(sent, blockId: id, newBlockId: newId))
        }
    }

    private func opening(after block: Block) -> DayMoves.Span? {
        let day = DayKey.key(block.day, addingDays: 1)
        return NightPlan.opening(for: block, on: day, held: stored(on: day), busy: busy(on: day),
                                 routines: model.routines.payload, times: times, now: AppClock.now())
    }

    private var dayAfter: String { TodayView.weekday(dayKey: DayKey.key(target, addingDays: 1)) }

    @ViewBuilder
    private var rescheduleSheet: some View {
        if let id = rescheduleId, let block = blocks.first(where: { $0.id == id }), let start = block.start, let end = block.end {
            // Later than it is now, so "next" always moves it.
            let next = DayMoves.nextFree(length: end.timeIntervalSince(start), from: start.addingTimeInterval(DayMoves.step),
                                         busy: busy(except: id), latest: window.end)
            RescheduleSheet(title: block.title, minutes: Int(end.timeIntervalSince(start) / 60), start: start, nextFree: next,
                            nextDay: dayAfter,
                            landing: { landing(block, near: $0) },
                            onMove: { Haptics.play(.drop); move(block, to: $0); rescheduleId = nil },
                            onTomorrow: nextDayAction(block))
        }
    }

    // MARK: - What waits to be placed

    private static let tasksShown = 6

    private func waiting(_ chunks: [NightRow]) -> some View {
        let todos = taskRows
        let shown = showingAllTasks ? todos : Array(todos.prefix(NightView.tasksShown))
        return VStack(alignment: .leading, spacing: Tokens.Space.s5) {
            if !showsTray(chunks) {
                VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                    NightHeading(text: "From Your Boards", id: "night.chunks")
                    if chunks.isEmpty {
                        NightNote(text: "Nothing waiting on your boards.")
                    } else {
                        NightNote(text: "Tap to put it in the first free time. The clock picks another time.")
                    }
                    ForEach(chunks) { rowView($0) }
                }
            }
            if !todos.isEmpty {
                VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                    NightHeading(text: "To-Dos", id: "night.tasks")
                    ForEach(shown) { rowView($0) }
                    if todos.count > shown.count {
                        Button("Show All \(todos.count)") { showingAllTasks = true }
                            .buttonStyle(PillButtonStyle(primary: false))
                            .accessibilityIdentifier("night.tasks.all")
                    }
                }
            }
        }
    }

    private func rowView(_ row: NightRow) -> some View {
        NightWaitingRow(row: row, onPlace: { place(row) }, onTime: { timing = row })
            .transition(.opacity)
    }

    /// Blocks still to do from the open day on: what they hold is not offered again. One missed
    /// before that holds nothing.
    private var ahead: [Block] {
        let from = today
        return blocks.filter { !$0.isFinished && $0.day >= from }
    }

    /// In the server's order.
    private var chunkRows: [NightRow] {
        let placed = Set(ahead.compactMap(\.chunkId))
        return night.chunks.filter { !placed.contains($0.id) }.map { NightRow(chunk: $0) }
    }

    private var taskRows: [NightRow] {
        let clockDay = DayKey.key(for: AppClock.now())
        let placed = Set(ahead.compactMap(\.link))
        let held = PlannerTaskRules.Held(blocks, today: today)
        let open = tasks.filter { PlannerTaskRules.isListed($0, held: held) && $0.list == PlannerTaskList.todo.rawValue && $0.doneAt == nil }
        let todos = open.map { NightPlan.ToDo(id: $0.id, title: $0.title, due: $0.dueDay, rank: $0.sortRank) }
        return NightPlan.waiting(todos, placedTitles: placed, day: target).map { NightRow(todo: $0, today: clockDay) }
    }

    /// Puts it on the day there and then: at the time he chose, else in the first free time.
    private func place(_ row: NightRow, at chosen: Date? = nil, minutes: Int? = nil) {
        guard let engine = model.engine else { return }
        // A second tap can reach the row as it fades out.
        guard chunkRows.contains(where: { $0.id == row.id }) || taskRows.contains(where: { $0.id == row.id }) else { return }
        let length = minutes ?? row.minutes
        guard let start = chosen ?? NightPlan.firstStart(minutes: length, window: window, busy: busy()) else {
            Haptics.play(.error)
            model.undo.show("No \(TimelineLayout.durationText(minutes: length).lowercased()) free. The clock lets you pick a shorter time.", isInfo: true)
            return
        }
        let blockId: String = withAnimation(Motion.state(reduceMotion)) {
            switch row.source {
            case .chunk(let chunk): return model.place(chunk: chunk, start: start, minutes: length)
            case .task(let id): return model.place(taskId: id, start: start, minutes: length)
            }
        }
        Haptics.play(.drop)
        model.undo.show("\(row.title) is at \(TimelineLayout.clock(start)).", about: blockId) { takeOff(blockId, engine: engine) }
    }

    // MARK: - Folded

    @ViewBuilder
    private func folds(_ past: [NightPlan.Past]) -> some View {
        let night = self.night
        let review = NightPlan.review(past)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            fold(.review, summary: "\(review.done.count) Done, \(review.left.count) Not Done") {
                NightReviewList(done: review.done, left: review.left, onDone: tick, onCarry: carry)
            }
            if hasExtras(night) {
                fold(.extras, summary: gymSummary(night)) {
                    NightExtras(day: target, splits: night.gymSplits, picked: gymPicks, onPick: pickSplit)
                }
            }
            let toSort = model.engine?.toSort ?? []
            fold(.inbox, summary: toSort.isEmpty ? "Nothing Needs You" : "\(toSort.count) to Sort") {
                ReviewInboxSection(needs: toSort, done: model.engine?.sortedAlone ?? [], inPlan: true)
            }
        }
    }

    private func fold<Content: View>(_ fold: NightFold, summary: String, @ViewBuilder content: () -> Content) -> some View {
        NightFoldCard(fold: fold, summary: summary, isOpen: open.contains(fold), onToggle: {
            withAnimation(Motion.state(reduceMotion)) {
                if open.contains(fold) { open.remove(fold) } else { open.insert(fold) }
            }
        }, content: content)
    }

    /// The open day's blocks, for the review.
    private var past: [NightPlan.Past] {
        let routines = model.routines.payload
        return blocks.filter { $0.day == today }.sorted { $0.startAt == $1.startAt ? $0.id < $1.id : $0.startAt < $1.startAt }
            .map { block in
                NightPlan.Past(id: block.id, title: block.title, state: block.state, kind: block.kind,
                               hasChunk: block.chunkId != nil,
                               comesBack: block.linkType == "recipe" || NightPlan.isRoutine(block, routines),
                               minutes: block.minutes, board: block.board, place: block.place)
            }
    }

    private func tick(_ item: NightPlan.Past) {
        Haptics.play(.done)
        withAnimation(Motion.state(reduceMotion)) { model.finishBlock(item.id) }
    }

    /// As it is in the store now: a sync can end a block while its card is in the air.
    private func isStillLeft(_ id: String) -> Bool {
        let all = (try? model.container.mainContext.fetch(FetchDescriptor<Block>())) ?? blocks
        return all.first { $0.id == id }.map { !$0.isFinished } ?? false
    }

    private func carry(_ item: NightPlan.Past) {
        guard isStillLeft(item.id), let block = blocks.first(where: { $0.id == item.id }) else { return }
        Haptics.play(.drop)
        sendOn(block, says: "\(item.title) carried over to \(TodayView.weekday(dayKey: target)).")
    }

    /// Today's planned blocks whose time has gone: what the pile at the top goes through. A block still
    /// ahead is not left over yet.
    private func leftOver(_ past: [NightPlan.Past]) -> [NightPlan.Past] {
        let now = AppClock.now()
        let gone = Set(blocks.filter { $0.day == today && ($0.end.map { $0 <= now } ?? false) }.map(\.id))
        return NightPlan.review(past).left.filter { $0.canCarry && gone.contains($0.id) }
    }

    private func drop(_ item: NightPlan.Past) {
        guard let engine = model.engine, isStillLeft(item.id) else { return }
        withAnimation(Motion.state(reduceMotion)) { BlockActions(engine: engine).notNeeded(item.id) }
        Haptics.play(.drop)
        model.undo.show("\(item.title) is for later.", about: item.id) { BlockActions(engine: engine).notDone(item.id) }
    }

    private func hasExtras(_ night: NightPayload) -> Bool {
        !night.gymSplits.isEmpty || !model.meals.meals(on: target).isEmpty
    }

    private var gymPicks: [Pick] {
        picks.filter { $0.day == target && $0.isActive && $0.type == Pick.typeGym }
    }

    private func gymSummary(_ night: NightPayload) -> String {
        guard let ref = gymPicks.first?.ref else { return "No Gym Picked" }
        return night.gymSplits.first { $0.id == ref }?.name ?? "Gym Picked"
    }

    /// One split a day: picking another takes the old one off. The Gym tab reads the pick.
    private func pickSplit(_ split: NightSplit) {
        let current = gymPicks
        for old in current { model.engine?.perform(.removePick(old.id)) }
        if current.contains(where: { $0.ref == split.id }) { return }
        model.engine?.perform(.addPick(id: UUID().uuidString.lowercased(), day: target, type: Pick.typeGym, ref: split.id))
    }

    // MARK: - What the server still needs

    /// Picks made in an older build or the week review have no block yet: placed as the screen
    /// opens, so he plans around them.
    private func sendWaitingPicks() {
        guard !sentPicks, let engine = model.engine else { return }
        let day = target
        let waiting = picks.filter { $0.day == day && $0.isActive }.map { (id: $0.id, type: $0.type) }
        let sent = settings.contains { $0.key == "inbox_sent:" + day }
        guard NightPlan.hasWaitingPicks(waiting, blockIds: Set(blocks.map(\.id)), sent: sent) else { return }
        sentPicks = true
        engine.perform(.sendInbox(day: day))
    }

    /// Placing anything marks the day planned on the server. A day he leaves as it is (only its
    /// routines), or where he took back what marked it, is marked here, so nothing asks him to
    /// plan it again.
    private func finish() {
        let day = target, night = self.night
        if !(night.day == day && night.plan.isAccepted) { model.engine?.perform(.sendInbox(day: day)) }
        onClose?()
    }
}

extension NightView: Equatable {
    /// Today, behind it, is redrawn by every sync and makes this again each time: only the day counts.
    nonisolated static func == (lhs: NightView, rhs: NightView) -> Bool { lhs.openDay == rhs.openDay }
}

/// A short line over the bottom of the screen.
struct ToastLine: View {
    let text: String
    var id = "toast"
    var actionTitle: String? = nil
    /// Always passed by name: a closure after the brackets would go to `onShowAll`, and the button do nothing.
    var action: () -> Void = {}
    /// Older messages wait behind this one: VoiceOver's way to them.
    var onShowAll: (() -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        // At the largest text sizes Undo goes under the words, which then show whole.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s3))
        layout {
            if let onShowAll {
                words(palette).accessibilityAction(named: "Show all messages", onShowAll)
            } else {
                words(palette)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if let actionTitle {
                Button(actionTitle, action: action)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.buttonInk)
                    .buttonStyle(TextButtonStyle())
                    .accessibilityIdentifier(id + ".action")
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.control, alignment: .leading)
        .padding(.vertical, Tokens.Space.s1)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(palette.button))
        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
    }

    private func words(_ palette: Tokens.Palette) -> some View {
        Text(text)
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(palette.buttonInk)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
    }
}
