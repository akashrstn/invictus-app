import SwiftUI

/// The end of a workout: the time, the sets, what beat his best, and the weight for next time on each
/// exercise. One button finishes and writes those weights into his notes. A tap on a weight turns the change
/// off: a step up stays at today's weight, any other stays at his note's.
struct GymRecapScreen: View {
    @Environment(AppModel.self) private var model
    let split: GymSplit
    let back: () -> Void
    let done: () -> Void
    /// The exercises whose change he turned off.
    @State private var kept: Set<String> = []

    /// One exercise as it was lifted, and what comes of it.
    struct Row: Identifiable, Equatable {
        var name: String
        var unit: String
        var lifted: String
        var next: GymPlan.NextTime?
        /// The note says something else, so there is something to save.
        var isNew: Bool
        /// What it stays on when he turns the change off.
        var stay: GymSet?
        var id: String { name }
    }

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let index = gym.payload.splits.firstIndex(of: split) ?? 0
        let accent = GymAccent.color(for: split.name, index: index)
        let rows = GymRecapScreen.rows(split, gym: gym)
        let count = gym.setCount(split)
        let left = split.slots.filter { !gym.isDone($0, split: split.name) && !gym.isSkipped($0, split: split.name) }.map { gym.chosen($0) }
        VStack(spacing: 0) {
            ScreenScroll {
                VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                    GymBackButton(title: left.isEmpty ? split.name : "Keep Going", identifier: "gym.recap.back", action: back)
                    summary(left: left, count: count, light: GymAccent.light(for: split.name, index: index), accent: accent)
                    if !left.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Still to Do").scaledFont(Tokens.Text.sm).foregroundStyle(palette.muted)
                            Text(left.joined(separator: ", "))
                                .scaledFont(Tokens.Text.md, weight: .medium)
                                .foregroundStyle(palette.ink)
                                .accessibilityIdentifier("gym.recap.left")
                        }
                    }
                    if !rows.isEmpty {
                        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                            Text("Next Time")
                                .scaledFont(Tokens.Text.md, weight: .medium)
                                .foregroundStyle(palette.ink)
                                .accessibilityAddTraits(.isHeader)
                            VStack(spacing: 0) {
                                ForEach(rows) { row in
                                    line(row, accent: accent)
                                    if row != rows.last { RowDivider() }
                                }
                            }
                            .card(fill: palette.paper3)
                        }
                    }
                }
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.top, Tokens.Space.s2)
                .padding(.bottom, Tokens.Space.s4)
            }
            Button(buttonTitle(rows, isDone: left.isEmpty || !gym.isTraining(split))) { finish(rows) }
                .buttonStyle(PillButtonStyle())
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.bottom, Tokens.Space.s4)
                .accessibilityIdentifier("gym.recap.finish")
        }
        .statusBarPaper(palette.paper)
    }

    private func summary(left: [String], count: (done: Int, all: Int), light: LightHue, accent: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: NowCard.radius, style: .continuous)
        return VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            if left.isEmpty { GymDrawnTick(accent: accent, size: 56).padding(.bottom, Tokens.Space.s4) }
            Text(left.isEmpty ? "\(split.name) Done" : "Finish \(split.name) Here?")
                .scaledDisplay(Tokens.Text.xxl, digits: false)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.gym.recap")
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s3) {
                GymClock(session: model.gym.session, size: Tokens.Text.xl)
                Text(left.isEmpty ? (count.done == 1 ? "1 Set" : "\(count.done) Sets") : "\(count.done) of \(count.all) Sets")
                    .scaledDisplay(Tokens.Text.xl)
            }
            Text(GymFormat.week(model.gym.sessionsThisWeek))
                .scaledFont(15, relativeTo: .subheadline, digits: true)
        }
        .foregroundStyle(Tokens.Palette.dark.ink)
        .padding(18)
        .padding(.bottom, Tokens.Space.s7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { AreaLight(hue: light, level: left.isEmpty ? 0.4 : 0.2).clipShape(shape) }
        .modifier(CardEdge(shape: shape))
    }

    private func line(_ row: Row, accent: Color) -> some View {
        let palette = Tokens.Palette.dark
        let saves = row.isNew && !kept.contains(row.name)
        return HStack(spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).scaledFont(Tokens.Text.md, weight: .semibold).foregroundStyle(palette.ink)
                Text(row.lifted).scaledFont(Tokens.Text.sm, digits: true).foregroundStyle(palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let next = row.next, let weight = GymFormat.weight(saves || !row.isNew ? next.weight : row.stay?.weight ?? next.weight, unit: row.unit) {
                if row.isNew {
                    Button {
                        if saves { kept.insert(row.name) } else { kept.remove(row.name) }
                    } label: {
                        HStack(spacing: 6) {
                            if next.goesUp && saves { Image(systemName: "arrow.up").accessibilityLabel("Up to") }
                            Text(weight)
                        }
                        .scaledFont(15, weight: .semibold, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(saves ? Tokens.Gym.on : palette.muted)
                        .padding(.horizontal, Tokens.Space.s3)
                        .frame(minHeight: Tokens.Size.target)
                        .background(Capsule().fill(saves ? accent : palette.ink.opacity(Tokens.Alpha.wash)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint(saves ? "Will be saved. Tap to stay as it was" : "Stays as it was. Tap to change it")
                    .accessibilityAddTraits(saves ? .isSelected : [])
                    .accessibilityIdentifier("gym.recap.next.\(row.name)")
                } else {
                    Text(weight)
                        .scaledFont(15, weight: .semibold, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(palette.muted)
                        .padding(.horizontal, Tokens.Space.s3)
                }
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
    }

    private func buttonTitle(_ rows: [Row], isDone: Bool) -> String {
        let saves = rows.contains(where: \.isNew)
        if isDone { return saves ? "Save Weights" : "Done" }
        return saves ? "Finish and Save Weights" : "Finish Workout"
    }

    private func finish(_ rows: [Row]) {
        let gym = model.gym
        // The weights after the end: the server takes one accepted after the last set as the next target.
        if gym.isTraining(split) {
            gym.end()
            model.rest.stop()
        }
        for row in rows where row.isNew {
            // Also when it stays: with nothing said, the server's rule would step up all the same.
            let choice = kept.contains(row.name) ? row.stay : row.next.map { GymSet(reps: $0.reps ?? 8, weight: $0.weight) }
            if let choice { gym.acceptTarget(exercise: row.name, weight: choice.weight, reps: choice.reps) }
        }
        Haptics.play(.done)
        done()
    }

    /// Every exercise of the day with a set logged, in the day's order.
    static func rows(_ split: GymSplit, gym: GymStore) -> [Row] {
        let now: [Row] = split.slots.compactMap { slot in
            let name = gym.chosen(slot)
            let sets = gym.loggedSets(name, split: split.name)
            guard !sets.isEmpty else { return nil }
            let ex = gym.exercise(name)
            let next = GymPlan.nextTime(slot: slot, exercise: ex, sets: sets)
            let stay: GymSet? = next?.goesUp == true ? GymSet(reps: slot.repsHigh ?? 8, weight: sets.compactMap(\.weight).max())
                : ex.weight.map { GymSet(reps: slot.repsHigh ?? 8, weight: $0) }
            return Row(name: name, unit: ex.unit, lifted: lifted(sets, ex), next: next,
                       isNew: next?.weight != nil && next?.weight != ex.weight,
                       stay: stay)
        }
        // Swapped for another after a set or two: what was lifted still shows.
        let before = gym.swappedAway(split).map { name in
            Row(name: name, unit: gym.exercise(name).unit, lifted: lifted(gym.loggedSets(name, split: split.name), gym.exercise(name)), isNew: false)
        }
        return now + before
    }

    private static func lifted(_ sets: [LocalGymSet], _ ex: GymExercise) -> String {
        GymFormat.setsLine(sets.map { GymHistorySet(setNo: $0.setNo, reps: $0.reps, weight: $0.weight) }, unit: ex.unit)
    }
}
