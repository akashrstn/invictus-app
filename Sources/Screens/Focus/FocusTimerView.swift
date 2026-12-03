import SwiftUI

/// What the timer screen's buttons do.
struct FocusTimerActions {
    var extend: () -> Void = {}
    var replan: () -> Void = {}
    var done: () -> Void = {}
    var notNeeded: () -> Void = {}
    var close: () -> Void = {}
}

/// The focus timer. The block's own coloured card sits on top (the same card as Today's Now
/// card, so opening the timer reads as that card growing into the screen), then a ring in the
/// area colour that drains, the time left as stable mm:ss digits, and the authoritative end
/// time; +25 min, Done (the one primary button), Not needed and Replan.
///
/// Only the ring and the digits update every second (their own TimelineView); the title, the
/// buttons, Today underneath, the notifications and the widget are not touched by the tick.
struct FocusTimerView: View {
    let state: FocusTimerState
    var actions = FocusTimerActions()
    /// A fixed moment for snapshots; nil follows the clock, once a second.
    var fixedNow: Date? = nil

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var area: BlockArea { BlockArea(rawValue: state.area) ?? .neutral }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack {
                    Button(action: actions.close) {
                        Label("Today", systemImage: "chevron.down")
                            .scaledFont(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .frame(minHeight: Tokens.Size.target)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to Today, the timer keeps running")
                    .accessibilityIdentifier("timer.close")
                    Spacer()
                }

                blockCard
                    .accessibilityIdentifier("timer.screen")

                FocusClock(state: state, fixedNow: fixedNow, area: area)
                    .frame(maxWidth: .infinity)

                buttons
            }
            .padding(Tokens.Space.s4)
            // Room for the floating +, which stays while the tab bar hides.
            .padding(.bottom, 88)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.paper.ignoresSafeArea())
    }

    /// The block in its area colour: area and end time, title, first step.
    private var blockCard: some View {
        let ink = area.ink(palette)
        return VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("\(area.title), until \(TimelineLayout.clock(state.endsAt))")
                .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline, digits: true)
                .accessibilityIdentifier("timer.chip")
            Text(state.title)
                .scaledDisplay(Tokens.Text.xl, relativeTo: .title2, digits: false)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let step = state.firstStep, !step.isEmpty {
                Text("First step: " + step)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(area.fill(palette)))
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        let stacked = typeSize.isAccessibilitySize
        let row = stacked ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        return VStack(spacing: Tokens.Space.s2) {
            Button("Done", action: actions.done)
                .buttonStyle(PillButtonStyle(primary: true))
                .accessibilityIdentifier("timer.done")
            row {
                Button("+25 min", action: actions.extend)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityLabel("Add 25 minutes")
                    .accessibilityIdentifier("timer.plus25")
                Button("Not needed", action: actions.notNeeded)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("timer.notNeeded")
            }
            Button("Replan the rest of today", action: actions.replan)
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("timer.replan")
        }
    }
}

/// The ring and the digits: the only part of the timer that redraws every second.
struct FocusClock: View {
    let state: FocusTimerState
    var fixedNow: Date? = nil
    let area: BlockArea

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var digits: CGFloat = Tokens.Text.hero
    @ScaledMetric(relativeTo: .largeTitle) private var diameter: CGFloat = 248

    var body: some View {
        if let fixedNow {
            face(now: fixedNow)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                face(now: AppClock.shifted(context.date))
            }
        }
    }

    private func face(now: Date) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let left = state.fractionLeft(at: now)
        let over = state.isOver(at: now)
        let size = min(diameter, 320)
        return ZStack {
            Circle()
                .stroke(palette.ink.opacity(Tokens.Alpha.wash), lineWidth: 16)
            Circle()
                .trim(from: 0, to: CGFloat(left))
                .stroke(area.fill(palette), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // The ring moves continuously between ticks, never in steps.
                .animation(reduceMotion ? nil : .linear(duration: 1), value: left)
            VStack(spacing: Tokens.Space.s1) {
                Text(state.clockLeft(at: now))
                    .font(.system(size: min(digits, 72), weight: .heavy, design: .rounded).monospacedDigit())
                    .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: state.clockLeft(at: now))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("timer.remaining")
                Text(over ? "Time is up" : "until \(TimelineLayout.clock(state.endsAt))")
                    .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                    .foregroundStyle(over ? Tokens.warningText(scheme) : palette.muted)
                    .accessibilityIdentifier("timer.until")
            }
            .padding(Tokens.Space.s5)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(over ? "Time is up" : "\(state.minutesLeft(at: now)) minutes left, until \(TimelineLayout.clock(state.endsAt))")
        .accessibilityIdentifier("timer.clock")
        // UI tests read the whole minutes left here, as before.
        .accessibilityValue("\(state.minutesLeft(at: now))")
    }
}

/// A text button with no fill, for the least important action on a screen.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietButtonBody(configuration: configuration)
    }
}

private struct QuietButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        configuration.label
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(palette.ink)
            .underline(configuration.isPressed)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
            .contentShape(Rectangle())
    }
}
