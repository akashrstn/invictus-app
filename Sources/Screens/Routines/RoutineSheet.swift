import SwiftUI

/// A block, opened to its steps: a checklist he ticks, Done for the whole block. For a routine, also
/// plain counts (no points), his routines and whether a new one may be added yet (80% for 14 days).
/// The same sheet opens a task note and any ordinary block with steps (a meal's recipe, a study
/// card, the plan's step lines). A step marked as the Done step (a meal's "Eat it") does the
/// block's Done when ticked, so eating logs the meal; ticking every step offers Done, never forces it.
struct RoutineSheet: View {
    let block: Block
    let routines: RoutinesStore
    var onDone: (String) -> Void = { _ in }
    var onUndo: (String) -> Void = { _ in }
    var onClose: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    private var routine: RoutineInfo? { routines.payload.steps(for: block) }
    private var isDone: Bool { block.state == Block.stateDone }
    private var isRoutine: Bool { routine?.isRoutine ?? (block.linkType == "routine") }
    private var doneTitle: String { block.linkType == "recipe" ? "Ate It" : "Done" }
    private var allTicked: Bool {
        guard let routine, !routine.steps.isEmpty else { return false }
        return routines.tickedCount(routine, day: block.day) == routine.steps.count
    }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(routine.map { $0.isRoutine ? $0.name : ($0.title ?? block.title) } ?? block.title)
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.routine")
                    Spacer()
                    Button("Close", action: onClose)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .buttonStyle(TextButtonStyle())
                        .accessibilityIdentifier("routine.close")
                }
                if let place = block.lane {
                    Text(place)
                        .scaledFont(Tokens.Text.md, weight: .medium)
                        .foregroundStyle(palette.ink)
                        .padding(.top, -Tokens.Space.s3)
                        .accessibilityIdentifier("routine.place")
                }
                if let start = block.start, let end = block.end {
                    Text("\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(palette.muted)
                }
                steps
                if allTicked && !isDone {
                    Text("Every step ticked. Tap \(doneTitle) when you're finished.")
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("routine.allticked")
                }
                if isDone || block.canBeDone(at: AppClock.now()) {
                    Button(isDone ? "Not Done" : doneTitle) { isDone ? onUndo(block.id) : onDone(block.id) }
                        .buttonStyle(PillButtonStyle(primary: !isDone))
                        .accessibilityIdentifier("routine.done")
                }
                if isRoutine, let rate = routine?.rate {
                    Text(rate.countLine)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("routine.count")
                }
                if isRoutine { yourRoutines }
            }
            .padding(Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    @ViewBuilder
    private var steps: some View {
        if let routine, !routine.steps.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(routine.steps.enumerated()), id: \.offset) { index, text in
                    let n = index + 1
                    let ticked = routines.isTicked(routine: routine.name, day: block.day, step: n)
                    Button {
                        routines.toggle(routine: routine, day: block.day, step: n)
                        // The Done step does the block's Done with it (a meal's "Eat it" logs it),
                        // and unticking it takes the Done back.
                        if routine.doneStep == n {
                            if !ticked && !isDone { onDone(block.id) }
                            if ticked && isDone { onUndo(block.id) }
                        }
                    } label: {
                        HStack(spacing: Tokens.Space.s3) {
                            Image(systemName: ticked ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                                .foregroundStyle(ticked ? palette.ink : palette.muted)
                            Text(text)
                                .scaledFont(Tokens.Text.md)
                                .strikethrough(ticked)
                                .foregroundStyle(ticked ? palette.muted : palette.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: Tokens.Size.target)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("routine.step.\(n)")
                    .accessibilityLabel(text)
                    .accessibilityValue(ticked ? "ticked" : "not ticked")
                }
            }
            .padding(.horizontal, Tokens.Space.s3)
            .card(fill: palette.paper3)
            Text("\(routines.tickedCount(routine, day: block.day)) of \(routine.steps.count) Steps")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("routine.stepcount")
        } else {
            Text(routine == nil ? "This block's steps have not reached the phone yet." : "This routine has no steps in its note.")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("routine.nosteps")
        }
    }

    @ViewBuilder
    private var yourRoutines: some View {
        let payload = routines.payload
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("Your Routines")
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
            ForEach(payload.active) { r in
                HStack(alignment: .firstTextBaseline) {
                    Text(r.name.titled).scaledFont(Tokens.Text.sm).foregroundStyle(palette.ink)
                    Spacer()
                    Text(r.rate.map { "\($0.done) of \($0.due)" } ?? "")
                        .scaledFont(Tokens.Text.sm)
                        .monospacedDigit()
                        .foregroundStyle(palette.muted)
                }
            }
            Text(RoutinesStore.addLine(payload))
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(payload.canAdd ? "routine.add.offered" : "routine.add.notyet")
        }
    }
}
