import SwiftData
import SwiftUI

extension QuickWhen {
    /// The start this comes to with the blocks on the phone. `today` is the day he has open.
    func start(minutes: Int, picked: Date, blocks: [Block], today: String, now: Date,
               morning: Morning = QuickWhen.noMorning, timer: FocusTimerState? = nil) -> Date? {
        start(minutes: minutes, picked: picked, today: today, now: now, morning: morning,
              busy: { QuickWhen.taken(blocks, day: $0, timer: timer, now: now) })
    }

    /// Time a day's open blocks take; finished ones leave theirs free. For moving a block. The time a
    /// running timer uses is taken too, besides its block's planned time, which the server still holds.
    static func busy(_ blocks: [Block], day: String, except id: String? = nil, timer: FocusTimerState? = nil,
                     now: Date = AppClock.now()) -> [DayMoves.Span] {
        let own = timer.map { $0.blockId != nil && $0.blockId == id } ?? false
        return spans(blocks.filter { $0.day == day && !$0.isFinished && $0.id != id }) + (own ? [] : timed(timer, now: now))
    }

    /// Time a new block cannot have. The server lets a block move onto a ticked one, but refuses
    /// a new one there (place in src/planner/day-actions.js), so ticked blocks keep their time.
    static func taken(_ blocks: [Block], day: String, timer: FocusTimerState? = nil, now: Date = AppClock.now()) -> [DayMoves.Span] {
        spans(blocks.filter { $0.day == day && $0.state != Block.stateNotNeeded }) + timed(timer, now: now)
    }

    private static func timed(_ timer: FocusTimerState?, now: Date) -> [DayMoves.Span] {
        timer.map { [$0.span(at: now)] } ?? []
    }

    /// The server ties a placed to-do to its block by day and title, so it takes a title once a
    /// day, and one taken off the day still counts.
    static func isOn(_ blocks: [Block], title: String, day: String) -> Bool {
        blocks.contains { $0.day == day && $0.linkType == "routine" && $0.link == title }
    }

    private static func spans(_ blocks: [Block]) -> [DayMoves.Span] {
        blocks.compactMap { block in
            guard let start = block.start, let end = block.end else { return nil }
            return (start, end)
        }
    }
}

/// A to-do just put on a day, so it can be taken back.
struct QuickAdded: Equatable {
    let taskId: String
    let blockId: String
}

extension SyncEngine {
    /// A new to-do straight onto a day at a time: it is on the to-do list and on the timeline.
    /// Nil when it could not be saved.
    func addToDay(title: String, area: String?, start: Date, minutes: Int) -> QuickAdded? {
        let added = QuickAdded(taskId: UUID().uuidString.lowercased(), blockId: UUID().uuidString.lowercased())
        guard enqueueOnly(.addTask(id: added.taskId, list: .todo, title: SmallTaskRules.cleanTitle(title), area: area)) else { return nil }
        perform(.placeTask(added.taskId, blockId: added.blockId, day: DayKey.key(for: start), start: start, minutes: minutes))
        return added
    }

    /// Undo for `addToDay`: off the day, and off the to-do list.
    func takeBack(_ added: QuickAdded) {
        // The block has gone already when the server refused its place; then only the to-do is left.
        let blocks = (try? container.mainContext.fetch(FetchDescriptor<Block>())) ?? []
        if blocks.contains(where: { $0.id == added.blockId }) {
            _ = enqueueOnly(.notNeededBlock(added.blockId))
        }
        perform(.deleteTask(added.taskId))
    }
}

extension AppModel {
    /// A new to-do straight onto a day at a time; nil when it could not be saved.
    @discardableResult
    func addToDay(title: String, area: String? = nil, start: Date, minutes: Int) -> QuickAdded? {
        engine?.addToDay(title: title, area: area, start: start, minutes: minutes)
    }

    /// A to-do already on the list, onto a day at a time. Answers with its block's id.
    @discardableResult
    func place(taskId: String, start: Date, minutes: Int) -> String {
        let blockId = UUID().uuidString.lowercased()
        engine?.perform(.placeTask(taskId, blockId: blockId, day: DayKey.key(for: start), start: start, minutes: minutes))
        return blockId
    }

    /// Undo for `place`: back where it came from, or marked not needed once that can no longer be done.
    func takeOff(_ blockId: String) {
        guard let engine else { return }
        if engine.queue.unplace(blockId) {
            Task { await engine.syncNow() }
        } else {
            BlockActions(engine: engine).notNeeded(blockId)
        }
    }

    /// The day he has open, from what the phone has saved.
    var openDay: String {
        let context = container.mainContext
        return OpenDay.shown(settings: (try? context.fetch(FetchDescriptor<Setting>())) ?? [],
                             days: (try? context.fetch(FetchDescriptor<DaySetting>())) ?? [], now: AppClock.now())
    }

    /// A board's next chunk, onto a day at a time. Answers with its block's id.
    @discardableResult
    func place(chunk: NightChunk, start: Date, minutes: Int) -> String {
        let blockId = UUID().uuidString.lowercased()
        engine?.perform(.placeChunk(chunk, blockId: blockId, day: DayKey.key(for: start), start: start, minutes: minutes))
        return blockId
    }
}

/// A row of chips, one chosen. The chosen one is always in view, also when something else chose it.
struct ChipRow<Value: Hashable>: View {
    let values: [Value]
    let title: (Value) -> String
    let id: (Value) -> String
    @Binding var chosen: Value
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                HStack(spacing: Tokens.Space.s2) {
                    ForEach(values, id: \.self) { value in
                        let on = value == chosen
                        Button {
                            withAnimation(Motion.press(reduceMotion)) { chosen = value }
                        } label: {
                            Text(title(value))
                                .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                                .foregroundStyle(on ? palette.buttonInk : palette.ink)
                                .padding(.horizontal, Tokens.Space.s4)
                                .frame(minHeight: Tokens.Size.target)
                                .background(Capsule().fill(on ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier(id(value))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onChange(of: chosen, initial: true) { _, value in
                withAnimation(Motion.state(reduceMotion)) { scroller.scrollTo(value) }
            }
        }
    }
}

/// How long, and when: the part of a quick add that puts it on the day.
struct WhenPicker: View {
    static let lengths = [15, 30, 45, 60, 90]

    @Binding var when: QuickWhen
    @Binding var minutes: Int
    @Binding var picked: Date
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("When")
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.muted)
            ChipRow(values: QuickWhen.allCases, title: { $0.title }, id: { "when.\($0.rawValue)" }, chosen: $when)
            if when == .pick {
                DatePicker("Pick a Time", selection: $picked, in: AppClock.now()..., displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .environment(\.timeZone, DayKey.timeZone)
                    .accessibilityIdentifier("when.picker")
            }
            if when != .none { LengthPicker(minutes: $minutes) }
        }
    }
}

struct LengthPicker: View {
    @Binding var minutes: Int
    /// The free time there is, when it is for one slot.
    var room: Int? = nil

    /// A length he typed ("20 min") gets a chip of its own.
    static func lengths(chosen: Int, room: Int? = nil) -> [Int] {
        let fitting = WhenPicker.lengths.filter { $0 <= room ?? .max }
        return fitting.contains(chosen) ? fitting : (fitting + [chosen]).sorted()
    }

    var body: some View {
        ChipRow(values: LengthPicker.lengths(chosen: minutes, room: room), title: { TimelineLayout.durationText(minutes: $0) },
                id: { "length.\($0)" }, chosen: $minutes)
    }
}

/// Something for a free slot he tapped: a new to-do typed here, a to-do from the list, or the next
/// chunk of a board. It starts where the slot starts.
struct FillSlotSheet: View {
    let start: Date
    let end: Date
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Query private var tasks: [PlannerTask]
    @Query private var blocks: [Block]
    @State private var text = ""
    @State private var minutes: Int
    @State private var showingAllTasks = false
    @FocusState private var typing: Bool

    init(start: Date, end: Date, onClose: @escaping () -> Void) {
        self.start = start
        self.end = end
        self.onClose = onClose
        let room = Int((end.timeIntervalSince(start) / 60).rounded())
        _minutes = State(initialValue: max(min(30, room), 5))
    }

    private var room: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Blocks still to do on this day or later: what they are for has its time. One missed on an
    /// earlier day can go on again.
    private var stillPlaced: [Block] {
        let day = DayKey.key(for: start)
        return blocks.filter { !$0.isFinished && $0.day >= day }
    }

    private var openTasks: [PlannerTask] {
        let placed = Set(stillPlaced.compactMap(\.link))
        return tasks.filter { $0.list == PlannerTaskList.todo.rawValue && $0.doneAt == nil && $0.deletedAt == nil && !placed.contains($0.title) }
            .sorted { ($0.dueDay ?? "9999", $0.sortRank ?? "") < ($1.dueDay ?? "9999", $1.sortRank ?? "") }
    }

    /// A long list opens with this many, and a button for the rest.
    static let firstTasks = 12

    static func listed(_ tasks: [PlannerTask], all: Bool) -> [PlannerTask] {
        all ? tasks : Array(tasks.prefix(firstTasks))
    }

    private var chunks: [NightChunk] {
        let placed = Set(stillPlaced.compactMap(\.chunkId))
        return (model.engine?.night.chunks ?? []).filter { !placed.contains($0.id) }
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    Text("Add at \(TimelineLayout.clock(start))")
                        .scaledDisplay(Tokens.Text.xl)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.fill")
                    Text("\(TimelineLayout.durationText(minutes: room)) Free, Until \(TimelineLayout.clock(end))")
                        .scaledFont(Tokens.Text.md, digits: true)
                        .foregroundStyle(palette.muted)
                }
                TextField("Something New", text: $text)
                    .scaledFont(Tokens.Text.lg)
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit(addNew)
                    .padding(.horizontal, Tokens.Space.s4)
                    .frame(minHeight: Tokens.Size.tabbar)
                    .card(fill: palette.paper3)
                    .accessibilityIdentifier("fill.text")
                LengthPicker(minutes: $minutes, room: room)
                if !trimmed.isEmpty {
                    Button("Add", action: addNew)
                        .buttonStyle(PillButtonStyle())
                        .accessibilityIdentifier("fill.add")
                }
                if !chunks.isEmpty {
                    group("Next on Your Boards", palette: palette) {
                        ForEach(chunks) { chunk in
                            let length = max(min(chunk.min > 0 ? chunk.min : 30, room), 5)
                            ChoiceRow(title: chunk.title, value: TimelineLayout.durationText(minutes: length),
                                      symbol: "square.stack", id: "fill.chunk.\(chunk.id)") {
                                let block = model.place(chunk: chunk, start: start, minutes: length)
                                finished(chunk.title, about: block) { [model] in model.takeOff(block) }
                            }
                        }
                    }
                }
                if !openTasks.isEmpty {
                    group("To-Dos", palette: palette) {
                        ForEach(FillSlotSheet.listed(openTasks, all: showingAllTasks)) { task in
                            ChoiceRow(title: task.title, value: TimelineLayout.durationText(minutes: min(minutes, room)),
                                      symbol: "circle", id: "fill.task.\(task.id)") {
                                let title = task.title
                                let block = model.place(taskId: task.id, start: start, minutes: min(minutes, room))
                                finished(title, about: block) { [model] in model.takeOff(block) }
                            }
                        }
                        if !showingAllTasks, openTasks.count > FillSlotSheet.firstTasks {
                            Button("Show All \(openTasks.count)") { showingAllTasks = true }
                                .buttonStyle(PillButtonStyle(primary: false))
                                .accessibilityIdentifier("fill.tasks.all")
                        }
                    }
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.paper.ignoresSafeArea())
    }

    private func group<Rows: View>(_ title: String, palette: Tokens.Palette, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(title)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
            rows()
        }
    }

    private func addNew() {
        guard !trimmed.isEmpty else { return }
        let title = trimmed
        guard let added = model.addToDay(title: title, start: start, minutes: min(minutes, room)) else {
            Haptics.play(.error)
            return
        }
        finished(title, about: added.blockId) { [model] in model.engine?.takeBack(added) }
    }

    /// The same line as after the + sheet, with Undo.
    private func finished(_ title: String, about block: String, undo: @escaping () -> Void) {
        Haptics.play(.drop)
        model.undo.show(QuickWhen.added(title, start: start, today: model.openDay), about: block, undo: undo)
        onClose()
    }
}
