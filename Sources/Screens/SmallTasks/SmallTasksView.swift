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
    @Query private var syncStates: [SyncState]

    @State private var title: String
    @State private var area: String?
    @State private var selectedList: PlannerTaskList
    /// Ticked on this screen: they stay on the list, faded and struck through, until it closes.
    @State private var tickedHere: Set<String> = []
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
    private var fieldPrompt: String { plannerMode ? "New task" : "New small task" }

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
                Text(plannerMode ? "Tasks" : "Small tasks")
                    .scaledDisplay(Tokens.Text.xxl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(plannerMode ? "screen.tasks" : "screen.smalltasks")
                if plannerMode { listPicker }
                addSection
                if plannerMode {
                    let groups = PlannerTaskRules.grouped(plannerTasks)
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
                VStack(spacing: Tokens.Space.s2) {
                    HStack(spacing: Tokens.Space.s2) {
                        areaChip(SmallTaskRules.areas[0])
                        areaChip(SmallTaskRules.areas[1])
                    }
                    HStack(spacing: Tokens.Space.s2) {
                        areaChip(SmallTaskRules.areas[2])
                        areaChip(SmallTaskRules.areas[3])
                    }
                }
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
                    .onSubmit { titleFocused = false }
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
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
            .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
    }

    /// One of the four areas. Selected it is the solid area colour; otherwise the tag tint.
    private func areaChip(_ name: String) -> some View {
        let colour = SmallTaskRules.colour(of: name)
        let selected = area == name
        return Button {
            withAnimation(animation) {
                area = selected ? nil : name
            }
        } label: {
            Text(name)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(selected ? colour.ink(palette) : AreaTag.textColour(colour, palette))
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                    .fill(selected ? colour.fill(palette) : colour.fill(palette).opacity(Tokens.Alpha.tag)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("smalltasks.area." + name.lowercased().replacingOccurrences(of: " ", with: "-"))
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
                        Rectangle()
                            .fill(palette.ink.opacity(Tokens.Alpha.rule))
                            .frame(height: 1)
                            .padding(.leading, Tokens.Space.s4 + 22 + Tokens.Space.s3)
                    }
                    row(task)
                }
            }
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2))
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
        } else {
            Text("Nothing waiting")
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
            flagged: false, deleteTitle: "Delete", onTick: {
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
                     flagged: Bool, deleteTitle: String, onTick: @escaping () -> Void,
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
                    .foregroundStyle(palette.ink)
                    .strikethrough(done, color: palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let area {
                    HStack(spacing: Tokens.Space.s2) {
                        AreaTag(area: area)
                        if flagged {
                            WarningChip(text: "5 days")
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel("Waiting 5 days or more")
                                .accessibilityIdentifier(identifier + ".flag")
                        }
                    }
                }
            }
            .padding(.vertical, Tokens.Space.s3)
            Spacer(minLength: 0)
            moreMenu(title: title, identifier: identifier, deleteTitle: deleteTitle, onDelete: onDelete)
        }
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.control, alignment: .leading)
        .opacity(done ? Tokens.Alpha.disabled : 1)
        .transition(.opacity)
    }

    @ViewBuilder
    private func moreMenu(title: String, identifier: String, deleteTitle: String,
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
                    .scaledFont(11, weight: .bold)
                    .foregroundStyle(palette.paper)
            }
        }
        .frame(width: 22, height: 22)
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
