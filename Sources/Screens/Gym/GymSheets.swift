import SwiftUI

/// Any number at all, typed. The first digit replaces what was there. The weights he used lately are
/// one tap each.
struct GymKeypad: View {
    @Environment(\.dismiss) private var dismiss
    let field: GymTyping
    let start: Double
    let recent: [Double]
    let use: (Double) -> Void
    @State private var text = ""

    var body: some View {
        let palette = Tokens.Palette.dark
        VStack(spacing: Tokens.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(text.isEmpty ? GymFormat.number(start) : text)
                    .scaledDisplay(Tokens.Text.hero)
                    .foregroundStyle(text.isEmpty ? palette.muted : palette.ink)
                    .accessibilityIdentifier("gym.keypad.value")
                Text(field == .weight ? "kg" : "Reps")
                    .scaledFont(Tokens.Text.lg, weight: .medium)
                    .foregroundStyle(palette.muted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            if !recent.isEmpty {
                HStack(spacing: Tokens.Space.s2) {
                    ForEach(recent, id: \.self) { weight in
                        Button("\(GymFormat.number(weight)) kg") { finish(weight) }
                            .buttonStyle(PillButtonStyle(primary: false))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityIdentifier("gym.keypad.recent.\(GymFormat.number(weight))")
                    }
                }
            }
            Grid(horizontalSpacing: Tokens.Space.s2, verticalSpacing: Tokens.Space.s2) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                    GridRow { ForEach(row, id: \.self) { key($0) } }
                }
                GridRow {
                    if field == .weight { key(".") } else { Color.clear.frame(height: 54) }
                    key("0")
                    key("⌫") // not a label
                }
            }
            Button(field == .weight ? "Use This Weight" : "Use These Reps") { finish(GymKeypad.number(text) ?? start) }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("gym.keypad.use")
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.paper2.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .environment(\.colorScheme, .dark)
        .presentationDetents([.height(recent.isEmpty ? 440 : 500)])
        .presentationDragIndicator(.visible)
    }

    private func key(_ key: String) -> some View {
        Button {
            text = GymKeypad.press(key, on: text, decimals: field == .weight)
        } label: {
            Group {
                if key == "⌫" { Image(systemName: "delete.left") } else { Text(key) } // not a label
            }
            .scaledFont(Tokens.Text.xl, weight: .medium, digits: true)
            .foregroundStyle(Tokens.Palette.dark.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Tokens.Palette.dark.ink.opacity(Tokens.Alpha.wash)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(key == "⌫" ? "Delete" : key == "." ? "Point" : key)
        .accessibilityIdentifier("gym.key.\(key == "⌫" ? "delete" : key)")
    }

    private func finish(_ number: Double) {
        use(number)
        dismiss()
    }

    /// What the text is after a key. Two places after the point, and nothing over the server's limits
    /// (1000 kg, 200 reps).
    static func press(_ key: String, on text: String, decimals: Bool) -> String {
        if key == "⌫" { return String(text.dropLast()) }
        if key == "." {
            guard decimals, !text.contains(".") else { return text }
            return text.isEmpty ? "0." : text + "."
        }
        if let point = text.firstIndex(of: "."), text.distance(from: point, to: text.endIndex) > 2 { return text }
        let next = text == "0" ? key : text + key
        return (Double(next) ?? 0) <= (decimals ? 1000 : 200) ? next : text
    }

    static func number(_ text: String) -> Double? { text.isEmpty ? nil : Double(text) }
}

/// The machine is taken, or it hurts today: another exercise for the same muscle, or none.
struct GymSwapSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let split: GymSplit
    let slot: GymSlot
    let pick: (String) -> Void
    let skip: () -> Void

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let now = gym.chosen(slot)
        let others = gym.offers(for: slot, in: split).filter { $0 != now }
        let muscle = gym.exercise(slot.options.first ?? "").muscle
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    Text("Swap \(now)")
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("gym.swap")
                    Text(others.isEmpty ? "Your notes have no other exercise for this muscle."
                                        : "For today only, with the same sets and reps.")
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                }
                Button("Skip It Today") {
                    dismiss()
                    skip()
                }
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityIdentifier("gym.skip")
                if !others.isEmpty {
                    if !muscle.isEmpty {
                        Text("Also for \(muscle.titled)").scaledFont(Tokens.Text.md, weight: .medium).foregroundStyle(palette.ink)
                    }
                    VStack(spacing: 0) {
                        ForEach(others, id: \.self) { name in
                            let ex = gym.exercise(name)
                            Button {
                                dismiss()
                                pick(name)
                            } label: {
                                HStack(spacing: Tokens.Space.s3) {
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(name).scaledFont(Tokens.Text.md, weight: .semibold).foregroundStyle(palette.ink)
                                        Text(GymFormat.lastTime(gym.lastTime(name), unit: ex.unit) ?? ex.equipment.titled)
                                            .scaledFont(Tokens.Text.sm, digits: true)
                                            .foregroundStyle(palette.muted)
                                    }
                                    .multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, Tokens.Space.s4)
                                .padding(.vertical, Tokens.Space.s2)
                                .frame(minHeight: 56)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityIdentifier("gym.swap.\(name)")
                            if name != others.last { RowDivider() }
                        }
                    }
                    .card(fill: palette.paper3)
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
        }
        .background(palette.paper2.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
