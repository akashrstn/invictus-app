import SwiftUI

/// Every deadline still open, by day; what is late first and what has no day last.
struct DeadlinesPage: View {
    let planner: PlannerStore
    var today = DayKey.key(for: AppClock.now())

    @Environment(AppModel.self) private var model
    @State private var deadline: DeadlineDraft?
    /// Ticked on this page: they stay, ticked, until it closes.
    @State private var tickedHere: Set<String> = []

    var body: some View {
        let rows = planner.rows
        let shown = rows.deadlines.values.filter { $0.deletedAt == nil && ($0.doneAt == nil || tickedHere.contains($0.id)) }
            .sorted(by: PlannerRows.sooner)
        PlanPage(title: "Deadlines", id: "screen.deadlines") {
            RoundButton(symbol: "plus", label: "Add a Deadline", id: "deadlines.add") { deadline = DeadlineDraft(day: nil) }
        } content: {
            if shown.isEmpty {
                EmptyLine(text: "No deadlines. Add one with the plus above.", id: "deadlines.empty")
            }
            ForEach(DeadlinesPage.groups(shown, today: today)) { group in
                VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                    GroupHeading(text: group.title)
                    RowGroup(items: group.deadlines, divider: Tokens.Space.s4 + 22 + Tokens.Space.s3) { item in
                        DeadlineRowView(deadline: item, today: today, lane: item.laneId.flatMap { rows.lanes[$0]?.title },
                                        onTick: { tick(item) }, onOpen: { deadline = DeadlineDraft(item) })
                    }
                }
            }
        }
        .sheet(item: $deadline) { draft in
            DeadlineForm(draft: draft, rows: rows)
                .environment(model)
                .presentationDragIndicator(.visible)
        }
    }

    private func tick(_ deadline: PlannerRows.Deadline) {
        Haptics.play(deadline.doneAt == nil ? .done : .undo)
        tickedHere.insert(deadline.id)
        model.toggle(deadline)
    }

    struct Group: Identifiable {
        let title: String
        var deadlines: [PlannerRows.Deadline]
        var id: String { title }
    }

    /// Late, this week, later, and no date yet; only the ones that hold something.
    static func groups(_ deadlines: [PlannerRows.Deadline], today: String) -> [Group] {
        let week = CalendarDay(today)?.adding(7).key ?? today
        var groups = ["Late", "Next 7 Days", "Later", "No Date Yet"].map { Group(title: $0, deadlines: []) }
        for deadline in deadlines {
            guard let day = deadline.dueDay else {
                groups[3].deadlines.append(deadline)
                continue
            }
            groups[day < today ? 0 : day < week ? 1 : 2].deadlines.append(deadline)
        }
        return groups.filter { !$0.deadlines.isEmpty }
    }
}

struct DeadlineRowView: View {
    let deadline: PlannerRows.Deadline
    let today: String
    let lane: String?
    let onTick: () -> Void
    let onOpen: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let done = deadline.doneAt != nil
        let when = deadline.dueDay.map { [PlannerWords.near($0, today: today), deadline.dueTime].compactMap { $0 }.joined(separator: ", ") }
        HStack(spacing: 0) {
            Button(action: onTick) {
                RoundTick(done: done)
                    .frame(width: Tokens.Size.target + Tokens.Space.s3, height: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(deadline.title)
            .accessibilityValue(done ? "done" : "open")
            .accessibilityIdentifier("deadline.\(deadline.id).tick")
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(deadline.title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(done ? palette.muted : palette.ink)
                        .strikethrough(done, color: palette.muted)
                    let detail = [when, lane].compactMap { $0 }.joined(separator: " · ")
                    if !detail.isEmpty {
                        Text(detail)
                            .scaledFont(Tokens.Text.sm, digits: true)
                            .foregroundStyle(palette.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, Tokens.Space.s3)
                .padding(.trailing, Tokens.Space.s4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("deadline.\(deadline.id).open")
        }
    }
}

/// Add or change a deadline.
struct DeadlineForm: View {
    @State private var draft: DeadlineDraft
    private let rows: PlannerRows
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(draft: DeadlineDraft, rows: PlannerRows) {
        _draft = State(initialValue: draft)
        self.rows = rows
    }

    var body: some View {
        PlanForm(title: draft.isNew ? "New Deadline" : "Change Deadline", id: "screen.deadline", problem: draft.problem, onSave: {
            Haptics.play(.done)
            model.save(draft)
            dismiss()
        }, onDelete: draft.isNew ? nil : { delete() }) {
            FormText(prompt: "What Is Due", text: $draft.title, id: "deadline.title")
            VStack(spacing: 0) {
                FormSwitch(title: "Has a Date", isOn: hasDay.animation(Motion.state(reduceMotion)), id: "deadline.hasDay")
                if let day = draft.day {
                    RowDivider()
                    DayField(title: "Due", day: Binding(get: { day }, set: { draft.day = $0 }), id: "deadline.day")
                    RowDivider()
                    FormSwitch(title: "At a Time", isOn: hasTime.animation(Motion.state(reduceMotion)), id: "deadline.hasTime")
                    if let time = draft.time {
                        RowDivider()
                        TimeField(title: "Time", time: Binding(get: { time }, set: { draft.time = $0 }), id: "deadline.time")
                    }
                }
                if !places.isEmpty {
                    RowDivider()
                    PlaceField(title: "For", places: places, chosen: $draft.lane, none: "Nothing in Particular", id: "deadline.lane")
                }
            }
            .modifier(FormCard())
            if draft.day != nil { ReminderPicker(timed: draft.time != nil, chosen: $draft.remind) }
            FormText(prompt: "Notes", text: $draft.notes, id: "deadline.notes", isLong: true)
        }
    }

    private func delete() {
        if let deadline = draft.original { model.delete(deadline) }
        dismiss()
    }

    private var hasDay: Binding<Bool> {
        Binding(get: { draft.day != nil }, set: { on in
            draft.day = on ? draft.original?.dueDay ?? DayKey.key(for: AppClock.now()) : nil
        })
    }

    private var hasTime: Binding<Bool> {
        Binding(get: { draft.time != nil }, set: { on in draft.time = on ? draft.original?.dueTime ?? "12:00" : nil })
    }

    /// The parts of every board that has them: his modules, on Education.
    private var places: [PlaceField.Place] {
        rows.openBoards.flatMap { board in
            rows.lanes(of: board.id).map { PlaceField.Place(id: $0.id, title: $0.title, group: board.title) }
        }
    }
}

/// A menu of places, grouped by board.
struct PlaceField: View {
    struct Place: Hashable, Identifiable {
        let id: String
        let title: String
        let group: String
    }

    let title: String
    let places: [Place]
    @Binding var chosen: String?
    /// The words for no place.
    let none: String
    let id: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot

    private var groups: [String] {
        places.reduce(into: []) { groups, place in if !groups.contains(place.group) { groups.append(place.group) } }
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let label = Text(places.first { $0.id == chosen }?.title ?? none)
            .scaledFont(Tokens.Text.md)
            .foregroundStyle(palette.muted)
            .multilineTextAlignment(.trailing)
        FormRow(title: title) {
            if isSnapshot {
                label
            } else {
                Menu {
                    Picker(title, selection: $chosen) {
                        Text(none).tag(String?.none)
                    }
                    .pickerStyle(.inline)
                    ForEach(groups, id: \.self) { group in
                        Picker(group, selection: $chosen) {
                            ForEach(places.filter { $0.group == group }) { place in
                                Text(place.title).tag(String?.some(place.id))
                            }
                        }
                        .pickerStyle(.inline)
                    }
                } label: {
                    HStack(spacing: Tokens.Space.s2) {
                        label
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.muted)
                    }
                    .frame(minHeight: Tokens.Size.target)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier(id)
            }
        }
    }
}
