import SwiftUI
import UIKit

/// The open day's to-dos with no time, under the card that leads Today: two of them, "N More", and one
/// quiet line that turns into a field where it stands.
struct DayActionsSection: View {
    let day: String
    let tasks: [PlannerTask]

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft: DayActionDraft
    @State private var edit: DayActionEdit?
    @State private var expanded = false
    /// Ticked here a moment ago: they keep their place until their Undo has gone.
    @State private var held: Set<String> = []
    /// Added since the field opened: in sight, also past the first two.
    @State private var fresh: Set<String> = []
    @State private var letGo: Task<Void, Never>?
    @State private var focusing: Task<Void, Never>?
    /// Goes up each time a field has to come back into sight: only that one, as both can be open.
    @State private var sightTurns: [DayActionField.Place: Int] = [:]
    @FocusState private var typing: DayActionField.Place?

    init(day: String, tasks: [PlannerTask]) {
        self.day = day
        self.tasks = tasks
        _draft = State(initialValue: DayActionDraft(saved: UserDefaults.standard.string(forKey: DayActionDraft.key) ?? ""))
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    private var rows: [DayActionRow] {
        var held = held
        if let edit { held.insert(edit.id) }
        return DayActions.rows(tasks, day: day, held: held)
    }

    private func inSight(_ rows: [DayActionRow]) -> [DayActionRow] {
        var keeping = fresh
        if let edit { keeping.insert(edit.id) }
        return DayActions.shown(rows, expanded: expanded, keeping: keeping)
    }

    var body: some View {
        let all = rows
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            if !all.isEmpty { rowsCard(all) }
            if draft.isOpen { addField } else { addLine }
        }
        .onChange(of: draft.words) { _, typed in wordsChanged(typed) }
        .onChange(of: typing) { old, new in
            if old == .add, new != .add { closeIfLeft() }
        }
        .onChange(of: model.undo.toasts) { _, _ in letGoIfDone() }
        .onChange(of: edit.map { edit in all.contains { $0.id == edit.id } }) { _, isThere in
            if isThere == false { keepWords() }
        }
        .onChange(of: day) { _, _ in
            held = []
            fresh = []
        }
    }

    // MARK: - Rows

    private func rowsCard(_ rows: [DayActionRow]) -> some View {
        let shown = inSight(rows)
        return VStack(spacing: 0) {
            ForEach(shown) { row in
                if row.id != shown.first?.id {
                    RowDivider(leading: Tokens.Space.s4 + 22 + Tokens.Space.s3)
                }
                line(row)
            }
            if rows.count > DayActions.first { moreButton(hidden: rows.count - shown.count) }
        }
        .card(fill: palette.paper3)
    }

    @ViewBuilder
    private func line(_ row: DayActionRow) -> some View {
        if edit?.id == row.id {
            editField
        } else {
            DayActionLine(row: row, onTick: { tick(row) }, onEdit: { startEdit(row) },
                          onMove: row.from == nil ? nil : { moveToToday(row) }, onDelete: { delete(row) })
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func moreButton(hidden: Int) -> some View {
        if hidden > 0 || expanded {
            RowDivider()
            Button {
                withAnimation(Motion.state(reduceMotion)) { expanded.toggle() }
            } label: {
                Text(expanded ? "Show Less" : "\(hidden) More")
                    .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                    .foregroundStyle(palette.muted)
                    .padding(.horizontal, Tokens.Space.s4)
                    .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dayactions.more")
        }
    }

    // MARK: - The field

    private var addLine: some View {
        Button(action: openAdd) {
            HStack(spacing: Tokens.Space.s2) {
                Image(systemName: "plus")
                    .accessibilityHidden(true)
                Text("Add to Today")
                    .multilineTextAlignment(.leading)
            }
            .scaledFont(Tokens.Text.md, weight: .medium)
            .foregroundStyle(palette.muted)
            .padding(.horizontal, Tokens.Space.s1)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dayactions.add")
    }

    private var addField: some View {
        DayActionField(words: $draft.words, place: .add, problem: draft.problem, saveTitle: "Add",
                       typing: $typing, sightTurn: sightTurns[.add, default: 0], onSave: add, onCancel: cancelAdd)
    }

    private var editField: some View {
        let words = Binding(get: { edit?.words ?? "" }, set: { edit?.words = $0 })
        return DayActionField(words: words, place: .edit, problem: edit?.problem, saveTitle: "Save",
                              typing: $typing, sightTurn: sightTurns[.edit, default: 0],
                              onSave: { _ = saveEdit() }, onCancel: closeEdit)
            .padding(Tokens.Space.s2)
    }

    private func openAdd() {
        withAnimation(Motion.state(reduceMotion)) { draft.isOpen = true }
        focus(.add)
    }

    private func wordsChanged(_ typed: String) {
        UserDefaults.standard.set(typed, forKey: DayActionDraft.key)
        if !typed.isEmpty { draft.problem = nil }
    }

    private func add() {
        let typed = draft.words
        guard let title = draft.submit() else { return closeAdd() }
        let id = UUID().uuidString.lowercased()
        var saved = false
        withAnimation(Motion.state(reduceMotion)) {
            fresh.insert(id)
            saved = model.saveDayAction(.addTask(id: id, list: .todo, title: title, dueDay: day), about: id)
        }
        if saved {
            AccessibilityNotification.Announcement("\(title) is added.").post()
        } else {
            draft.putBack(typed)
            failed(DayActionDraft.notSaved)
        }
        focus(.add)
    }

    private func cancelAdd() {
        draft.words = ""
        closeAdd()
    }

    private func closeAdd() {
        // Not the keyboard of a row he has gone on to rename.
        if typing != .edit {
            focusing?.cancel()
            typing = nil
        }
        withAnimation(Motion.state(reduceMotion)) {
            draft.isOpen = false
            draft.problem = nil
            fresh = []
        }
    }

    /// He went elsewhere with nothing typed: back to the quiet line. Words stay where they are.
    private func closeIfLeft() {
        Task { @MainActor in
            // Return lets the field go for a moment, and it is taken straight back.
            try? await Task.sleep(for: .milliseconds(800))
            if typing != .add, draft.isOpen, draft.isEmpty { closeAdd() }
        }
    }

    /// Puts the keyboard on a field. Asked again a little later: a field that has just been put in, a
    /// closing menu and Return itself each let go of it.
    private func focus(_ place: DayActionField.Place) {
        typing = place
        sightTurns[place, default: 0] += 1
        focusing?.cancel()
        focusing = Task { @MainActor in
            for wait in [60, 440] {
                try? await Task.sleep(for: .milliseconds(wait))
                let isThere = place == .add ? draft.isOpen : edit != nil
                guard !Task.isCancelled, isThere else { return }
                if typing != place { typing = place }
            }
        }
    }

    // MARK: - Changes

    private func tick(_ row: DayActionRow) {
        let title = PlannerWords.quoted(row.title)
        let done = ActionDraft.tickTask(row.id), open = ActionDraft.untickTask(row.id)
        var saved = false
        withAnimation(Motion.press(reduceMotion)) {
            held.insert(row.id)
            saved = row.isDone ? model.saveDayAction(open, about: row.id, say: "\(title) is open again.", undo: done)
                : model.saveDayAction(done, about: row.id, say: "\(title) is done.", undo: open)
        }
        if saved { Haptics.play(row.isDone ? .undo : .done) } else { failed("The phone couldn't save that. Try it again.") }
        letGoLater()
    }

    /// Once he has ticked nothing for as long as an Undo lasts, and no Undo of theirs is left, the ticked ones
    /// go, all at once: a row never moves up under a finger that is ticking the next.
    private func letGoLater() {
        letGo?.cancel()
        let lasts: Duration = UIAccessibility.isVoiceOverRunning ? .seconds(20) : .seconds(6)
        letGo = Task { @MainActor in
            try? await Task.sleep(for: lasts)
            guard !Task.isCancelled else { return }
            letGo = nil
            letGoIfDone()
        }
    }

    private func letGoIfDone() {
        let still = DayActions.stillHeld(held, isBusy: letGo != nil) { model.undo.toast(about: $0) != nil }
        if still != held { withAnimation(Motion.state(reduceMotion)) { held = still } }
    }

    private func startEdit(_ row: DayActionRow) {
        // The words of the one he was on are kept first.
        if edit != nil, !saveEdit() { return }
        edit = DayActionEdit(id: row.id, opened: row.title, words: row.title)
        focus(.edit)
    }

    /// False when it could not be saved: the words stay in the field.
    private func saveEdit() -> Bool {
        guard let words = edit?.words, let task = tasks.first(where: { $0.id == edit?.id }) else {
            closeEdit()
            return true
        }
        var change = TaskDraft(task)
        change.title = words
        // Nothing typed, or nothing different: it keeps its name.
        if change.problem == nil, !change.changes.isEmpty {
            let line = "\(PlannerWords.quoted(words)) is changed."
            guard model.saveDayAction(.editTask(task.id, change.changes.json), about: task.id, say: line,
                                      undo: .editTask(task.id, change.restoring.json)) else {
                edit?.problem = DayActionDraft.notSaved
                failed(DayActionDraft.notSaved)
                return false
            }
        }
        closeEdit()
        return true
    }

    /// The row he was renaming was deleted or moved off today elsewhere: new words go to the add field.
    private func keepWords() {
        guard let gone = edit else { return }
        let was = tasks.first { $0.id == gone.id }?.title
        closeEdit()
        guard gone.words != gone.opened, gone.words != was, !SmallTaskRules.cleanTitle(gone.words).isEmpty else { return }
        draft.words = SmallTaskRules.limited(draft.isEmpty ? gone.words : draft.words + " " + gone.words)
        draft.isOpen = true
        failed("\(PlannerWords.quoted(gone.opened)) was taken off today somewhere else. Your words are under Add to Today.")
    }

    private func closeEdit() {
        focusing?.cancel()
        if typing == .edit { typing = nil }
        withAnimation(Motion.state(reduceMotion)) { edit = nil }
    }

    private func moveToToday(_ row: DayActionRow) {
        guard let task = tasks.first(where: { $0.id == row.id }) else { return }
        var change = TaskDraft(task)
        change.day = day
        let line = "\(PlannerWords.quoted(row.title)) is moved to today."
        perform(.editTask(row.id, change.changes.json), about: row.id, say: line,
                undo: .editTask(row.id, change.restoring.json))
    }

    private func delete(_ row: DayActionRow) {
        perform(.deleteTask(row.id), about: row.id, say: "\(PlannerWords.quoted(row.title)) is deleted.",
                undo: .restoreTask(row.id))
    }

    private func perform(_ change: ActionDraft, about id: String, say line: String, undo back: ActionDraft) {
        var saved = false
        withAnimation(Motion.state(reduceMotion)) {
            saved = model.saveDayAction(change, about: id, say: line, undo: back)
        }
        if saved { Haptics.play(.drop) } else { failed("The phone couldn't save that. Try it again.") }
    }

    /// Said in the field when there is one, else at the foot of the screen.
    private func failed(_ line: String) {
        Haptics.play(.error)
        if line == DayActionDraft.notSaved {
            AccessibilityNotification.Announcement(line).post()
        } else {
            model.undo.show(line, isInfo: true)
        }
    }
}

/// One row: the circle ticks, a tap on the words changes them, and a hold gives the rest. VoiceOver reads the circle as the whole row.
private struct DayActionLine: View {
    let row: DayActionRow
    let onTick: () -> Void
    let onEdit: () -> Void
    let onMove: (() -> Void)?
    let onDelete: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var spoken: String {
        let state = row.isDone ? "Done" : "Not Done"
        return row.from.map { state + ", " + $0 } ?? state
    }

    var body: some View {
        HStack(alignment: .center, spacing: Tokens.Space.s3) {
            circle
            HStack(spacing: 0) {
                words
                Spacer(minLength: 0)
            }
            .frame(minHeight: Tokens.Size.control)
            .contentShape(Rectangle())
            .onTapGesture(perform: onEdit)
            .accessibilityHidden(true)
        }
        .padding(.trailing, Tokens.Space.s4)
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.control, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu { choices }
    }

    private var circle: some View {
        Button(action: onTick) {
            RoundTick(done: row.isDone)
                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, Tokens.Space.s4 - (Tokens.Size.target - 22) / 2)
        .padding(.trailing, -(Tokens.Size.target - 22) / 2)
        .accessibilityLabel(row.title)
        .accessibilityValue(spoken)
        .accessibilityActions { choices }
        .accessibilityIdentifier("dayaction.\(row.id).tick")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.title)
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(row.isDone ? palette.muted : palette.ink)
                .strikethrough(row.isDone, color: palette.muted)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if let from = row.from {
                Text(from)
                    .scaledFont(Tokens.Text.sm, digits: true)
                    .foregroundStyle(palette.muted)
            }
        }
        .padding(.vertical, Tokens.Space.s2)
    }

    @ViewBuilder
    private var choices: some View {
        Button("Edit", action: onEdit)
        if let onMove { Button("Move to Today", action: onMove) }
        Button("Delete", role: .destructive, action: onDelete)
    }
}

/// The words, with Cancel and, once there are any, Add or Save under them.
struct DayActionField: View {
    enum Place: String, Hashable { case add, edit }

    @Binding var words: String
    let place: Place
    let problem: String?
    let saveTitle: String
    let typing: FocusState<Place?>.Binding
    let sightTurn: Int
    let onSave: () -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            field
            if let problem {
                Text(problem)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(Tokens.warningText(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("dayactions.problem")
            }
            buttons
        }
        .background(StaysInSight(turn: sightTurn))
    }

    private var field: some View {
        TextField(place == .add ? "Add to Today" : "Name", text: $words)
            .foregroundStyle(palette.ink)
            .scaledFont(Tokens.Text.md)
            .submitLabel(place == .add ? .next : .done)
            .focused(typing, equals: place)
            .onSubmit(onSave)
            .onChange(of: words) { _, typed in
                let kept = SmallTaskRules.limited(typed)
                if kept != typed { words = kept }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .frame(minHeight: Tokens.Size.control)
            .card(fill: palette.paper3)
            .accessibilityIdentifier("dayactions.\(place.rawValue).field")
    }

    private var buttons: some View {
        HStack(spacing: Tokens.Space.s4) {
            Button("Cancel", action: onCancel)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("dayactions.\(place.rawValue).cancel")
            Spacer(minLength: 0)
            if !SmallTaskRules.cleanTitle(words).isEmpty {
                Button(saveTitle, action: onSave)
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("dayactions.\(place.rawValue).save")
            }
        }
        .scaledFont(Tokens.Text.md, weight: .semibold)
        .buttonStyle(TextButtonStyle())
        .padding(.horizontal, Tokens.Space.s1)
    }
}

/// Scrolls the page just far enough to show what this lies behind, each time `turn` changes. A row added
/// above the field pushes it down, and the page follows only when a field takes the keyboard. (A
/// ScrollViewReader round Today got the UI tests stuck.)
private struct StaysInSight: UIViewRepresentable {
    let turn: Int

    final class Coordinator {
        var turn = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard context.coordinator.turn != turn else { return }
        context.coordinator.turn = turn
        Task { @MainActor [weak view] in
            // Once the new row is laid out and the keyboard is up.
            try? await Task.sleep(for: .milliseconds(400))
            guard let view, view.window != nil else { return }
            var above = view.superview
            while let current = above, !(current is UIScrollView) { above = current.superview }
            guard let page = above as? UIScrollView else { return }
            let place = view.convert(view.bounds, to: page).insetBy(dx: 0, dy: -Tokens.Space.s2)
            page.scrollRectToVisible(place, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
}
