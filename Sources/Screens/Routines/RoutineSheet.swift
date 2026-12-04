import SwiftUI

/// A routine block, opened: its steps as a checklist he ticks, Done for the whole block, and plain
/// counts (no points). Below, his routines and whether a new one may be added yet (80% for 14 days).
struct RoutineSheet: View {
    let block: Block
    let routines: RoutinesStore
    var onDone: (String) -> Void = { _ in }
    var onUndo: (String) -> Void = { _ in }
    var onClose: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    private var routine: RoutineInfo? { routines.payload.routine(named: block.link, title: block.title) }
    private var isDone: Bool { block.state == Block.stateDone }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(routine?.name ?? block.title)
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.routine")
                    Spacer()
                    Button("Close", action: onClose)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                        .accessibilityIdentifier("routine.close")
                }
                if let start = block.start, let end = block.end {
                    Text("\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(palette.muted)
                }
                steps
                Button(isDone ? "Not done" : "Done") { isDone ? onUndo(block.id) : onDone(block.id) }
                    .buttonStyle(PillButtonStyle(primary: !isDone))
                    .accessibilityIdentifier("routine.done")
                if let rate = routine?.rate {
                    Text(rate.countLine)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("routine.count")
                }
                yourRoutines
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
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2))
            Text("\(routines.tickedCount(routine, day: block.day)) of \(routine.steps.count) steps")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("routine.stepcount")
        } else {
            Text(routine == nil ? "This routine's note has not reached the phone yet." : "This routine has no steps in its note.")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("routine.nosteps")
        }
    }

    @ViewBuilder
    private var yourRoutines: some View {
        let payload = routines.payload
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("Your routines")
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
            ForEach(payload.active) { r in
                HStack(alignment: .firstTextBaseline) {
                    Text(r.name).scaledFont(Tokens.Text.sm).foregroundStyle(palette.ink)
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
