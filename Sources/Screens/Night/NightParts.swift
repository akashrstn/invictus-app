import SwiftUI

/// What is folded under the planning.
enum NightFold: String, CaseIterable, Identifiable {
    case review, extras, inbox

    var id: String { rawValue }

    var title: String {
        switch self {
        case .review: return "Today in Review"
        case .extras: return "Meals and Gym"
        case .inbox: return "Ideas to Sort"
        }
    }
}

/// A free slot he tapped.
struct NightSlot: Identifiable {
    let start: Date
    let end: Date
    var id: Date { start }
}

/// Something waiting to be placed: the next chunk of a board, or an open to-do.
struct NightRow: Identifiable {
    enum Source {
        case chunk(NightChunk)
        case task(String)
    }

    let source: Source
    /// "chunk.<id>" or "task.<id>".
    let id: String
    let title: String
    /// The board, or when the to-do is due; may be empty.
    let detail: String
    let minutes: Int

    init(chunk: NightChunk) {
        source = .chunk(chunk)
        id = "chunk." + chunk.id
        title = chunk.title
        detail = chunk.board.titled
        minutes = chunk.min > 0 ? chunk.min : NightPlan.defaultMinutes
    }

    init(todo: NightPlan.ToDo, today: String) {
        source = .task(todo.id)
        id = "task." + todo.id
        title = todo.title
        detail = todo.due.map { $0 < today ? "Overdue" : TimelineLayout.dueLabel($0, today: today) } ?? ""
        minutes = NightPlan.defaultMinutes
    }

    /// A board's piece has its area's colour; a to-do has none.
    var area: BlockArea {
        if case .chunk(let chunk) = source { return Block.areaFor(kind: chunk.kind, linkType: nil, board: chunk.boardId) }
        return .neutral
    }

    /// "Module B, 30 min".
    var line: String {
        let length = TimelineLayout.durationText(minutes: minutes)
        return detail.isEmpty ? length : detail + ", " + length
    }
}

struct NightHeading: View {
    let text: String
    let id: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .scaledFont(Tokens.Text.md, weight: .medium)
            .foregroundStyle(Tokens.Palette.for(scheme).muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }
}

struct NightNote: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .scaledFont(Tokens.Text.sm)
            .foregroundStyle(Tokens.Palette.for(scheme).muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A change the server turned down, else offline with what waits: the app's own line and Today's
/// are behind this screen.
struct NightStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let engine = model.engine {
            // Under the 22:00 lock this screen is not a sheet, so the shell's line is above it.
            if engine.notice != nil, !model.lockHoldsScreen {
                RefusalLine(engine: engine, id: "night.notice")
            } else if engine.isOffline {
                StatusLine(text: NightStatus.offlineLine(waiting: engine.queue.pendingCount + model.capture.waiting), symbol: "wifi.slash",
                           identifier: "night.status")
            }
        }
    }

    static func offlineLine(waiting: Int) -> String {
        switch waiting {
        case 0: return "Offline. Showing what the phone last had."
        case 1: return "Offline. 1 change waits to send."
        default: return "Offline. \(waiting) changes wait to send."
        }
    }
}

/// One tap on the row places it; the clock beside it opens the other times. Its height follows
/// its text at every size, so a long title pushes the next row down.
struct NightWaitingRow: View {
    let row: NightRow
    let onPlace: () -> Void
    let onTime: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let area = row.area
        HStack(spacing: 0) {
            Button(action: onPlace) {
                HStack(spacing: Tokens.Space.s3) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 20, weight: .medium))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                            .scaledFont(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(area.ink(palette))
                        Text(row.line)
                            .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                            .foregroundStyle(area == .neutral ? palette.muted : area.ink(palette))
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(area.ink(palette))
                .padding(.leading, Tokens.Space.s4)
                .padding(.vertical, Tokens.Space.s3)
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.tabbar, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.title)
            .accessibilityValue(row.line)
            .accessibilityHint("Puts it in the first free time")
            .accessibilityIdentifier("night.\(row.id)")
            Button(action: onTime) {
                Image(systemName: "clock")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(area == .neutral ? palette.muted : area.ink(palette))
                    .frame(width: Tokens.Size.control, height: Tokens.Size.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, Tokens.Space.s1)
            .accessibilityLabel("Pick a time for \(row.title)")
            .accessibilityIdentifier("night.\(row.id).time")
        }
        // A to-do has no area: paper, so its muted words read.
        .card(fill: area == .neutral ? palette.paper3 : area.fill(palette))
    }
}

/// Another time for something waiting: how long, then a free stretch (it starts where that
/// starts) or a time he picks, which lands on the nearest free one.
struct NightTimeSheet: View {
    let row: NightRow
    /// The day being planned. The picker only gives a clock time.
    let day: String
    let openings: (Int) -> [DayMoves.Span]
    let landing: (Date, Int) -> Date?
    let onPlace: (Date, Int) -> Void

    @State private var minutes: Int
    @State private var picked: Date
    @Environment(\.colorScheme) private var scheme

    init(row: NightRow, day: String, openings: @escaping (Int) -> [DayMoves.Span], landing: @escaping (Date, Int) -> Date?,
         onPlace: @escaping (Date, Int) -> Void) {
        self.row = row
        self.day = day
        self.openings = openings
        self.landing = landing
        self.onPlace = onPlace
        _minutes = State(initialValue: row.minutes)
        // With no room for its whole length the picker still has to open on that day.
        let first = openings(row.minutes).first ?? openings(5).first
        _picked = State(initialValue: first?.start ?? AppClock.now())
    }

    /// The usual lengths, and its own if that is not one of them.
    private var lengths: [Int] { Set(WhenPicker.lengths + [row.minutes]).sorted() }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                Text("Pick a Time")
                    .scaledDisplay(Tokens.Text.xl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.place")
                Text(row.title)
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                ChipRow(values: lengths, title: { TimelineLayout.durationText(minutes: $0) }, id: { "length.\($0)" },
                        chosen: $minutes)
                free
                own(palette)
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    @ViewBuilder
    private var free: some View {
        let spans = openings(minutes)
        if spans.isEmpty { NightNote(text: "No free time that long. Try a shorter length.") }
        ForEach(Array(spans.enumerated()), id: \.element.start) { item in
            let start = TimelineLayout.clock(item.element.start)
            ChoiceRow(title: start, value: "Free Until \(TimelineLayout.clock(item.element.end))", symbol: "clock",
                      id: "place.at.\(start)") {
                onPlace(item.element.start, minutes)
            }
        }
    }

    @ViewBuilder
    private func own(_ palette: Tokens.Palette) -> some View {
        let wanted = QuickWhen.clockTime(of: picked, on: day)
        let lands = landing(wanted, minutes)
        HStack {
            Text("Another Time")
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
            Spacer()
            DatePicker("Another Time", selection: $picked, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .environment(\.timeZone, DayKey.timeZone)
                .accessibilityIdentifier("place.picker")
        }
        .padding(.horizontal, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.tabbar)
        Button(lands.map { "Place at \(TimelineLayout.clock($0))" } ?? "No Room That Day") {
            if let lands { onPlace(lands, minutes) }
        }
        .buttonStyle(PillButtonStyle())
        .disabled(lands == nil)
        .accessibilityIdentifier("place.confirm")
        if let lands, abs(lands.timeIntervalSince(wanted)) >= DayMoves.step {
            NightNote(text: "Something is already there, so this is the nearest free time.")
        }
    }
}

/// A part of the screen shut to one line until he opens it.
struct NightFoldCard<Content: View>: View {
    let fold: NightFold
    let summary: String
    let isOpen: Bool
    let onToggle: () -> Void
    let content: Content
    @Environment(\.colorScheme) private var scheme

    init(fold: NightFold, summary: String, isOpen: Bool, onToggle: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.fold = fold
        self.summary = summary
        self.isOpen = isOpen
        self.onToggle = onToggle
        self.content = content()
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Button(action: onToggle) {
                HStack(spacing: Tokens.Space.s3) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fold.title)
                            .scaledFont(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(palette.ink)
                        Text(summary)
                            .scaledFont(Tokens.Text.sm, digits: true)
                            .foregroundStyle(palette.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .scaledFont(14, weight: .semibold)
                        .foregroundStyle(palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(fold.title), \(summary)")
            .accessibilityValue(isOpen ? "open" : "closed")
            .accessibilityIdentifier("night.step.\(fold.rawValue)")
            if isOpen { content }
        }
        .padding(Tokens.Space.s4)
        .card(RowCorners.outer, fill: palette.paper3)
    }
}

/// Today in review: what is not done (some of it may still be ahead), each to tick off or carry over to the planned day, then
/// what was done.
struct NightReviewList: View {
    let done: [NightPlan.Past]
    let left: [NightPlan.Past]
    let onDone: (NightPlan.Past) -> Void
    let onCarry: (NightPlan.Past) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            group("Not Done", items: left, id: "left") { leftRow($0) }
            group("Done", items: done, id: "done") { doneRow($0) }
        }
    }

    private func group<Row: View>(_ title: String, items: [NightPlan.Past], id: String,
                                  @ViewBuilder row: @escaping (NightPlan.Past) -> Row) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(title)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(Tokens.Palette.for(scheme).muted)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("night.review.\(id)")
            if items.isEmpty { NightNote(text: "Nothing") }
            ForEach(items) { row($0) }
        }
    }

    private func title(_ item: NightPlan.Past) -> some View {
        Text(item.title)
            .scaledFont(Tokens.Text.md)
            .foregroundStyle(Tokens.Palette.for(scheme).ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func doneRow(_ item: NightPlan.Past) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Tokens.Palette.for(scheme).ink)
                .accessibilityHidden(true)
            title(item)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("night.review.done.\(item.id)")
    }

    private func leftRow(_ item: NightPlan.Past) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            title(item)
                .accessibilityIdentifier("night.review.left.\(item.id)")
            HStack(spacing: Tokens.Space.s2) {
                Button("Done") { onDone(item) }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityLabel("Done: \(item.title)")
                    .accessibilityIdentifier("night.review.left.\(item.id).tick")
                if item.canCarry {
                    Button("Carry Over") { onCarry(item) }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityLabel("Carry over: \(item.title)")
                        .accessibilityIdentifier("night.review.left.\(item.id).carry")
                }
            }
        }
    }
}

/// The planned day's meals, each with Swap, and its gym split.
struct NightExtras: View {
    let day: String
    let splits: [NightSplit]
    let picked: [Pick]
    let onPick: (NightSplit) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            if !model.meals.meals(on: day).isEmpty {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    label("Meals", id: "night.meals")
                    MealPlanSection(day: day, meals: model.meals)
                }
            }
            if !splits.isEmpty {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    label("Gym", id: "night.gym")
                    ForEach(splits) { split in splitRow(split) }
                }
            }
        }
    }

    private func label(_ text: String, id: String) -> some View {
        Text(text)
            .scaledFont(Tokens.Text.sm, weight: .semibold)
            .foregroundStyle(Tokens.Palette.for(scheme).muted)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }

    private func splitRow(_ split: NightSplit) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let on = picked.contains { $0.ref == split.id }
        return Button { onPick(split) } label: {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .medium))
                    .accessibilityHidden(true)
                Text(split.name)
                    .scaledFont(Tokens.Text.md, weight: on ? .semibold : .regular)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(palette.ink)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("night.gym.\(split.id)")
        .accessibilityValue(on ? "picked" : "not picked")
    }
}
