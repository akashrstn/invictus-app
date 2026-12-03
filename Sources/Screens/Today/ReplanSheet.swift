import SwiftUI

/// The per-block replan: every missed block with three direct choices (Now, Later, Keep), the
/// exact result under each (time and length, or where it goes), and one confirm. Nothing moves
/// until he confirms; the server checks the same result and refuses all of it if the day
/// changed meanwhile, and the phone then says so and keeps his choices for another look.
struct ReplanSheet: View {
    let planner: ReplanPlanner
    @Binding var choices: [String: ReplanChoice]
    var offline = false
    var onConfirm: ([ReplanPlanner.Entry]) -> Void = { _ in }
    var onCancel: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        let entries = planner.preview(choices)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                    VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                        Text(entries.count == 1 ? "Replan 1 block" : "Replan \(entries.count) blocks")
                            .scaledDisplay(Tokens.Text.xl)
                            .foregroundStyle(palette.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("replan.title")
                        Text(intro(entries.count))
                            .scaledFont(Tokens.Text.md)
                            .foregroundStyle(palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(entries) { entry in
                        ReplanRow(entry: entry, reason: planner.reasonText(entry, in: entries),
                                  choice: binding(for: entry.id))
                    }
                    if offline {
                        Label("You're offline. This sends when you're back, and nothing moves if the day changed by then.",
                              systemImage: "wifi.slash")
                            .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .footnote)
                            .foregroundStyle(palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("replan.offline")
                    }
                }
                .padding(Tokens.Space.s4)
                .padding(.top, Tokens.Space.s3)
            }
            VStack(spacing: Tokens.Space.s2) {
                Button(confirmTitle(entries)) { onConfirm(entries) }
                    .buttonStyle(PillButtonStyle(primary: true))
                    .disabled(!ReplanPlanner.canConfirm(entries))
                    .accessibilityIdentifier("replan.confirm")
                    .accessibilityHint("Untouched blocks stay where they are")
                Button("Cancel", action: onCancel)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("replan.cancel")
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
            .padding(.bottom, Tokens.Space.s4)
            .background(palette.paper)
        }
        .background(palette.paper.ignoresSafeArea())
        .animation(Motion.state(reduceMotion), value: choices)
    }

    private func intro(_ count: Int) -> String {
        "It is \(TimelineLayout.clock(planner.now)). Now takes the next free time, Later takes it off today, Keep leaves it. Nothing else moves."
    }

    private func confirmTitle(_ entries: [ReplanPlanner.Entry]) -> String {
        let title = ReplanPlanner.confirmTitle(entries)
        return offline && ReplanPlanner.canConfirm(entries) ? "\(title) when online" : title
    }

    private func binding(for id: String) -> Binding<ReplanChoice> {
        Binding(get: { choices[id] ?? .now }, set: { choices[id] = $0 })
    }
}

/// One missed block: its title and old time, three choices, and what the choice comes to.
struct ReplanRow: View {
    let entry: ReplanPlanner.Entry
    var reason: String = ""
    @Binding var choice: ReplanChoice
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let item = entry.item
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                Text(item.title)
                    .scaledFont(Tokens.Text.lg, weight: .semibold, relativeTo: .headline)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Was \(TimelineLayout.clock(item.start)) to \(TimelineLayout.clock(item.end)), \(ReplanPlanner.lengthText(minutes: item.minutes))")
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
            }
            .accessibilityElement(children: .combine)

            ChoicePicker(choice: $choice, id: item.id)

            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                destination(palette: palette)
                if !reason.isEmpty {
                    Text(reason)
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .accessibilityIdentifier("replan.reason.\(item.id)")
                }
            }
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("replan.row.\(item.id)")
    }

    @ViewBuilder
    private func destination(palette: Tokens.Palette) -> some View {
        let text = ReplanPlanner.destinationText(entry)
        if entry.destination == .noRoom {
            WarningChip(text: text)
                .accessibilityIdentifier("replan.dest.\(entry.item.id)")
        } else {
            Label {
                Text(text)
                    .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(palette.ink)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("replan.dest.\(entry.item.id)")
        }
    }

    private var symbol: String {
        switch entry.destination {
        case .slot: return "arrow.forward.circle.fill"
        case .noRoom: return "exclamationmark.circle"
        case .off: return "tray.and.arrow.down"
        case .stays: return "pin"
        }
    }
}

/// Now, Later and Keep as one three-way switch: direct, no wheel. The chosen one is the ink
/// thumb, which slides between segments (it jumps with Reduce Motion).
struct ChoicePicker: View {
    @Binding var choice: ReplanChoice
    let id: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumb

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 2))
            : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(ReplanChoice.allCases) { option in
                let selected = option == choice
                Button {
                    withAnimation(Motion.state(reduceMotion)) { choice = option }
                } label: {
                    Text(option.title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(selected ? palette.buttonInk : palette.ink)
                        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target - 6)
                        .background {
                            if selected {
                                Capsule().fill(palette.button)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("replan.\(id).\(option.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Tokens.Size.target / 2, style: .continuous)
            .fill(palette.ink.opacity(Tokens.Alpha.wash)))
    }
}

/// Press feedback without dimming the label: a slight scale, 120 ms (none with Reduce Motion).
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration)
    }
}

private struct PressableBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(Motion.press(reduceMotion), value: configuration.isPressed)
    }
}
