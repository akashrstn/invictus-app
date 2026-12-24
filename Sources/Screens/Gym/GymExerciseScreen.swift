import Charts
import SwiftUI

/// Back control used on the gym screens: a chevron and where it goes back to.
struct GymBackButton: View {
    let title: String
    /// The exercise stays in place under the set screen, so each screen's button has its own name.
    var identifier = "gym.back"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.s1) {
                Image(systemName: "chevron.left").scaledFont(17, weight: .semibold)
                Text(title).scaledFont(Tokens.Text.md, weight: .semibold).lineLimit(1)
            }
            .foregroundStyle(Tokens.Palette.dark.ink)
            .frame(minHeight: Tokens.Size.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// A pill in the day's accent with near-black text: the main button on a gym screen (N10 picks).
struct GymAccentButtonStyle: ButtonStyle {
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(Tokens.Gym.on)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control)
            .padding(.horizontal, Tokens.Space.s4)
            .background(Capsule().fill(accent))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? Tokens.Alpha.pressed : 1)
    }
}

/// One of a few choices, in the look of Today's Compact and Detailed switch: a capsule as wide as
/// the screen, the choice in the day's accent, each side a full touch target.
struct GymChoiceBar<Option: Hashable>: View {
    let label: String
    let options: [Option]
    let title: (Option) -> String
    let selected: Option
    let accent: Color
    let choose: (Option) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumb

    var body: some View {
        let palette = Tokens.Palette.dark
        HStack(spacing: Tokens.Space.s1) {
            ForEach(options, id: \.self) { option in
                let on = option == selected
                Button {
                    withAnimation(reduceMotion ? nil : Motion.state(false)) { choose(option) }
                } label: {
                    Text(title(option))
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(on ? Tokens.Gym.on : palette.ink)
                        .padding(.horizontal, Tokens.Space.s2)
                        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                        .background {
                            if on {
                                Capsule().fill(accent)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(palette.paper2))
        .overlay(Capsule().stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Pick 13C: progress leads as a line chart, then today's suggested step, then the set rows,
/// then the last sessions. No tab bar here; the + stays.
struct GymExerciseScreen: View {
    @Environment(AppModel.self) private var model
    let split: GymSplit
    let slot: GymSlot
    @Binding var route: GymRoute
    @State private var range: GymChartRange = .weeks12
    /// The exercises whose suggestion he answered here, so they do not ask again. By name: the other
    /// one of a pick-one has a question of its own.
    @State private var answered: Set<String> = []

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let accent = GymAccent.color(for: split.name, index: gym.payload.splits.firstIndex(of: split) ?? 0)
        let name = gym.chosen(slot)
        let ex = gym.exercise(name)
        let logged = gym.loggedSets(name, split: split.name)
        let position = (split.slots.firstIndex(of: slot) ?? 0) + 1
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                HStack {
                    GymBackButton(title: split.name) { route = .split }
                    Spacer()
                    Text("\(position) of \(split.slots.count)")
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                }
                GymRestBar(accent: accent, id: "gym.exercise.rest")
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    Text(name)
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.gym.exercise")
                    if !ex.detail.isEmpty {
                        Text(ex.detail).scaledFont(Tokens.Text.sm).foregroundStyle(palette.muted)
                    }
                    if !ex.how.isEmpty {
                        Text(ex.how).scaledFont(Tokens.Text.sm).foregroundStyle(palette.muted)
                    }
                    if let warmup = GymFormat.warmup(ex.warmup, unit: ex.unit) {
                        Text(warmup)
                            .scaledFont(Tokens.Text.sm, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .accessibilityIdentifier("gym.warmup")
                    }
                    if ex.missing || !slot.given || ex.weight == nil && ex.equipment.lowercased() != "bodyweight" {
                        Text(GymExerciseScreen.gapLine(ex: ex, slot: slot))
                            .scaledFont(Tokens.Text.sm, weight: .semibold)
                            .foregroundStyle(palette.muted)
                            .accessibilityIdentifier("gym.gap")
                    }
                }

                if slot.isPickOne {
                    GymChoiceBar(label: "Exercise", options: slot.options, title: { $0 }, selected: gym.chosen(slot),
                                 accent: accent) { pick in
                        gym.swap(slot: slot, to: pick, split: split.name)
                        // The rest named the other one as what comes next.
                        if model.rest.rest?.next == name { model.rest.setNext(pick) }
                    }
                    .accessibilityIdentifier("gym.pick")
                }

                GymProgressChart(points: ex.trend, accent: accent, range: $range)

                if let suggestion = ex.suggestion, !answered.contains(name) {
                    GymSuggestionCard(ex: ex, slot: slot, suggestion: suggestion, accent: accent) { weight in
                        answered.insert(name)
                        if let weight {
                            gym.acceptTarget(exercise: name, weight: weight, reps: suggestion.reps)
                        } else {
                            // Staying is an answer too: kept as the target, so it is not asked again.
                            gym.acceptTarget(exercise: name, weight: ex.weight, reps: ex.workingReps(in: slot))
                        }
                    }
                }

                GymSetRows(slot: slot, exercise: ex, logged: logged, lastTime: gym.lastTime(name), accent: accent) { setNo in
                    route = .log(slot: slot.key, setNo: setNo)
                }

                if !ex.history.isEmpty {
                    Text("Last sessions")
                        .scaledDisplay(Tokens.Text.sm, weight: .semibold, digits: false)
                        .foregroundStyle(accent)
                        .padding(.top, Tokens.Space.s3)
                    ForEach(ex.history, id: \.sessionId) { past in
                        HStack {
                            Text(GymFormat.day(past.day)).scaledFont(Tokens.Text.sm).foregroundStyle(palette.muted)
                            Spacer()
                            Text(GymFormat.setsLine(past.sets, unit: ex.unit))
                                .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                                .foregroundStyle(palette.ink)
                        }
                        .frame(minHeight: 32)
                    }
                }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
            .padding(.bottom, Tokens.Space.s7 * 2)
        }
        .statusBarPaper(Tokens.Palette.dark.paper)
    }

    /// What is still missing from his notes, said plainly (placeholders, not blockers).
    static func gapLine(ex: GymExercise, slot: GymSlot) -> String {
        if ex.missing { return "No exercise note yet, so there is no weight." }
        if !slot.given { return "Sets and reps are not in the split yet; 3 sets shown for now." }
        return "No weight in the note yet. Log what you lift and accept it as the target."
    }
}

/// "3 × 8 at 30 kg today?" with the reason, and the two answers side by side.
struct GymSuggestionCard: View {
    let ex: GymExercise
    let slot: GymSlot
    let suggestion: GymSuggestion
    let accent: Color
    /// The weight he chose, or nil for "stay".
    let answer: (Double?) -> Void

    var body: some View {
        let palette = Tokens.Palette.dark
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            if let headline = GymSuggestionCard.headline(slot: slot, suggestion: suggestion, unit: ex.unit) {
                Text(headline)
                    .scaledDisplay(Tokens.Text.lg, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("gym.suggestion")
            }
            if !suggestion.reason.isEmpty {
                Text(suggestion.reason).scaledFont(Tokens.Text.sm).foregroundStyle(palette.muted)
            }
            if suggestion.asksForDecision, let weight = suggestion.weight {
                HStack(spacing: Tokens.Space.s2) {
                    Button("Use \(GymFormat.weight(weight, unit: ex.unit) ?? "")") { answer(weight) }
                        .buttonStyle(GymAccentButtonStyle(accent: accent))
                        .accessibilityIdentifier("gym.useTarget")
                    Button(stayTitle) { answer(nil) }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("gym.stayTarget")
                }
                .padding(.top, Tokens.Space.s1)
            }
        }
        .padding(.top, Tokens.Space.s2)
    }

    /// "3 × 5 at 60 kg today?", asked only when there is a change to decide on. The reps are the suggestion's, else the split's; with neither, only
    /// the weight is asked ("60 kg today?"), and with nothing to ask there is no headline (testers,
    /// 5 Dec: "3 × ? at 60 kg today?").
    static func headline(slot: GymSlot, suggestion: GymSuggestion, unit: String) -> String? {
        let weight = GymFormat.weight(suggestion.weight, unit: unit)
        let today = suggestion.asksForDecision ? "today?" : "today"
        guard let reps = suggestion.reps ?? slot.repsHigh else { return weight.map { "\($0) \(today)" } }
        let sets = slot.sets.map { "\($0) × " } ?? ""
        guard let weight else { return "\(sets)\(reps) \(today)" }
        return "\(sets)\(reps) at \(weight) \(today)"
    }

    private var stayTitle: String {
        guard let current = GymFormat.weight(ex.weight, unit: ex.unit) else { return "Stay" }
        return "Stay at \(current)"
    }
}

/// One row per planned set: ticked with what was lifted, or the target still to do.
struct GymSetRows: View {
    let slot: GymSlot
    let exercise: GymExercise
    let logged: [LocalGymSet]
    var lastTime: GymHistorySession?
    let accent: Color
    let open: (Int) -> Void
    @ScaledMetric(relativeTo: .title) private var setWidth: CGFloat = 52

    var body: some View {
        let palette = Tokens.Palette.dark
        let count = max(slot.plannedSets, (logged.map { $0.setNo }.max() ?? 0))
        VStack(spacing: 0) {
            ForEach(1...count, id: \.self) { setNo in
                let done = logged.first { $0.setNo == setNo }
                Button {
                    open(setNo)
                } label: {
                    HStack(spacing: Tokens.Space.s3) {
                        Image(systemName: done == nil ? "circle" : "checkmark.circle.fill")
                            .scaledFont(22)
                            .foregroundStyle(done == nil ? palette.muted : accent)
                            .accessibilityHidden(true)
                        Text("Set \(setNo)")
                            .scaledFont(Tokens.Text.md)
                            .foregroundStyle(palette.muted)
                            .frame(width: setWidth, alignment: .leading)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(line(done: done))
                                .scaledDisplay(Tokens.Text.md, weight: .semibold)
                                .foregroundStyle(done == nil ? palette.muted : palette.ink)
                            if let last = GymFormat.lastTime(lastTime, setNo: setNo, unit: exercise.unit) {
                                Text(last)
                                    .scaledFont(Tokens.Text.sm, digits: true)
                                    .foregroundStyle(palette.muted)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, Tokens.Space.s1)
                    .frame(minHeight: Tokens.Size.target)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("gym.set.\(setNo)")
                .accessibilityValue(done == nil ? "to do" : "done")
                if setNo < count {
                    Rectangle().fill(palette.ink.opacity(Tokens.Alpha.rule)).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .card(fill: palette.paper3)
    }

    private func line(done: LocalGymSet?) -> String {
        if let done {
            guard let weight = GymFormat.weight(done.weight, unit: exercise.unit) else { return GymFormat.reps(done.reps) }
            return "\(GymFormat.reps(done.reps)) at \(weight)"
        }
        let reps = exercise.workingReps(in: slot)
        let target = reps.map { GymFormat.reps($0) } ?? "Reps"
        guard let weight = GymFormat.weight(exercise.weight, unit: exercise.unit) else { return target }
        return "\(target) at \(weight)"
    }
}

enum GymChartRange: String, CaseIterable, Identifiable {
    case weeks4 = "4W"
    case weeks12 = "12W"
    case year = "1Y"
    case all = "All"
    var id: String { rawValue }

    /// "in the last 4 weeks"
    var words: String {
        switch self {
        case .weeks4: return "4 weeks"
        case .weeks12: return "12 weeks"
        case .year, .all: return "year"
        }
    }

    /// Days back from today, nil for all.
    var days: Int? {
        switch self {
        case .weeks4: return 28
        case .weeks12: return 84
        case .year: return 365
        case .all: return nil
        }
    }
}

/// Top set and estimated 1RM on one kg axis, each new best marked PR (pick 13C).
struct GymProgressChart: View {
    let points: [GymTrendPoint]
    let accent: Color
    @Binding var range: GymChartRange

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let top: Double?
        let e1rm: Double?
        let isPR: Bool
    }

    var body: some View {
        let palette = Tokens.Palette.dark
        let byReps = GymProgressChart.countsReps(points)
        let shown = visible(byReps: byReps)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            GymChoiceBar(label: "Range", options: GymChartRange.allCases, title: { $0.rawValue }, selected: range,
                         accent: accent) { range = $0 }
            .accessibilityIdentifier("gym.range")
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                HStack(spacing: Tokens.Space.s4) {
                    if byReps {
                        legend(color: accent, title: "Top set", value: shown.last?.top.map { GymFormat.reps(Int($0)) })
                    } else {
                        legend(color: accent, title: "Top set", value: GymFormat.weight(shown.last?.top))
                        legend(color: palette.ink, title: "Est. 1RM", value: GymFormat.weight(shown.last?.e1rm))
                    }
                }
                if let gap = GymProgressChart.gap(all: points.filter { byReps ? $0.reps != nil : $0.top != nil }.count,
                                                  shown: shown.filter { $0.top != nil }.count, range: range) {
                    Text(gap)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                } else {
                    Chart {
                        ForEach(shown) { point in
                            if let e1rm = point.e1rm {
                                LineMark(x: .value("Day", point.date), y: .value("kg", e1rm), series: .value("Line", "1RM"))
                                    .foregroundStyle(palette.ink)
                                    .lineStyle(StrokeStyle(lineWidth: 2))
                            }
                            if let top = point.top {
                                LineMark(x: .value("Day", point.date), y: .value("kg", top), series: .value("Line", "Top"))
                                    .foregroundStyle(accent)
                                    .lineStyle(StrokeStyle(lineWidth: 3))
                                if point.isPR {
                                    PointMark(x: .value("Day", point.date), y: .value("kg", top))
                                        .foregroundStyle(accent)
                                        .annotation(position: .top) {
                                            Text("PR").scaledFont(Tokens.Text.xs, weight: .semibold).foregroundStyle(accent)
                                        }
                                }
                            }
                        }
                    }
                    .chartLegend(.hidden)
                    .frame(height: 140)
                }
            }
            .padding(Tokens.Space.s4)
            .card(fill: palette.paper3)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("gym.chart")
        }
    }

    /// An exercise never done with a weight is followed by its reps.
    static func countsReps(_ points: [GymTrendPoint]) -> Bool {
        !points.isEmpty && points.allSatisfy { $0.top == nil }
    }

    /// Why there is no line, or nil when there is one: too few sessions at all, or in this range.
    static func gap(all: Int, shown: Int, range: GymChartRange) -> String? {
        if shown >= 2 { return nil }
        if all == 0 { return "No sessions yet. The chart starts after the first." }
        if all == 1 { return "One session so far. The line starts after the next." }
        return (shown == 0 ? "No sessions" : "One session") + " in the last \(range.words). A longer range shows the rest."
    }

    private func legend(color: Color, title: String, value: String?) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 16, height: 3)
            Text(title).scaledFont(Tokens.Text.sm, weight: .semibold)
            if let value { Text(value).scaledDisplay(Tokens.Text.sm, weight: .semibold) }
        }
        .foregroundStyle(Tokens.Palette.dark.ink)
    }

    private func visible(byReps: Bool) -> [Point] {
        var best = -Double.infinity
        var all: [Point] = []
        for (index, p) in points.enumerated() {
            guard let date = DayKey.date(day: p.day, hour: 12, minute: 0) else { continue }
            var isPR = false
            let top = byReps ? p.reps.map(Double.init) : p.top
            if let top {
                // A new best after the first session is a PR.
                if top > best && index > 0 { isPR = true }
                best = max(best, top)
            }
            all.append(Point(id: index, date: date, top: top, e1rm: p.e1rm, isPR: isPR))
        }
        guard let days = range.days else { return all }
        let from = Date().addingTimeInterval(-Double(days) * 86_400)
        return all.filter { $0.date >= from }
    }
}
