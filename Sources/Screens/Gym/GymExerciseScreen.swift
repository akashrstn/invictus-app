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

/// One exercise: today's sets first, why that weight, how to do it, then how it has gone. A page from
/// the day, and a sheet from the workout.
struct GymExerciseScreen: View {
    @Environment(AppModel.self) private var model
    let split: GymSplit
    let slot: GymSlot
    /// Nil on a sheet, which is pulled down.
    let back: (() -> Void)?
    let open: (Int) -> Void
    @State private var range: GymChartRange = .weeks12

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let accent = GymAccent.color(for: split.name, index: gym.payload.splits.firstIndex(of: split) ?? 0)
        let name = gym.chosen(slot)
        let ex = gym.exercise(name)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                if let back {
                    HStack {
                        GymBackButton(title: split.name, action: back)
                        Spacer()
                        GymRestLeft()
                    }
                }
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    Text(name)
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.gym.exercise")
                    if !ex.detail.isEmpty {
                        Text(ex.detail.titled).scaledFont(15, relativeTo: .subheadline).foregroundStyle(palette.muted)
                    }
                }

                if slot.isPickOne {
                    GymChoiceBar(label: "Exercise", options: slot.options, title: { $0 }, selected: name,
                                 accent: accent) { pick in
                        gym.swap(slot: slot, to: pick, split: split.name)
                        // The rest named the other one as what comes next.
                        if model.rest.rest?.next == name { model.rest.setNext(pick, set: gym.nextSet(after: slot, in: split)) }
                    }
                    .accessibilityIdentifier("gym.pick")
                }

                today(ex, accent: accent)

                GymSetRows(slot: slot, exercise: ex, logged: gym.loggedSets(name, split: split.name), lastTime: gym.lastTime(name),
                           accent: accent, aim: { gym.startValues(for: slot, setNo: $0, split: split.name) }, open: open)

                howTo(ex)

                VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                    heading("Progress")
                    GymProgressChart(points: ex.trend, accent: accent, range: $range)
                }

                if !ex.history.isEmpty {
                    VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                        heading("Last Sessions")
                        VStack(spacing: 0) {
                            ForEach(ex.history, id: \.sessionId) { past in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(GymFormat.day(past.day)).scaledFont(15, relativeTo: .subheadline).foregroundStyle(palette.muted)
                                    Spacer()
                                    Text(GymFormat.setsLine(past.sets, unit: ex.unit))
                                        .scaledFont(15, weight: .semibold, relativeTo: .subheadline, digits: true)
                                        .foregroundStyle(palette.ink)
                                        .multilineTextAlignment(.trailing)
                                }
                                .padding(.horizontal, Tokens.Space.s4)
                                .padding(.vertical, Tokens.Space.s3)
                                if past.sessionId != ex.history.last?.sessionId { RowDivider() }
                            }
                        }
                        .card(fill: palette.paper3)
                    }
                }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.top, back == nil ? Tokens.Space.s5 : Tokens.Space.s2)
            .padding(.bottom, Tokens.Space.s7 * 2)
        }
        .statusBarPaper(palette.paper)
    }

    /// "3 × 8 at 52.5 kg" and why.
    @ViewBuilder
    private func today(_ ex: GymExercise, accent: Color) -> some View {
        let palette = Tokens.Palette.dark
        let target = model.gym.target(for: slot, exercise: ex.name)
        let isDone = model.gym.isDone(slot, split: split.name)
        let goesUp = ex.suggestion?.change == "up" && !isDone
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if goesUp {
                    Image(systemName: "arrow.up").scaledFont(17, weight: .semibold).foregroundStyle(accent).accessibilityHidden(true)
                }
                Text(isDone ? "Done Today" : GymFormat.today(slot, target, unit: ex.unit))
                    .scaledDisplay(Tokens.Text.lg)
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("gym.suggestion")
            }
            if let gap = GymExerciseScreen.gapLine(ex: ex, slot: slot) {
                Text(gap)
                    .scaledFont(15, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("gym.gap")
            } else if !isDone, let reason = ex.suggestion?.reason, !reason.isEmpty {
                Text(reason).scaledFont(15, relativeTo: .subheadline, digits: true).foregroundStyle(palette.muted)
            }
        }
    }

    @ViewBuilder
    private func howTo(_ ex: GymExercise) -> some View {
        let palette = Tokens.Palette.dark
        if !ex.how.isEmpty || !ex.focus.isEmpty {
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                heading("How to Do It")
                if !ex.focus.isEmpty {
                    Text(ex.focus).scaledFont(Tokens.Text.md, weight: .medium).foregroundStyle(palette.ink)
                }
                if !ex.how.isEmpty {
                    Text(ex.how).scaledFont(Tokens.Text.md).foregroundStyle(ex.focus.isEmpty ? palette.ink : palette.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .scaledFont(Tokens.Text.md, weight: .medium)
            .foregroundStyle(Tokens.Palette.dark.ink)
            .accessibilityAddTraits(.isHeader)
    }

    /// What is still missing from his notes, said plainly; nil when nothing is.
    static func gapLine(ex: GymExercise, slot: GymSlot) -> String? {
        if ex.missing { return "This exercise has no note yet, so there is no weight." }
        if !slot.given { return "Your split has no sets and reps for it yet, so 3 sets show for now." }
        if ex.weight == nil && !ex.isBodyweight { return "Your note has no weight yet. What you lift today becomes it." }
        return nil
    }
}

/// One row per planned set: ticked with what was lifted, or the target still to do.
struct GymSetRows: View {
    let slot: GymSlot
    let exercise: GymExercise
    let logged: [LocalGymSet]
    var lastTime: GymHistorySession?
    let accent: Color
    /// What a set not done yet starts on.
    let aim: (Int) -> GymSet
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
                            Text(line(setNo, done: done))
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
                    .padding(.vertical, Tokens.Space.s2)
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

    private func line(_ setNo: Int, done: LocalGymSet?) -> String {
        let set = done.map { GymSet(reps: $0.reps, weight: $0.weight) } ?? aim(setNo)
        return GymFormat.lift(set.reps, set.weight, unit: exercise.unit)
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
        case .weeks4: return "4 weeks" // in a sentence
        case .weeks12: return "12 weeks" // in a sentence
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
            // Nothing to choose from until there is a line.
            if points.count >= 2 {
                GymChoiceBar(label: "Range", options: GymChartRange.allCases, title: { $0.rawValue }, selected: range,
                             accent: accent) { range = $0 }
                .accessibilityIdentifier("gym.range")
            }
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                HStack(spacing: Tokens.Space.s4) {
                    if byReps {
                        legend(color: accent, title: "Top Set", value: shown.last?.top.map { GymFormat.reps(Int($0)) })
                    } else {
                        legend(color: accent, title: "Top Set", value: GymFormat.weight(shown.last?.top))
                        legend(color: palette.ink, title: "Est. 1RM", value: GymFormat.weight(shown.last?.e1rm))
                    }
                }
                if let gap = GymProgressChart.gap(all: points.filter { byReps ? $0.reps != nil : $0.top != nil }.count,
                                                  shown: shown.filter { $0.top != nil }.count, range: range) {
                    Text(gap)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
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
                    // From near his own numbers: from zero every step up looks flat.
                    .chartYScale(domain: .automatic(includesZero: false))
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
        return (shown == 0 ? "No sessions" : "One session") + " in the last \(range.words). A longer range shows the rest." // in a sentence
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
        let from = AppClock.now().addingTimeInterval(-Double(days) * 86_400)
        return all.filter { $0.date >= from }
    }
}
