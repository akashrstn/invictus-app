import SwiftUI

/// The Sunday week screen (N9, design pick 11C "boards as chunks"). Shown first on Sunday from
/// 22:00 (lock row 3), then the night screen:
/// - how far each board moved: a row of small rounded chunks per board, filled in its area colour
///   for the cards finished this week, "4 of 9" beside it;
/// - next week's big chunks: tap one to pick it for next week, and choose a day for it if wanted;
/// - the carried tasks wait behind one quiet button; once each has do, schedule or drop, the
///   bottom button becomes "Plan tomorrow" and the night screen follows.
/// "Later" at the top right passes the week over, with a typed reason like "Not tonight".
/// The gym count is not on the phone (D63). The tab bar is hidden and the + stays (design.md).
struct WeekView: View {
    let store: WeekStore
    /// Called once the week is finished or passed over; the lock moves on to the night screen.
    let onDone: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showingCarried = false
    @State private var showingLater = false

    /// The most chunks drawn in one board's row; a longer board is drawn to scale.
    static let maxCapsules = 12

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        let payload = store.payload
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                header(payload)
                boards(payload)
                chunks
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
            .padding(.bottom, 200)
        }
        .background(palette.paper.ignoresSafeArea())
        .overlay(alignment: .bottom) { bottomButton }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.week")
        .sheet(isPresented: $showingCarried) {
            WeekCarriedSheet(store: store, onClose: { showingCarried = false })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingLater) {
            WeekLaterSheet(onSkip: { reason in
                if store.later(reason: reason) || store.payload.isEmpty {
                    showingLater = false
                    onDone()
                }
            }, onCancel: { showingLater = false })
            // At the accessibility sizes half a screen cannot hold the field and the buttons.
            .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Header

    private func header(_ payload: WeekPayload) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            HStack(alignment: .top, spacing: Tokens.Space.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(payload.end.isEmpty ? "Sunday" : WeekWords.header(payload.end))
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(palette.muted)
                    Text("This week")
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("week.title")
                }
                Spacer(minLength: 0)
                Button("Later") { showingLater = true }
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                    .accessibilityIdentifier("week.later")
            }
            if !payload.isEmpty {
                Text(summaryLine(payload))
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("week.summary")
            }
        }
    }

    private func summaryLine(_ payload: WeekPayload) -> String {
        let blocks = payload.blocks.done == 1 ? "1 block done" : "\(payload.blocks.done) blocks done"
        return "\(WeekWords.nights(payload.nights)), \(blocks)."
    }

    // MARK: - Boards

    private func boards(_ payload: WeekPayload) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            sectionLabel("How far each board moved")
            if payload.boards.isEmpty {
                Text(payload.isEmpty ? "The week shows here once the app has synced." : "No boards read this week.")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("week.boards.empty")
            }
            ForEach(payload.boards) { board in
                boardRow(board)
            }
        }
    }

    private func boardRow(_ board: WeekBoard) -> some View {
        let drawn = WeekView.capsules(done: board.done, total: board.total)
        return HStack(spacing: Tokens.Space.s2) {
            Text(board.name)
                .scaledDisplay(Tokens.Text.sm, digits: false)
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 96, alignment: .leading)
            HStack(spacing: Tokens.Space.s1) {
                ForEach(0..<drawn.total, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(index < drawn.done ? board.area.fill(palette) : palette.neutral)
                        .frame(width: 16, height: 28)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            Text("\(board.done) of \(board.total)")
                .scaledDisplay(Tokens.Text.sm)
                .foregroundStyle(palette.ink)
                .frame(minWidth: 52, alignment: .trailing)
        }
        .frame(minHeight: Tokens.Size.target)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(board.name): \(board.done) of \(board.total) done this week")
        .accessibilityIdentifier("week.board.\(board.code)")
    }

    /// How many chunks to draw and how many of them filled: one per card up to `maxCapsules`,
    /// then to scale (a board with one done card still shows one filled).
    static func capsules(done: Int, total: Int) -> (done: Int, total: Int) {
        guard total > maxCapsules else { return (min(done, total), total) }
        let scaled = Int((Double(done) * Double(maxCapsules) / Double(total)).rounded())
        return (done > 0 ? max(1, scaled) : 0, maxCapsules)
    }

    // MARK: - Next week's chunks

    private var chunks: some View {
        let list = store.chunks
        let days = store.payload.nextDays
        return VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            sectionLabel("Next week's big chunks")
            if list.isEmpty {
                Text("No chunks waiting on the boards.")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
            }
            ForEach(list) { chunk in
                WeekChunkRow(chunk: chunk, days: days,
                             onToggle: { store.pick(chunk, picked: !chunk.picked, day: nil) },
                             onDay: { day in store.pick(chunk, picked: true, day: day) })
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .scaledFont(Tokens.Text.sm, weight: .semibold)
            .foregroundStyle(palette.muted)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Bottom button

    @ViewBuilder
    private var bottomButton: some View {
        let undecided = store.undecided
        Group {
            if undecided > 0 {
                Button(WeekWords.carriedButton(undecided)) { showingCarried = true }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("week.carried")
            } else {
                Button("Plan tomorrow") {
                    store.finish()
                    onDone()
                }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("week.done")
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.bottom, Tokens.Space.s5)
        .background(palette.paper.opacity(0.001))
    }
}

/// One of next week's chunks: the board as a solid area chip, the title, and once picked a tick
/// and the day it is on ("Any day" until one is chosen).
struct WeekChunkRow: View {
    let chunk: WeekChunk
    let days: [String]
    let onToggle: () -> Void
    let onDay: (String?) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot

    private func dayLabel(_ palette: Tokens.Palette) -> some View {
        Text(chunk.day.map(WeekWords.weekday) ?? "Any day")
            .scaledFont(Tokens.Text.sm, weight: .semibold)
            .foregroundStyle(palette.ink)
            .padding(.horizontal, Tokens.Space.s3)
            .frame(minHeight: Tokens.Size.target)
            .background(Capsule().fill(palette.ink.opacity(Tokens.Alpha.wash)))
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s3) {
            Button(action: onToggle) {
                HStack(spacing: Tokens.Space.s3) {
                    Text(chunk.board.isEmpty ? chunk.code : chunk.board)
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(chunk.area.ink(palette))
                        .lineLimit(1)
                        .padding(.horizontal, Tokens.Space.s2)
                        .frame(width: 96, height: 28, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                            .fill(chunk.area.fill(palette)))
                    Text(chunk.title)
                        .scaledFont(Tokens.Text.md, weight: chunk.picked ? .semibold : .regular)
                        .foregroundStyle(chunk.picked ? palette.ink : palette.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: chunk.picked ? "checkmark.circle.fill" : "plus.circle")
                        .scaledFont(20, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: Tokens.Size.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(chunk.board) \(chunk.title)")
            .accessibilityValue(chunk.picked ? "Picked for next week" : "Not picked")
            .accessibilityIdentifier("week.chunk.\(chunk.id)")
            if chunk.picked && isSnapshot {
                dayLabel(palette)
            } else if chunk.picked {
                Menu {
                    Button("Any day") { onDay(nil) }
                    ForEach(days, id: \.self) { day in
                        Button(WeekWords.day(day)) { onDay(day) }
                    }
                } label: {
                    dayLabel(palette)
                }
                .accessibilityLabel("Day for \(chunk.title)")
                .accessibilityIdentifier("week.chunk.day.\(chunk.id)")
            }
        }
    }
}

/// The carried tasks, each with Monday (do), another day (schedule) or Drop. Closes on its own
/// once every task has a decision.
struct WeekCarriedSheet: View {
    let store: WeekStore
    let onClose: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let tasks = store.carried
        let days = Array(store.payload.nextDays.dropFirst())
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Carried tasks")
                    .scaledDisplay(Tokens.Text.xl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.weekCarried")
                Spacer(minLength: 0)
                Button("Done", action: onClose)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .frame(minHeight: Tokens.Size.target)
                    .accessibilityIdentifier("weekCarried.close")
            }
            Text("Do it Monday, put it on another day, or drop it.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
            ScreenScroll {
                VStack(spacing: Tokens.Space.s3) {
                    ForEach(tasks) { task in
                        row(task, days: days, palette: palette)
                    }
                }
            }
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s3)
        .background(palette.paper.ignoresSafeArea())
        .onChange(of: store.undecided) { _, left in
            if left == 0 { onClose() }
        }
    }

    private func row(_ task: WeekTask, days: [String], palette: Tokens.Palette) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                Text(task.title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .strikethrough(task.decision == "drop")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(WeekWords.days(task.days))
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
            }
            HStack(spacing: Tokens.Space.s2) {
                choice("Monday", selected: task.decision == "do", id: "weekCarried.do.\(task.id)", palette: palette) {
                    store.decide(task, decision: "do")
                }
                let laterLabel = choiceLabel(task.decision == "schedule" ? (task.day.map(WeekWords.weekday) ?? "Later") : "Later",
                                             selected: task.decision == "schedule", palette: palette)
                if isSnapshot {
                    laterLabel
                } else {
                    Menu {
                        ForEach(days, id: \.self) { day in
                            Button(WeekWords.day(day)) { store.decide(task, decision: "schedule", day: day) }
                        }
                    } label: {
                        laterLabel
                    }
                    .disabled(task.decision == "drop")
                    .accessibilityIdentifier("weekCarried.schedule.\(task.id)")
                }
                choice("Drop", selected: task.decision == "drop", id: "weekCarried.drop.\(task.id)", palette: palette) {
                    store.decide(task, decision: "drop")
                }
            }
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekCarried.task.\(task.id)")
    }

    private func choice(_ title: String, selected: Bool, id: String, palette: Tokens.Palette,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) { choiceLabel(title, selected: selected, palette: palette) }
            .buttonStyle(.plain)
            // A drop is final on the server; the other choices go dim once a task is dropped.
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(id)
    }

    private func choiceLabel(_ title: String, selected: Bool, palette: Tokens.Palette) -> some View {
        Text(title)
            .scaledFont(Tokens.Text.sm, weight: .semibold)
            .foregroundStyle(selected ? palette.buttonInk : palette.ink)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
            .background(Capsule().fill(selected ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
            .contentShape(Capsule())
    }
}

/// "Later": the week screen is passed over with a reason of at least 3 characters, like
/// "Not tonight" on the night screen.
struct WeekLaterSheet: View {
    let onSkip: (String) -> Void
    let onCancel: () -> Void
    @State private var reason = ""
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        // Scrolls, so the buttons can be reached above the keyboard at any text size.
        ScreenScroll {
          VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Skip the week tonight")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.weekLater")
            Text("Say why in a few words. Tomorrow's plan comes next either way.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Not this week because…", text: $reason)
                .scaledFont(Tokens.Text.md)
                .padding(Tokens.Space.s3)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(palette.paper3))
                .accessibilityIdentifier("weekLater.reason")
            Button("Skip the week") { onSkip(reason) }
                .buttonStyle(PillButtonStyle())
                .disabled(!NotTonightRule.isValid(reason))
                .accessibilityIdentifier("weekLater.skip")
            Button("Back", action: onCancel)
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityIdentifier("weekLater.cancel")
          }
          .padding(Tokens.Space.s4)
          .padding(.top, Tokens.Space.s3)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.paper.ignoresSafeArea())
    }
}
