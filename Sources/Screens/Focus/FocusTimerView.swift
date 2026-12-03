import SwiftUI

/// What the timer screen's buttons do.
struct FocusTimerActions {
    var extend: () -> Void = {}
    var replan: () -> Void = {}
    var done: () -> Void = {}
    var notNeeded: () -> Void = {}
    var close: () -> Void = {}
}

/// The focus timer: the block's area and time on a chip, its title, a ring in the area colour
/// that drains as the time goes, the minutes left in hero type and the first step; then
/// +25 min and Replan from now, Done (the one primary button) and Not needed.
struct FocusTimerView: View {
    let state: FocusTimerState
    var actions = FocusTimerActions()
    /// A fixed moment for snapshots; nil follows the clock, once a second.
    var fixedNow: Date? = nil

    @Environment(\.colorScheme) private var scheme

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var area: BlockArea { BlockArea(rawValue: state.area) ?? .neutral }

    var body: some View {
        Group {
            if let fixedNow {
                page(now: fixedNow)
            } else {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    page(now: AppClock.shifted(context.date))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.paper.ignoresSafeArea())
    }

    private func page(now: Date) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s5) {
            HStack {
                Button(action: actions.close) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close the timer")
                .accessibilityIdentifier("timer.close")
                Spacer()
                chip
            }

            Text(state.title)
                .font(.display(Tokens.Text.xxl))
                .foregroundStyle(palette.ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("timer.screen")

            ring(now: now)
                .frame(maxWidth: .infinity)

            if let step = state.firstStep, !step.isEmpty {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    Text("First step")
                        .font(.system(size: Tokens.Text.sm, weight: .semibold))
                        .foregroundStyle(palette.muted)
                    Text(step)
                        .font(.system(size: Tokens.Text.md, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }

            Spacer(minLength: 0)

            VStack(spacing: Tokens.Space.s2) {
                HStack(spacing: Tokens.Space.s2) {
                    Button("+25 min", action: actions.extend)
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityLabel("Add 25 minutes")
                        .accessibilityIdentifier("timer.plus25")
                    Button("Replan from now", action: actions.replan)
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("timer.replan")
                }
                Button("Done", action: actions.done)
                    .buttonStyle(PillButtonStyle(primary: true))
                    .accessibilityIdentifier("timer.done")
                Button("Not needed", action: actions.notNeeded)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("timer.notNeeded")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .padding(Tokens.Space.s4)
        // Room for the floating +, which stays while the tab bar hides.
        .padding(.bottom, 88)
    }

    /// "Education, until 09:30" on the area colour.
    private var chip: some View {
        Text("\(area.title), until \(TimelineLayout.clock(state.endsAt))")
            .font(.system(size: Tokens.Text.sm, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(area.ink(palette))
            .padding(.horizontal, Tokens.Space.s3)
            .padding(.vertical, Tokens.Space.s1 + 2)
            .background(Capsule().fill(area.fill(palette)))
            .accessibilityIdentifier("timer.chip")
    }

    private func ring(now: Date) -> some View {
        let left = state.fractionLeft(at: now)
        let minutes = state.minutesLeft(at: now)
        let over = state.isOver(at: now)
        return ZStack {
            Circle()
                .stroke(palette.ink.opacity(Tokens.Alpha.wash), lineWidth: 18)
            Circle()
                .trim(from: 0, to: CGFloat(left))
                .stroke(area.fill(palette), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(state.clockLeft(at: now))
                    .font(.display(Tokens.Text.hero, weight: .black))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(palette.ink)
                    .accessibilityLabel("\(minutes)")
                    .accessibilityIdentifier("timer.remaining")
                Text(over ? "Time is up" : "left")
                    .font(.system(size: Tokens.Text.sm, weight: .semibold))
                    .foregroundStyle(palette.muted)
            }
        }
        .frame(width: 240, height: 240)
        .accessibilityElement(children: .contain)
    }
}
