import SwiftUI
import SwiftData

/// The Tasks sheet opened from Today, with the legacy Small tasks layout on older servers.
struct SmallTasksView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @Query private var smallTasks: [SmallTask]
    @Query private var plannerTasks: [PlannerTask]
    @Query private var blocks: [Block]
    @Query private var syncStates: [SyncState]

    @State private var title: String
    @State private var area: String?
    @State private var selectedList: PlannerTaskList
    /// Ticked on this screen: they stay on the list, faded and struck through, until it closes.
    @State private var tickedHere: Set<String> = []
    @State private var changing: PlannerTask?
    @FocusState private var titleFocused: Bool

    /// A fixed moment for snapshots; nil follows the clock.
    private let fixedNow: Date?

    /// `title` and `area` are for previews and snapshots; the screen opens empty.
    init(now: Date? = nil, title: String = "", area: String? = nil, list: PlannerTaskList = .todo) {
        self.fixedNow = now
        _title = State(initialValue: title)
        _area = State(initialValue: area)
        _selectedList = State(initialValue: list)
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var today: String { DayKey.key(for: fixedNow ?? AppClock.now()) }
    private var plannerMode: Bool { syncStates.first?.plannerTasksEnabled == true }
    private var fieldPrompt: String { plannerMode ? "New Task" : "New Small Task" }

    /// The open tasks and the ones ticked here, in the screen's order.
    private var shown: [SmallTask] {
        let visible = smallTasks.filter { task in
            task.state == SmallTask.stateOpen || (task.state == SmallTask.stateDone && tickedHere.contains(task.id))
        }
        return SmallTaskRules.sorted(visible, today: today)
    }

    private var actions: SmallTaskActions? {
        model.engine.map { SmallTaskActions(engine: $0) }
    }

    private var animation: Animation {
        reduceMotion ? .easeOut(duration: Tokens.Duration.micro) : .easeOut(duration: Tokens.Duration.short)
    }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                Text(plannerMode ? "Tasks" : "Small Tasks")
                    .scaledDisplay(Tokens.Text.xl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(plannerMode ? "screen.tasks" : "screen.smalltasks")
                if plannerMode { listPicker }
                addSection
                if plannerMode {
                    let groups = PlannerTaskRules.grouped(plannerTasks, held: PlannerTaskRules.Held(blocks, today: model.openDay))
                    taskList(groups[selectedList] ?? [], id: \.id) { plannerRow($0) }
                } else {
                    taskList(shown, id: \.id) { legacyRow($0) }
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
        .sheet(item: $changing) { task in
            TaskForm(task)
                .environment(model)
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Add

    private var canAdd: Bool {
        plannerMode ? !SmallTaskRules.cleanTitle(title).isEmpty : SmallTaskRules.canAdd(title: title, area: area)
    }

    private var listPicker: some View {
        HStack(spacing: Tokens.Space.s2) {
            ForEach(PlannerTaskList.allCases, id: \.self) { list in
                Button {
                    titleFocused = false
                    selectedList = list
                } label: {
                    Text(list.title)
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(selectedList == list ? palette.buttonInk : palette.ink)
                        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                        .background(Capsule().fill(selectedList == list ? palette.button : palette.paper2))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedList == list ? .isSelected : [])
                .accessibilityIdentifier("tasks.list." + list.rawValue)
            }
        }
    }

    private var addSection: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            titleField
            if title.utf16.count >= SmallTaskRules.titleLimit {
                Text("A title holds 200 characters at most.")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("smalltasks.limit")
            }
            if !plannerMode || selectedList == .todo {
                AreaChips(area: $area) { "smalltasks.area." + $0.lowercased().replacingOccurrences(of: " ", with: "-") }
            }
            Button("Add", action: add)
                .buttonStyle(PillButtonStyle())
                .disabled(!canAdd)
                .accessibilityIdentifier("smalltasks.add")
        }
    }

    @ViewBuilder
    private var titleField: some View {
        Group {
            if isSnapshot {
                Text(title.isEmpty ? fieldPrompt : title)
                    .foregroundStyle(title.isEmpty ? palette.muted : palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField(fieldPrompt, text: $title)
                    .foregroundStyle(palette.ink)
                    .submitLabel(.done)
                    .focused($titleFocused)
                    // The keyboard's Done adds the task. With nothing to add (no name or no area) it only closes.
                    .onSubmit { if canAdd { add() } else { titleFocused = false } }
                    .onChange(of: title) { _, typed in
                        let kept = SmallTaskRules.limited(typed)
                        if kept != typed { title = kept }
                    }
                    .accessibilityIdentifier("smalltasks.title")
            }
        }
        .scaledFont(Tokens.Text.md)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.control)
        .card(fill: palette.paper3)
    }

    private func add() {
        guard canAdd, let actions else { return }
        let added: Bool
        if plannerMode {
            added = actions.perform(.addTask(id: UUID().uuidString.lowercased(), list: selectedList,
                                             title: SmallTaskRules.cleanTitle(title),
                                             area: selectedList == .todo ? area : nil))
        } else {
            added = actions.add(title: title, area: area) != nil
        }
        if added {
            title = ""
            area = nil
            titleFocused = false
        }
    }

    // MARK: - List

    @ViewBuilder
    private func taskList<Item, Row: View>(_ tasks: [Item], id: KeyPath<Item, String>,
                                           @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        if let first = tasks.first {
            VStack(spacing: 0) {
                ForEach(tasks, id: id) { task in
                    if task[keyPath: id] != first[keyPath: id] {
                        RowDivider(leading: Tokens.Space.s4 + 22 + Tokens.Space.s3)
                    }
                    row(task)
                }
            }
            .card(fill: palette.paper3)
        } else {
            Text("Nothing Waiting")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("smalltasks.empty")
        }
    }

    private func legacyRow(_ task: SmallTask) -> some View {
        row(title: task.title, area: task.area, identifier: "smalltask.\(task.id)",
            done: task.state == SmallTask.stateDone, canUntick: false,
            flagged: SmallTaskRules.isFlagged(task, today: today), deleteTitle: "Drop",
            onTick: { tick(task) }, onDelete: { drop(task) })
    }

    private func plannerRow(_ task: PlannerTask) -> some View {
        row(title: task.title, area: selectedList == .todo ? task.area : nil,
            identifier: "task.\(task.id)", done: task.doneAt != nil, canUntick: true,
            flagged: false, due: task.doneAt == nil ? task.dueDay.map { "Due " + PlannerWords.near($0, today: today) } : nil,
            deleteTitle: "Delete", onChange: { changing = task }, onTick: {
                Haptics.play(task.doneAt == nil ? .done : .undo)
                withAnimation(animation) {
                    let draft: ActionDraft = task.doneAt == nil ? .tickTask(task.id) : .untickTask(task.id)
                    actions?.perform(draft)
                }
            }, onDelete: {
                withAnimation(animation) {
                    _ = actions?.perform(.deleteTask(task.id))
                }
            })
    }

    private func row(title: String, area: String?, identifier: String, done: Bool, canUntick: Bool,
                     flagged: Bool, due: String? = nil, deleteTitle: String, onChange: (() -> Void)? = nil,
                     onTick: @escaping () -> Void,
                     onDelete: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: Tokens.Space.s3) {
            Button(action: onTick) {
                RoundTick(done: done)
                    .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(done && !canUntick)
            .padding(.leading, Tokens.Space.s4 - (Tokens.Size.target - 22) / 2)
            .padding(.trailing, -(Tokens.Size.target - 22) / 2)
            .accessibilityLabel(title)
            .accessibilityValue(done ? "done" : "open")
            .accessibilityIdentifier(identifier + ".tick")

            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                Text(title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(done ? palette.muted : palette.ink)
                    .strikethrough(done, color: palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if area != nil || due != nil {
                    HStack(spacing: Tokens.Space.s2) {
                        if let area { AreaTag(area: area) }
                        if let due {
                            Text(due)
                                .scaledFont(Tokens.Text.sm, digits: true)
                                .foregroundStyle(palette.muted)
                                .accessibilityIdentifier(identifier + ".due")
                        }
                        if flagged {
                            WarningChip(text: "5 Days")
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel("Waiting 5 days or more")
                                .accessibilityIdentifier(identifier + ".flag")
                        }
                    }
                }
            }
            .padding(.vertical, Tokens.Space.s3)
            Spacer(minLength: 0)
            moreMenu(title: title, identifier: identifier, deleteTitle: deleteTitle, onChange: onChange, onDelete: onDelete)
        }
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.control, alignment: .leading)
        .transition(.opacity)
    }

    @ViewBuilder
    private func moreMenu(title: String, identifier: String, deleteTitle: String, onChange: (() -> Void)?,
                          onDelete: @escaping () -> Void) -> some View {
        let icon = Image(systemName: "ellipsis")
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(palette.muted)
            .frame(width: Tokens.Size.target, height: Tokens.Size.target)
            .contentShape(Rectangle())
        if isSnapshot {
            icon
                .padding(.trailing, Tokens.Space.s2)
        } else {
            Menu {
                if let onChange { Button("Change", action: onChange) }
                Button(deleteTitle, role: .destructive, action: onDelete)
            } label: {
                icon
            }
            .padding(.trailing, Tokens.Space.s2)
            .accessibilityLabel("More for \(title)")
            .accessibilityIdentifier(identifier + ".menu")
        }
    }

    private func tick(_ task: SmallTask) {
        guard task.state == SmallTask.stateOpen else { return }
        let id = task.id
        Haptics.play(.done)
        withAnimation(animation) {
            tickedHere.insert(id)
            actions?.tick(id)
        }
    }

    private func drop(_ task: SmallTask) {
        let id = task.id
        withAnimation(animation) {
            tickedHere.remove(id)
            actions?.drop(id)
        }
    }
}

/// The round 22 pt tick: an ink ring, filled with a check when done.
struct RoundTick: View {
    let done: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ZStack {
            Circle()
                .stroke(palette.ink, lineWidth: 2)
            if done {
                Circle()
                    .fill(palette.ink)
                Image(systemName: "checkmark")
                    .scaledFont(11, weight: .semibold)
                    .foregroundStyle(palette.paper)
            }
        }
        .frame(width: 22, height: 22)
    }
}

/// The four areas to choose from: a tap picks one, a second tap lets it go. Picked, it is the solid area colour.
struct AreaChips: View {
    @Binding var area: String?
    let id: (String) -> String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2))
            : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        layout {
            ForEach(SmallTaskRules.areas, id: \.self) { name in
                let colour = SmallTaskRules.colour(of: name), on = area == name
                Button {
                    withAnimation(Motion.press(reduceMotion)) { area = on ? nil : name }
                } label: {
                    Text(name.titled)
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(on ? colour.ink(palette) : palette.ink)
                        .padding(.horizontal, Tokens.Space.s2)
                        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                        .background(Capsule().fill(on ? colour.fill(palette) : palette.ink.opacity(Tokens.Alpha.wash)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(id(name))
            }
        }
    }
}

/// An area as a tag: the area colour at 15% over the paper, the text the area colour mixed
/// with ink (45% area).
struct AreaTag: View {
    let area: String
    @Environment(\.colorScheme) private var scheme

    static func textColour(_ colour: BlockArea, _ palette: Tokens.Palette) -> Color {
        colour.fill(palette).mix(with: palette.ink, by: 1 - Tokens.Alpha.tagInk)
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let colour = SmallTaskRules.colour(of: area)
        Text(area)
            .scaledFont(Tokens.Text.xs, weight: .semibold)
            .foregroundStyle(AreaTag.textColour(colour, palette))
            .padding(.horizontal, Tokens.Space.s2)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                .fill(colour.fill(palette).opacity(Tokens.Alpha.tag)))
    }
}
