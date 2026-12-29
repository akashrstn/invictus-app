import SwiftUI

/// The boards, each with how much is open on it.
struct BoardsPage: View {
    let planner: PlannerStore
    let onOpen: (PlannerRows.Board) -> Void

    var body: some View {
        let rows = planner.rows
        let boards = rows.openBoards
        PlanPage(title: "Boards", id: "screen.boards") {
        } content: {
            if boards.isEmpty { EmptyLine(text: "No boards yet. They are made on the laptop.", id: "boards.empty") }
            VStack(spacing: Tokens.Space.s2) {
                ForEach(boards) { board in
                    let cards = rows.cards(of: board.id).filter { !$0.isDone }
                    BoardRow(board: board, open: cards.count, doing: cards.filter { $0.col == "doing" }.count) { onOpen(board) }
                }
            }
        }
    }
}

private struct BoardRow: View {
    let board: PlannerRows.Board
    let open: Int
    let doing: Int
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let area = Block.areaFor(kind: "", linkType: nil, board: board.id)
        let ink = area == .neutral ? palette.ink : area.ink(palette)
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(board.title)
                        .scaledFont(Tokens.Text.lg, weight: .semibold)
                    Text(doing == 0 ? "\(open) to Do" : "\(open) to Do, \(doing) Started")
                        .scaledFont(Tokens.Text.sm, digits: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ink)
            .padding(Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .card(fill: area == .neutral ? palette.paper3 : area.fill(palette))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("board.\(board.id)")
    }
}

/// One board, part by part: what is under way, what waits, and what is done folded away.
struct BoardPage: View {
    let planner: PlannerStore
    let boardId: String

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var card: CardDraft?
    @State private var openedDone: Set<String> = []

    /// A long list of finished cards shows this many.
    private static let mostDone = 20

    var body: some View {
        let rows = planner.rows
        let groups = rows.groups(of: boardId)
        PlanPage(title: rows.boards[boardId]?.title ?? "Board", id: "screen.board") {
        } content: {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                    if let lane = group.lane {
                        GroupHeading(text: lane.title, detail: group.open.isEmpty ? "" : "\(group.open.count) to Do")
                    } else if groups.count > 1 {
                        GroupHeading(text: "Everything Else")
                    }
                    if !group.open.isEmpty { list(group.open, rows: rows) }
                    addButton(lane: group.lane)
                    if !group.done.isEmpty { done(group, rows: rows) }
                }
            }
        }
        .sheet(item: $card) { draft in
            CardForm(draft: draft, planner: planner)
                .environment(model)
                .presentationDragIndicator(.visible)
        }
    }

    private func list(_ cards: [PlannerRows.Card], rows: PlannerRows) -> some View {
        RowGroup(items: cards, divider: Tokens.Space.s4 + 22 + Tokens.Space.s3) { item in
            CardRow(card: item, steps: rows.steps(ofCard: item.id), canGoUp: rows.topRank(for: item) != nil,
                    onTick: {
                        Haptics.play(item.isDone ? .undo : .done)
                        withAnimation(Motion.state(reduceMotion)) { model.toggle(item) }
                    },
                    onOpen: { card = CardDraft(item) },
                    onTop: { withAnimation(Motion.settle(reduceMotion)) { model.moveToTop(item, in: rows) } },
                    onDelete: { withAnimation(Motion.state(reduceMotion)) { model.delete(item) } })
        }
    }

    private func addButton(lane: PlannerRows.Lane?) -> some View {
        Button { card = CardDraft(board: boardId, lane: lane?.id) } label: {
            HStack(spacing: Tokens.Space.s2) {
                Image(systemName: "plus")
                Text("Add a Card")
                Spacer(minLength: 0)
            }
            .scaledFont(Tokens.Text.md, weight: .medium)
            .foregroundStyle(Tokens.Palette.for(scheme).muted)
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("board.add.\(lane?.id ?? "none")")
    }

    @ViewBuilder
    private func done(_ group: PlannerRows.Group, rows: PlannerRows) -> some View {
        let isOpen = openedDone.contains(group.id)
        Button {
            withAnimation(Motion.state(reduceMotion)) {
                if isOpen { openedDone.remove(group.id) } else { openedDone.insert(group.id) }
            }
        } label: {
            HStack(spacing: Tokens.Space.s2) {
                Text("\(group.done.count) Done")
                    .scaledFont(Tokens.Text.sm, weight: .medium, digits: true)
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Tokens.Palette.for(scheme).muted)
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("board.done.\(group.lane?.id ?? "none")")
        if isOpen { list(Array(group.done.prefix(BoardPage.mostDone)), rows: rows) }
    }
}

struct CardRow: View {
    let card: PlannerRows.Card
    let steps: [PlannerRows.Step]
    let canGoUp: Bool
    let onTick: () -> Void
    let onOpen: () -> Void
    let onTop: () -> Void
    let onDelete: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot

    private var detail: String {
        var parts: [String] = []
        if card.col == "doing" { parts.append("Started") }
        if let minutes = card.minutes { parts.append(TimelineLayout.durationText(minutes: minutes)) }
        if !steps.isEmpty { parts.append("\(steps.filter { $0.doneAt != nil }.count) of \(steps.count) Steps") }
        if card.recur != nil { parts.append("Repeats") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: 0) {
            Button(action: onTick) {
                RoundTick(done: card.isDone)
                    .frame(width: Tokens.Size.target + Tokens.Space.s3, height: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(card.title)
            .accessibilityValue(card.isDone ? "done" : "open")
            .accessibilityIdentifier("card.\(card.id).tick")
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(card.isDone ? palette.muted : palette.ink)
                        .strikethrough(card.isDone, color: palette.muted)
                    if !detail.isEmpty {
                        Text(detail)
                            .scaledFont(Tokens.Text.sm, digits: true)
                            .foregroundStyle(palette.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, Tokens.Space.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("card.\(card.id).open")
            menu(palette)
        }
    }

    @ViewBuilder
    private func menu(_ palette: Tokens.Palette) -> some View {
        let icon = Image(systemName: "ellipsis")
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(palette.muted)
            .frame(width: Tokens.Size.target, height: Tokens.Size.target)
            .contentShape(Rectangle())
        if isSnapshot {
            icon
        } else {
            Menu {
                if canGoUp { Button("Move to the Top", action: onTop) }
                Button("Change", action: onOpen)
                Button("Delete", role: .destructive, action: onDelete)
            } label: { icon }
                .accessibilityLabel("More for \(card.title)")
                .accessibilityIdentifier("card.\(card.id).menu")
        }
    }
}

/// Add or change a card. Its steps are ticked, added and taken off at once, without Save.
struct CardForm: View {
    @State private var draft: CardDraft
    @State private var step = ""
    private let planner: PlannerStore
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(draft: CardDraft, planner: PlannerStore) {
        _draft = State(initialValue: draft)
        self.planner = planner
    }

    static let lengths: [Int?] = [nil, 15, 30, 45, 60, 90, 120]
    static let columns = ["todo", "doing", "done"]

    static func columnTitle(_ col: String) -> String {
        switch col {
        case "doing": return "Started"
        case "done": return "Done"
        default: return "To Do"
        }
    }

    /// The one it has already keeps its chip.
    private var lengths: [Int?] {
        CardForm.lengths.contains(draft.minutes) ? CardForm.lengths
            : CardForm.lengths + [draft.minutes]
    }

    private var repeats: [String?] {
        let usual: [String?] = [nil, "days:1", "weekly", "days:14"]
        guard let own = draft.original?.recur, !usual.contains(own) else { return usual }
        return usual + [own]
    }

    static func repeatTitle(_ recur: String?) -> String {
        guard let recur else { return "Never" }
        if recur == "weekly" { return "Every Week" }
        guard let days = Int(recur.dropFirst("days:".count)) else { return "Repeats" }
        return days == 1 ? "Every Day" : "Every \(days) Days"
    }

    var body: some View {
        PlanForm(title: draft.isNew ? "New Card" : "Change Card", id: "screen.card", problem: draft.problem, onSave: {
            Haptics.play(.done)
            model.save(draft)
            dismiss()
        }, onDelete: draft.isNew ? nil : { delete() }) {
            FormText(prompt: "What It Is", text: $draft.title, id: "card.title")
            FormPart(title: "Where It Is") {
                ChipRow(values: CardForm.columns, title: CardForm.columnTitle, id: { "card.col.\($0)" }, chosen: $draft.col)
            }
            PlaceField(title: "Board", places: places, chosen: place, none: "None", id: "card.place")
                .modifier(FormCard())
            FormPart(title: "How Long") {
                ChipRow(values: lengths, title: { $0.map { TimelineLayout.durationText(minutes: $0) } ?? "Not Set" },
                        id: { "card.minutes.\($0 ?? 0)" }, chosen: $draft.minutes)
            }
            FormPart(title: "Repeats") {
                ChipRow(values: repeats, title: CardForm.repeatTitle, id: { "card.repeat.\($0 ?? "never")" }, chosen: $draft.recur)
            }
            if !draft.isNew { steps }
        }
    }

    private func delete() {
        if let card = draft.original { model.delete(card) }
        dismiss()
    }

    // MARK: Where it goes

    /// Every board and part, as "board|part".
    private var places: [PlaceField.Place] {
        let rows = planner.rows
        return rows.openBoards.flatMap { board -> [PlaceField.Place] in
            let lanes = rows.lanes(of: board.id).map { PlaceField.Place(id: "\(board.id)|\($0.id)", title: $0.title, group: board.title) }
            return [PlaceField.Place(id: board.id + "|", title: board.title, group: board.title)] + lanes
        }
    }

    private var place: Binding<String?> {
        Binding(get: { "\(draft.board)|\(draft.lane ?? "")" }, set: { chosen in
            guard let parts = chosen?.split(separator: "|", omittingEmptySubsequences: false).map(String.init), parts.count == 2 else { return }
            draft.board = parts[0]
            draft.lane = parts[1].isEmpty ? nil : parts[1]
        })
    }

    // MARK: Steps

    @ViewBuilder
    private var steps: some View {
        let palette = Tokens.Palette.for(scheme)
        let list = planner.rows.steps(ofCard: draft.id)
        FormPart(title: "Steps") {
            if !list.isEmpty {
                RowGroup(items: list, divider: Tokens.Space.s4 + 22 + Tokens.Space.s3) { item in
                    HStack(spacing: 0) {
                        Button { tick(item) } label: {
                            HStack(spacing: 0) {
                                RoundTick(done: item.doneAt != nil)
                                    .frame(width: Tokens.Size.target + Tokens.Space.s3, height: Tokens.Size.target)
                                Text(item.title)
                                    .scaledFont(Tokens.Text.md)
                                    .foregroundStyle(item.doneAt == nil ? palette.ink : palette.muted)
                                    .strikethrough(item.doneAt != nil, color: palette.muted)
                                    .multilineTextAlignment(.leading)
                                    .padding(.vertical, Tokens.Space.s2)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                        .accessibilityValue(item.doneAt == nil ? "open" : "done")
                        .accessibilityIdentifier("step.\(item.id)")
                        Button { remove(item) } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.muted)
                                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(item.title)")
                    }
                }
            }
            HStack(spacing: Tokens.Space.s2) {
                FormText(prompt: "New Step", text: $step, id: "card.step")
                    .onSubmit(addStep)
                RoundButton(symbol: "plus", label: "Add the Step", id: "card.step.add", action: addStep)
                    .disabled(SmallTaskRules.cleanTitle(step).isEmpty)
            }
        }
    }

    private func tick(_ item: PlannerRows.Step) {
        Haptics.play(item.doneAt == nil ? .done : .undo)
        model.change([.planner(item.doneAt == nil ? "tick_step" : "untick_step", item.id)], about: item.id)
    }

    private func remove(_ item: PlannerRows.Step) {
        withAnimation(Motion.state(reduceMotion)) {
            model.change([.planner("delete_step", item.id)], about: item.id, say: "\(PlannerWords.quoted(item.title)) is deleted.") { _ in
                [.planner("restore_step", item.id)]
            }
        }
    }

    private func addStep() {
        let title = SmallTaskRules.cleanTitle(step)
        guard !title.isEmpty else { return }
        withAnimation(Motion.state(reduceMotion)) {
            model.change([.planner("add_step", UUID().uuidString.lowercased(), ["chunk_id": draft.id, "title": title])], about: draft.id)
        }
        step = ""
    }
}
