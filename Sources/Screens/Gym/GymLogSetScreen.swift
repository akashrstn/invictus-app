import SwiftUI

/// Pick 14B: two thumb columns, reps on the left and weight on the right, each with a tall plus
/// above the number and a tall minus below, last session's best under each number. Save set is
/// the main button in the day's accent. Works offline: the set is saved on the phone and queued.
struct GymLogSetScreen: View {
    @Environment(AppModel.self) private var model
    let split: GymSplit
    let slot: GymSlot
    let setNo: Int
    @Binding var route: GymRoute
    @State private var reps: Int = 0
    @State private var weight: Double? = nil
    @State private var ready = false
    @State private var savedAt = Date.distantPast

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let accent = GymAccent.color(for: split.name, index: gym.payload.splits.firstIndex(of: split) ?? 0)
        let name = gym.chosen(slot)
        let ex = gym.exercise(name)
        let logged = gym.loggedSets(name, split: split.name)
        let last = gym.lastTime(name)?.sets.first { $0.setNo == setNo }
        let planned = max(slot.plannedSets, setNo)
        let position = (split.slots.firstIndex(of: slot) ?? 0) + 1
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack {
                GymBackButton(title: name, identifier: "gym.log.back") { route = .exercise(slot: slot.key) }
                Spacer()
                Text("\(position) of \(split.slots.count)")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
            }
            HStack(spacing: Tokens.Space.s3) {
                Text("Set \(setNo) of \(planned)")
                    .scaledDisplay(Tokens.Text.xxl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.gym.log")
                Spacer()
                HStack(spacing: Tokens.Space.s1) {
                    ForEach(1...planned, id: \.self) { n in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(logged.contains { $0.setNo == n } ? accent : palette.neutral)
                            .frame(width: 22, height: 8)
                    }
                }
                .accessibilityHidden(true)
            }
            GymRestBar(accent: accent, id: "gym.log.rest")
            // The rest bar takes a row's room, so then only the two sets just done stay above.
            let done = logged.filter { $0.setNo != setNo }
            let others = model.rest.rest == nil ? done : Array(done.suffix(2))
            if !others.isEmpty {
                VStack(spacing: 0) {
                    ForEach(others) { set in
                        HStack {
                            Text("Set \(set.setNo)")
                                .scaledFont(Tokens.Text.md)
                                .foregroundStyle(palette.muted)
                                .frame(minWidth: 52, alignment: .leading)
                            Text(GymLogSetScreen.line(set, unit: ex.unit))
                                .scaledDisplay(Tokens.Text.md, weight: .semibold)
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(accent).accessibilityHidden(true)
                        }
                        .frame(minHeight: Tokens.Size.target)
                    }
                }
                .padding(.horizontal, Tokens.Space.s4)
                .card(fill: palette.paper3)
            }
            Spacer(minLength: Tokens.Space.s3)
            HStack(alignment: .top, spacing: Tokens.Space.s3) {
                GymStepperColumn(
                    title: "Reps", value: "\(reps)", unit: nil,
                    last: last.map { "Last Time \($0.reps)" } ?? ex.best.map { "Last Best \($0.reps)" },
                    id: "reps",
                    plus: { reps = min(reps + 1, 200) },
                    minus: { reps = max(reps - 1, 0) })
                GymStepperColumn(
                    title: "Weight", value: weight.map { GymFormat.number($0) } ?? "None", unit: weight == nil ? nil : ex.unit,
                    last: last.map { $0.weight.map { "Last Time \(GymFormat.number($0)) \(ex.unit)" } ?? "Last Time None" }
                        ?? ex.best.flatMap { $0.weight }.map { "Last Best \(GymFormat.number($0)) \(ex.unit)" },
                    id: "weight",
                    plus: { weight = ((weight ?? 0) + ex.step).rounded(toPlaces: 2) },
                    minus: {
                        guard let current = weight else { return }
                        let next = (current - ex.step).rounded(toPlaces: 2)
                        weight = next > 0 ? next : nil
                    })
            }
            HStack(spacing: Tokens.Space.s3) {
                if logged.contains(where: { $0.setNo == setNo }) {
                    Button("Clear") {
                        gym.clear(exercise: name, setNo: setNo, split: split.name)
                        model.rest.setCleared(exercise: name, setNo: setNo)
                        if gym.isTraining(split) { 
                            model.rest.setNext(gym.whatIsNext(after: slot, in: split), set: gym.nextSet(after: slot, in: split))
                        }
                        route = .exercise(slot: slot.key)
                    }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .frame(width: 110)
                    .accessibilityIdentifier("gym.clearSet")
                }
                Button("Save Set") {
                    // The next set comes up under the same finger: a double tap saves one.
                    guard Date().timeIntervalSince(savedAt) > 0.6 else { return }
                    savedAt = Date()
                    let target = gym.target(for: slot, exercise: name)
                    let corrects = logged.contains { $0.setNo == setNo }
                    gym.log(exercise: name, setNo: setNo, reps: reps, weight: weight, split: split.name, target: target)
                    Haptics.play(.done)
                    if !corrects, gym.isTraining(split) {
                        model.rest.start(exercise: name, setNo: setNo, next: gym.whatIsNext(after: slot, in: split),
                                         set: gym.nextSet(after: slot, in: split))
                    }
                    route = setNo < planned ? .log(slot: slot.key, setNo: setNo + 1) : .exercise(slot: slot.key)
                }
                .buttonStyle(GymAccentButtonStyle(accent: accent))
                .accessibilityIdentifier("gym.saveSet")
            }
            // Leaves room for the floating + at the bottom right.
            .padding(.trailing, 72)
            .padding(.bottom, Tokens.Space.s4)
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // One page that must fit without scrolling, so its text stops growing here.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear { fill(gym: gym, name: name) }
        .onChange(of: setNo) { _, _ in fill(gym: gym, name: name) }
    }

    /// Starts from the set already logged, else the target (the accepted weight and target reps).
    private func fill(gym: GymStore, name: String) {
        let first = GymLogSetScreen.firstValues(logged: gym.loggedSets(name, split: split.name), setNo: setNo,
                                                target: gym.target(for: slot, exercise: name))
        reps = first.reps
        weight = first.weight
        ready = true
    }

    /// What the columns start on: the set as logged; else the target's reps with the weight of the
    /// set saved just before (he keeps the bar loaded); else the target.
    static func firstValues(logged: [LocalGymSet], setNo: Int, target: GymSet) -> GymSet {
        if let done = logged.first(where: { $0.setNo == setNo }) { return GymSet(reps: done.reps, weight: done.weight) }
        if let before = logged.last(where: { $0.setNo < setNo }) { return GymSet(reps: target.reps, weight: before.weight) }
        return target
    }

    static func line(_ set: LocalGymSet, unit: String) -> String {
        guard let weight = GymFormat.weight(set.weight, unit: unit) else { return GymFormat.reps(set.reps) }
        return "\(GymFormat.reps(set.reps)) at \(weight)"
    }
}

/// One thumb column: a tall plus, the number (unit beside it), last best, a tall minus.
struct GymStepperColumn: View {
    let title: String
    let value: String
    let unit: String?
    let last: String?
    let id: String
    let plus: () -> Void
    let minus: () -> Void

    var body: some View {
        let palette = Tokens.Palette.dark
        VStack(spacing: Tokens.Space.s2) {
            Text(title).scaledFont(Tokens.Text.md, weight: .semibold).foregroundStyle(palette.ink)
            stepButton("plus", action: plus).accessibilityIdentifier("gym.\(id).plus")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .scaledDisplay(Tokens.Text.hero)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityIdentifier("gym.\(id).value")
                if let unit { Text(unit).scaledDisplay(Tokens.Text.xl, digits: false) }
            }
            .foregroundStyle(palette.ink)
            .padding(.top, Tokens.Space.s2)
            Text(last ?? " ")
                .scaledFont(Tokens.Text.sm)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(palette.muted)
            stepButton("minus", action: minus).accessibilityIdentifier("gym.\(id).minus")
        }
        .frame(maxWidth: .infinity)
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .scaledFont(Tokens.Text.xxl, weight: .semibold)
                .foregroundStyle(Tokens.Palette.dark.ink)
                .frame(maxWidth: .infinity, minHeight: 72)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(Tokens.Palette.dark.ink.opacity(Tokens.Alpha.wash)))
                .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "plus" ? "\(title) up" : "\(title) down")
    }
}

extension Double {
    /// Rounded to `places` decimals, to keep weights free of float noise (62.5, not 62.49999).
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}
