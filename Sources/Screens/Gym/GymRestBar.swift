import SwiftUI

/// The rest between sets, on whichever gym screen is open: the time left, 15 seconds less or more,
/// and Skip. The card fills with the day's accent as the rest passes.
struct GymRestBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let accent: Color
    /// The gym screens lie on each other, so each one's bar has its own name.
    let id: String

    var body: some View {
        if let rest = model.rest.rest {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                bar(rest, at: AppClock.now())
            }
            .transition(.opacity)
        }
    }

    private func bar(_ rest: GymRest, at now: Date) -> some View {
        let palette = Tokens.Palette.dark
        let over = rest.isOver(at: now)
        let left = rest.secondsLeft(at: now)
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
        return HStack(spacing: Tokens.Space.s1) {
            VStack(alignment: .leading, spacing: 0) {
                Text(over ? "Rest Is Over" : GymRestTimer.clock(left))
                    .scaledDisplay(over ? Tokens.Text.md : Tokens.Text.xl)
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                Text(rest.next)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((over ? "Rest is over" : "Rest, \(GymRestTimer.spoken(left)) left") + ". Next: \(rest.next)")
            .accessibilityIdentifier("\(id).time")
            if !over {
                step("−15", spoken: "15 seconds less", name: "less") { model.rest.change(by: -GymRestTimer.step) }
                step("+15", spoken: "15 seconds more", name: "more") { model.rest.change(by: GymRestTimer.step) }
            }
            Button {
                withAnimation(Motion.state(reduceMotion)) { model.rest.stop() }
            } label: {
                Text(over ? "Close" : "Skip")
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, Tokens.Space.s2)
                    .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(over ? "Close the rest timer" : "Skip the rest")
            .accessibilityIdentifier("\(id).skip")
        }
        .padding(.leading, Tokens.Space.s4)
        .padding(.trailing, Tokens.Space.s2)
        .padding(.vertical, Tokens.Space.s1)
        .background {
            GeometryReader { space in
                Rectangle()
                    .fill(accent.opacity(Tokens.Alpha.tag))
                    .frame(width: space.size.width * rest.passed(at: now))
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: left)
            }
            .clipShape(shape)
        }
        .card(fill: palette.paper3)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func step(_ title: String, spoken: String, name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                .foregroundStyle(Tokens.Palette.dark.ink)
                .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("\(id).\(name)")
    }
}
