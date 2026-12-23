import SwiftData
import SwiftUI

/// "2 blocks run past bedtime", with a sheet to send each to tomorrow, take it off or keep it. The
/// server drops nothing when he wakes later or goes to bed earlier; he chooses what goes.
struct OverflowRow: View {
    let day: String
    let now: Date

    @Environment(AppModel.self) private var model
    @Query private var blocks: [Block]
    @Query private var rows: [DaySetting]
    @Query private var settings: [Setting]
    /// Blocks he already said may run past this bedtime.
    @AppStorage(DayTimesKeys.kept) private var kept = ""
    @State private var asking: Asking?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let nextDay: String

    /// `nextDay` is what the day after `day` is called.
    init(day: String, now: Date, nextDay: String = "tomorrow") {
        self.day = day
        self.now = now
        self.nextDay = nextDay
    }

    /// The blocks as they were when the sheet opened, so it does not change under his finger.
    struct Asking: Identifiable {
        let id = UUID()
        let entries: [OverflowSheet.Entry]
        let bedtime: String
    }

    var body: some View {
        let book = DayTimes(rows: rows, settings: settings)
        let entries = overflowing(book)
        if !entries.isEmpty {
            row(entries, book: book)
                .sheet(item: $asking) { asking in
                    OverflowSheet(entries: asking.entries, bedtime: asking.bedtime, nextDay: nextDay,
                                  onConfirm: { choices in
                                      self.asking = nil
                                      confirm(choices, book: book)
                                  },
                                  onCancel: { self.asking = nil })
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
                .transition(.opacity)
        }
    }

    private func overflowing(_ book: DayTimes) -> [OverflowSheet.Entry] {
        let mine = blocks.filter { $0.day == day }
        let items = mine.compactMap { block -> DayTimes.Item? in
            guard let start = block.start, let end = block.end else { return nil }
            return DayTimes.Item(id: block.id, start: start, end: end,
                                 movable: block.state == Block.statePlanned && block.kind != "fixed")
        }
        let keep = Set(kept.split(separator: "\n").map(String.init))
        return book.overflow(items, day: day, now: now).compactMap { id in
            guard !keep.contains(book.keepKey(id, day: day)), let block = mine.first(where: { $0.id == id }),
                  let start = block.start, let end = block.end else { return nil }
            return OverflowSheet.Entry(id: id, title: block.title,
                                       times: "\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
        }
    }

    private func row(_ entries: [OverflowSheet.Entry], book: DayTimes) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let title = entries.count == 1 ? "1 block runs past bedtime" : "\(entries.count) blocks run past bedtime"
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s3))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Tokens.Space.s3))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: "moon.stars")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(entries.map(\.title).joined(separator: ", "))
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Choose") { asking = Asking(entries: entries, bedtime: book.sleep(day) ?? "") }
                .buttonStyle(PillButtonStyle(primary: false))
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 116)
                .accessibilityIdentifier("overflow.open")
                .accessibilityHint("Move, not needed or keep, for each block")
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.overflow")
    }

    private func confirm(_ choices: [(id: String, choice: OverflowChoice)], book: DayTimes) {
        guard let engine = model.engine else { return }
        let actions = BlockActions(engine: engine)
        let off = choices.filter { $0.choice == .off }.map(\.id)
        let moved = choices.filter { $0.choice == .tomorrow }.map(\.id)
        let keeping = choices.filter { $0.choice == .keep }.map { book.keepKey($0.id, day: day) }
        withAnimation(Motion.state(reduceMotion)) {
            if !keeping.isEmpty {
                // Only this day's are worth remembering.
                let old = kept.split(separator: "\n").map(String.init).filter { $0.hasPrefix(day + " ") }
                kept = (old + keeping).joined(separator: "\n")
            }
            for id in moved { engine.perform(.missedTomorrow(id, newBlockId: UUID().uuidString.lowercased())) }
            for id in off { actions.notNeeded(id) }
        }
        Haptics.play(.drop)
        guard let line = OverflowChoice.doneLine(choices.map(\.choice), nextDay: nextDay) else { return }
        // A block sent to tomorrow has a new copy there, so only blocks taken off can come back.
        let undo: (() -> Void)? = moved.isEmpty ? { off.forEach { actions.notDone($0) } } : nil
        model.undo.show(line, undo: undo)
    }
}

/// Each block that ends after bed with its three choices, and one button for all of them.
struct OverflowSheet: View {
    struct Entry: Identifiable, Equatable {
        let id: String
        let title: String
        /// "22:30 to 23:30"
        let times: String
    }

    let entries: [Entry]
    let bedtime: String
    let nextDay: String
    let onConfirm: ([(id: String, choice: OverflowChoice)]) -> Void
    let onCancel: () -> Void

    @State private var choices: [String: OverflowChoice] = [:]
    @Environment(\.colorScheme) private var scheme

    init(entries: [Entry], bedtime: String, nextDay: String = "tomorrow",
         onConfirm: @escaping ([(id: String, choice: OverflowChoice)]) -> Void,
         onCancel: @escaping () -> Void) {
        self.entries = entries
        self.bedtime = bedtime
        self.nextDay = nextDay
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                    VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                        Text("Past bedtime")
                            .scaledDisplay(Tokens.Text.xl, digits: false)
                            .foregroundStyle(palette.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("screen.overflow")
                        Text(entries.count == 1 ? "This ends after \(bedtime)." : "These end after \(bedtime).")
                            .scaledFont(Tokens.Text.md, digits: true)
                            .foregroundStyle(palette.muted)
                    }
                    ForEach(entries) { entry in
                        entryRow(entry, palette: palette)
                    }
                }
                .padding(Tokens.Space.s4)
                .padding(.top, Tokens.Space.s4)
            }
            VStack(spacing: Tokens.Space.s2) {
                Button(OverflowChoice.confirmTitle(entries.map { choice($0.id) }, nextDay: nextDay)) {
                    onConfirm(entries.map { (id: $0.id, choice: choice($0.id)) })
                }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("overflow.confirm")
                Button("Cancel", action: onCancel)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("overflow.cancel")
            }
            .padding(Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    private func entryRow(_ entry: Entry, palette: Tokens.Palette) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(entry.times)
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
            }
            .accessibilityElement(children: .combine)
            ChipRow(values: OverflowChoice.options(entry.id), title: { $0.title(nextDay: nextDay) },
                    id: { "overflow.\(entry.id).\($0.rawValue)" },
                    chosen: Binding(get: { choice(entry.id) }, set: { choices[entry.id] = $0 }))
        }
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        // The chips scroll past the card's edge rather than over the screen's.
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
    }

    private func choice(_ id: String) -> OverflowChoice { choices[id] ?? OverflowChoice.suggested(id) }
}
