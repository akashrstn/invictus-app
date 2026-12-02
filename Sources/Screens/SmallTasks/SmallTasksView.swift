import SwiftUI
import SwiftData

/// Small tasks, opened from the foot line on Today. At the top a field and the four area chips
/// with Add (dimmed until there is a title and an area); below, the open tasks grouped in one
/// card, flagged ones ("5 days") first, then the oldest. A round tick fades the row and strikes
/// it through; the menu on a row drops it, and the row goes.
struct SmallTasksView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @Query private var smallTasks: [SmallTask]

    @State private var title: String
    @State private var area: String?
    /// Ticked on this screen: they stay on the list, faded and struck through, until it closes.
    @State private var tickedHere: Set<String> = []
    @FocusState private var titleFocused: Bool

    /// A fixed moment for snapshots; nil follows the clock.
    private let fixedNow: Date?

    /// `title` and `area` are for previews and snapshots; the screen opens empty.
    init(now: Date? = nil, title: String = "", area: String? = nil) {
        self.fixedNow = now
        _title = State(initialValue: title)
        _area = State(initialValue: area)
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var today: String { DayKey.key(for: fixedNow ?? Date()) }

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
                Text("Small tasks")
                    .font(.display(Tokens.Text.xxl))
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.smalltasks")
                addSection
                list
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }

    // MARK: - Add

    private var canAdd: Bool { SmallTaskRules.canAdd(title: title, area: area) }

    private var addSection: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            titleField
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
                Text(title.isEmpty ? "New small task" : title)
                    .foregroundStyle(title.isEmpty ? palette.muted : palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("New small task", text: $title)
                    .foregroundStyle(palette.ink)
                    .submitLabel(.done)
                    .focused($titleFocused)
                    .onSubmit { titleFocused = false }
                    .accessibilityIdentifier("smalltasks.title")
            }
        }
        .font(.system(size: Tokens.Text.md))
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
                .font(.system(size: Tokens.Text.sm, weight: .semibold))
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
        guard canAdd else { return }
        let made = actions?.add(title: title, area: area)
        if made != nil {
            title = ""
            area = nil
            titleFocused = false
        }
    }

    // MARK: - List

    @ViewBuilder
    private var list: some View {
        let tasks = shown
        if tasks.isEmpty {
            Text("Nothing waiting")
                .font(.system(size: Tokens.Text.md))
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("smalltasks.empty")
        } else {
            VStack(spacing: 0) {
                ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                    if index > 0 {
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
        }
    }

    private func row(_ task: SmallTask) -> some View {
        let done = task.state == SmallTask.stateDone
        let flagged = SmallTaskRules.isFlagged(task, today: today)
        return HStack(alignment: .center, spacing: Tokens.Space.s3) {
            Button { tick(task) } label: {
                RoundTick(done: done)
                    .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(done)
            .padding(.leading, Tokens.Space.s4 - (Tokens.Size.target - 22) / 2)
            .padding(.trailing, -(Tokens.Size.target - 22) / 2)
            .accessibilityLabel(task.title)
            .accessibilityValue(done ? "done" : "open")
            .accessibilityIdentifier("smalltask.\(task.id).tick")

            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                Text(task.title)
                    .font(.system(size: Tokens.Text.md, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .strikethrough(done, color: palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Tokens.Space.s2) {
                    AreaTag(area: task.area)
                    if flagged {
                        WarningChip(text: "5 days")
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("Waiting 5 days or more")
                            .accessibilityIdentifier("smalltask.\(task.id).flag")
                    }
                }
            }
            .padding(.vertical, Tokens.Space.s3)
            Spacer(minLength: 0)
            moreMenu(task)
        }
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.control, alignment: .leading)
        .opacity(done ? Tokens.Alpha.disabled : 1)
        .transition(.opacity)
    }

    /// The row's menu: Drop.
    @ViewBuilder
    private func moreMenu(_ task: SmallTask) -> some View {
        let icon = Image(systemName: "ellipsis")
            .font(.system(size: Tokens.Text.md, weight: .semibold))
            .foregroundStyle(palette.muted)
            .frame(width: Tokens.Size.target, height: Tokens.Size.target)
            .contentShape(Rectangle())
        if isSnapshot {
            icon
                .padding(.trailing, Tokens.Space.s2)
        } else {
            Menu {
                Button("Drop", role: .destructive) { drop(task) }
            } label: {
                icon
            }
            .padding(.trailing, Tokens.Space.s2)
            .accessibilityLabel("More for \(task.title)")
            .accessibilityIdentifier("smalltask.\(task.id).menu")
        }
    }

    private func tick(_ task: SmallTask) {
        guard task.state == SmallTask.stateOpen else { return }
        let id = task.id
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
                    .font(.system(size: 11, weight: .bold))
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
            .font(.system(size: Tokens.Text.xs, weight: .semibold))
            .foregroundStyle(AreaTag.textColour(colour, palette))
            .padding(.horizontal, Tokens.Space.s2)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                .fill(colour.fill(palette).opacity(Tokens.Alpha.tag)))
    }
}
