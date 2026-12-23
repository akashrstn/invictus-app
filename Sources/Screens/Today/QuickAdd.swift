import SwiftData
import SwiftUI

/// When a quick add goes on the day.
enum QuickWhen: String, CaseIterable, Identifiable {
    case none, next, later, tomorrow, pick
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "No time"
        case .next: return "Next free time"
        case .later: return "This evening"
        case .tomorrow: return "Tomorrow"
        case .pick: return "Pick a time"
        }
    }

    /// The start this comes to for something `minutes` long, given the blocks on the phone; nil when
    /// there is no room. "This evening" is from 18:00, "Tomorrow" from 09:00.
    func start(minutes: Int, picked: Date, blocks: [Block], today: String, now: Date) -> Date? {
        let length = TimeInterval(minutes * 60)
        switch self {
        case .none:
            return nil
        case .next:
            return QuickWhen.free(length, from: now, day: today, blocks: blocks)
        case .later:
            guard let evening = DayKey.date(day: today, hour: 18, minute: 0) else { return nil }
            return QuickWhen.free(length, from: max(evening, now), day: today, blocks: blocks)
        case .tomorrow:
            let day = DayKey.key(today, addingDays: 1)
            guard let morning = DayKey.date(day: day, hour: 9, minute: 0) else { return nil }
            return QuickWhen.free(length, from: max(morning, now), day: day, blocks: blocks)
        case .pick:
            let day = DayKey.key(for: picked)
            return DayMoves.landing(near: picked, length: length, busy: QuickWhen.busy(blocks, day: day),
                                    earliest: now, latest: QuickWhen.end(of: day, after: now))
        }
    }

    private static func free(_ length: TimeInterval, from: Date, day: String, blocks: [Block]) -> Date? {
        DayMoves.nextFree(length: length, from: from, busy: busy(blocks, day: day), latest: end(of: day, after: from))
    }

    /// The app's day ends at 04:00.
    static func end(of day: String, after: Date) -> Date {
        DayKey.date(day: DayKey.key(day, addingDays: 1), hour: 4, minute: 0) ?? after
    }

    /// Time a day's open blocks take; finished ones leave theirs free.
    static func busy(_ blocks: [Block], day: String, except id: String? = nil) -> [DayMoves.Span] {
        blocks.filter { $0.day == day && !$0.isFinished && $0.id != id }.compactMap { block in
            guard let start = block.start, let end = block.end else { return nil }
            return (start, end)
        }
    }
}

extension AppModel {
    /// A new to-do straight onto a day at a time: it is on the to-do list and on the timeline.
    func addToDay(title: String, area: String? = nil, start: Date, minutes: Int) {
        guard let engine else { return }
        let taskId = UUID().uuidString.lowercased()
        guard engine.enqueueOnly(.addTask(id: taskId, list: .todo, title: SmallTaskRules.cleanTitle(title), area: area)) else { return }
        place(taskId: taskId, start: start, minutes: minutes)
    }

    /// A to-do already on the list, onto a day at a time.
    func place(taskId: String, start: Date, minutes: Int) {
        engine?.perform(.placeTask(taskId, blockId: UUID().uuidString.lowercased(), day: DayKey.key(for: start),
                                   start: start, minutes: minutes))
    }

    /// A board's next chunk, onto a day at a time.
    func place(chunk: NightChunk, start: Date, minutes: Int) {
        engine?.perform(.placeChunk(chunk, blockId: UUID().uuidString.lowercased(), day: DayKey.key(for: start),
                                    start: start, minutes: minutes))
    }
}

/// A row of chips, one chosen.
struct ChipRow<Value: Hashable>: View {
    let values: [Value]
    let title: (Value) -> String
    let id: (Value) -> String
    @Binding var chosen: Value
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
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
                .scaledFont(Tokens.Text.sm, weight: .bold)
                .foregroundStyle(palette.muted)
            ChipRow(values: QuickWhen.allCases, title: { $0.title }, id: { "when.\($0.rawValue)" }, chosen: $when)
            if when == .pick {
                DatePicker("Pick a time", selection: $picked, in: AppClock.now()..., displayedComponents: [.date, .hourAndMinute])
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

    var body: some View {
        ChipRow(values: WhenPicker.lengths, title: { TimelineLayout.durationText(minutes: $0) },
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
    @State private var minutes = 30
    @FocusState private var typing: Bool

    private var room: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var openTasks: [PlannerTask] {
        let placed = Set(blocks.filter { !$0.isFinished }.compactMap(\.link))
        return tasks.filter { $0.list == PlannerTaskList.todo.rawValue && $0.doneAt == nil && $0.deletedAt == nil && !placed.contains($0.title) }
            .sorted { ($0.dueDay ?? "9999", $0.sortRank ?? "") < ($1.dueDay ?? "9999", $1.sortRank ?? "") }
    }

    private var chunks: [NightChunk] {
        let placed = Set(blocks.filter { !$0.isFinished }.compactMap(\.chunkId))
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
                    Text("\(TimelineLayout.durationText(minutes: room)) free, until \(TimelineLayout.clock(end))")
                        .scaledFont(Tokens.Text.md, digits: true)
                        .foregroundStyle(palette.muted)
                }
                TextField("Something new", text: $text)
                    .scaledFont(Tokens.Text.lg)
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit(addNew)
                    .padding(.horizontal, Tokens.Space.s4)
                    .frame(minHeight: Tokens.Size.tabbar)
                    .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
                    .accessibilityIdentifier("fill.text")
                LengthPicker(minutes: $minutes)
                if !trimmed.isEmpty {
                    Button("Add", action: addNew)
                        .buttonStyle(PillButtonStyle())
                        .accessibilityIdentifier("fill.add")
                }
                if !chunks.isEmpty {
                    group("Next on your boards", palette: palette) {
                        ForEach(chunks) { chunk in
                            let length = max(min(chunk.min > 0 ? chunk.min : 30, room), 5)
                            ChoiceRow(title: chunk.title, value: TimelineLayout.durationText(minutes: length),
                                      symbol: "square.stack", id: "fill.chunk.\(chunk.id)") {
                                model.place(chunk: chunk, start: start, minutes: length)
                                finished()
                            }
                        }
                    }
                }
                if !openTasks.isEmpty {
                    group("To-dos", palette: palette) {
                        ForEach(openTasks.prefix(12)) { task in
                            ChoiceRow(title: task.title, value: TimelineLayout.durationText(minutes: min(minutes, room)),
                                      symbol: "circle", id: "fill.task.\(task.id)") {
                                model.place(taskId: task.id, start: start, minutes: min(minutes, room))
                                finished()
                            }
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
                .scaledFont(Tokens.Text.sm, weight: .bold)
                .foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
            rows()
        }
    }

    private func addNew() {
        guard !trimmed.isEmpty else { return }
        model.addToDay(title: trimmed, start: start, minutes: min(minutes, room))
        finished()
    }

    private func finished() {
        Haptics.play(.drop)
        onClose()
    }
}
