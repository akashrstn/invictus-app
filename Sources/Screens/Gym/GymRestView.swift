import SwiftUI

/// The rest between two sets, on the whole screen: the time left as a dial that empties, 15 seconds
/// less or more, what was just saved, and what comes next. It goes on to the set by itself.
struct GymRestView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(AppModel.self) private var model
    let rest: GymRest
    let saved: GymSaved?
    let accent: Color
    /// Back to the set just saved, to put it right.
    let change: (GymSpot) -> Void
    let skip: () -> Void

    var body: some View {
        let palette = Tokens.Palette.dark
        VStack(spacing: Tokens.Space.s4) {
            if let saved { savedLine(saved) }
            Spacer(minLength: 0)
            GeometryReader { space in
                let size = min(space.size.width, space.size.height, 288)
                TimelineView(.periodic(from: rest.startedAt, by: 1)) { _ in
                    dial(at: AppClock.now(), size: size)
                }
                .frame(width: space.size.width, height: space.size.height)
            }
            .frame(maxHeight: 288)
            HStack(spacing: Tokens.Space.s3) {
                step("−15 s", spoken: "15 seconds less", id: "less", by: -GymRestTimer.step) // not a label
                step("+15 s", spoken: "15 seconds more", id: "more", by: GymRestTimer.step) // not a label
            }
            Spacer(minLength: 0)
            if let set = rest.set { next(set) }
            Button("Start Next Set", action: skip)
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("gym.log.rest.skip")
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.bottom, Tokens.Space.s4)
        .foregroundStyle(palette.ink)
    }

    private func dial(at now: Date, size: CGFloat) -> some View {
        let palette = Tokens.Palette.dark
        let left = rest.secondsLeft(at: now)
        let share = 1 - rest.passed(at: now)
        return ZStack {
            Circle().inset(by: 8).stroke(palette.neutral, lineWidth: 14)
            Circle().inset(by: 8)
                .trim(from: 0, to: share)
                .stroke(accent, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // Between two seconds it creeps; more or less time springs there.
                .animation(reduceMotion || isSnapshot ? nil : .linear(duration: 1), value: left)
            VStack(spacing: 0) {
                Text(GymRestTimer.clock(left))
                    .font(.system(size: size * 0.27, weight: .semibold).monospacedDigit())
                    .tracking(-1.5)
                    .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                    .animation(Motion.state(reduceMotion), value: left)
                Text("Rest")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rest, \(GymRestTimer.spoken(left)) left. Next: \(rest.next)")
        .accessibilityIdentifier("gym.log.rest.time")
    }

    private func step(_ title: String, spoken: String, id: String, by seconds: Int) -> some View {
        Button { model.rest.change(by: seconds) } label: {
            Text(title)
                .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                .frame(width: 96, height: Tokens.Size.control)
                .background(Capsule().fill(Tokens.Palette.dark.ink.opacity(Tokens.Alpha.wash)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("gym.log.rest.\(id)")
    }

    private func savedLine(_ saved: GymSaved) -> some View {
        HStack(spacing: Tokens.Space.s3) {
            GymDrawnTick(accent: accent)
            VStack(alignment: .leading, spacing: 0) {
                Text(saved.line)
                    .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                if saved.isBest {
                    Text("Your Best Yet")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(accent)
                        .accessibilityIdentifier("gym.best")
                }
            }
            Spacer(minLength: 0)
            Button("Change") { change(saved.spot) }
                .buttonStyle(TextButtonStyle())
                .scaledFont(15, weight: .semibold, relativeTo: .subheadline)
                .accessibilityIdentifier("gym.log.change")
        }
        .id(saved.spot)
    }

    private func next(_ set: GymNextSet) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Next, Set \(set.setNo)")
                .scaledFont(Tokens.Text.sm, digits: true)
                .foregroundStyle(Tokens.Palette.dark.muted)
            Text(set.exercise)
                .scaledFont(Tokens.Text.lg, weight: .semibold)
                .lineLimit(2)
            Text(set.load)
                .scaledFont(Tokens.Text.md, digits: true)
                .foregroundStyle(Tokens.Palette.dark.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Tokens.Space.s4)
        .card(fill: Tokens.Palette.dark.paper3)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gym.log.rest.next")
    }
}

/// A tick that draws itself in a disc of the day's colour.
struct GymDrawnTick: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    let accent: Color
    var size: CGFloat = 30
    @State private var drawn: CGFloat = 0

    var body: some View {
        TickShape()
            .trim(from: 0, to: isSnapshot ? 1 : drawn)
            .stroke(Tokens.Gym.on, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round))
            .frame(width: size * 0.62, height: size * 0.62)
            .frame(width: size, height: size)
            .background(Circle().fill(accent))
            .onAppear {
                withAnimation(reduceMotion ? nil : Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.3).delay(0.1)) { drawn = 1 }
            }
            .accessibilityHidden(true)
    }
}
