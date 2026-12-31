import SwiftUI
import UIKit

/// The workout: one screen that always shows the set to do now. The numbers start on what he will
/// most likely lift, so most sets need one tap. Saving moves on by itself: straight to the other
/// exercise of a pair, or to the rest his plan gives, and from the rest to the next set.
struct GymWorkoutScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let split: GymSplit
    @Binding var spot: GymSpot
    let close: () -> Void
    let finish: () -> Void

    /// What he has changed on a set and not saved yet. Until then a set shows what the store starts it on.
    @State private var changed: Changed?
    @State private var typing: GymTyping?
    @State private var showsDay = false
    @State private var showsSwap = false
    @State private var showsDetails = false
    @State private var savedAt = Date.distantPast
    /// The set just saved, for the line on the rest.
    @State private var saved: GymSaved?
    /// The rest that ended while he looked at it: the screen goes on to the set.
    @State private var endedRest: Date?

    private struct Changed: Equatable {
        var spot: GymSpot
        var exercise: String
        var reps: Double
        /// 0 is no weight.
        var weight: Double
    }

    private var now: Changed {
        guard let slot = split.slots.first(where: { $0.key == spot.slot }) else { return Changed(spot: spot, exercise: "", reps: 0, weight: 0) }
        let name = model.gym.chosen(slot)
        if let changed, changed.spot == spot, changed.exercise == name { return changed }
        let first = model.gym.startValues(for: slot, setNo: spot.setNo, split: split.name)
        return Changed(spot: spot, exercise: name, reps: Double(first.reps), weight: first.weight ?? 0)
    }

    private func number(_ path: WritableKeyPath<Changed, Double>) -> Binding<Double> {
        Binding(get: { now[keyPath: path] }, set: { value in
            var next = now
            next[keyPath: path] = value
            changed = next
        })
    }

    private var reps: Double { now.reps }
    private var weight: Double { now.weight }

    var body: some View {
        let palette = Tokens.Palette.dark
        let accent = GymAccent.color(for: split.name, index: model.gym.payload.splits.firstIndex(of: split) ?? 0)
        if let slot = split.slots.first(where: { $0.key == spot.slot }) {
            VStack(spacing: Tokens.Space.s3) {
                header(accent: accent)
                if let rest = restShowing {
                    GymRestView(rest: rest, saved: saved ?? lastSaved(rest), accent: accent,
                                change: { spot = $0 }, skip: { model.rest.stop() })
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    set(slot: slot, accent: accent)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 24)))
                }
            }
            .padding(.top, Tokens.Space.s2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(palette.ink)
            // One page that must fit, with the numbers in reach: its text stops growing here.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .animation(Motion.state(reduceMotion), value: restShowing?.startedAt)
            .animation(Motion.state(reduceMotion), value: spot)
            .task(id: model.rest.rest?.endsAt) { await waitForRest() }
            // The rest now leads to another set: this screen with it, if it was on that rest.
            .onChange(of: model.rest.rest?.set) { old, new in
                if let old, let new, new.split == split.name, old.slot == spot.slot, old.setNo == spot.setNo {
                    spot = GymSpot(slot: new.slot, setNo: new.setNo)
                }
            }
            // The phone stays awake: he looks at it between sets, with chalk on his hands.
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .sheet(item: $typing) { field in
                GymKeypad(field: field, start: field == .reps ? reps : weight,
                          recent: field == .reps ? [] : model.gym.recentWeights(model.gym.chosen(slot)).filter { $0 != weight }) { typed in
                    number(field == .reps ? \.reps : \.weight).wrappedValue = typed
                }
            }
            .sheet(isPresented: $showsDay) { daySheet(accent: accent) }
            .sheet(isPresented: $showsSwap) {
                GymSwapSheet(split: split, slot: slot) { name in swap(slot, to: name) } skip: { skip(slot) }
            }
            .sheet(isPresented: $showsDetails) {
                GymExerciseScreen(split: split, slot: slot, back: nil, open: { setNo in
                    showsDetails = false
                    spot = GymSpot(slot: slot.key, setNo: setNo)
                })
                .background(palette.paper.ignoresSafeArea())
                .environment(model)
                .environment(\.colorScheme, .dark)
                .presentationDragIndicator(.visible)
            }
        }
    }

    /// The rest, while the set it leads to is the one open. Looking at another set hides it behind the
    /// small clock at the top.
    private var restShowing: GymRest? {
        guard let rest = model.rest.rest, rest.endsAt != endedRest, !rest.isOver(at: AppClock.now()),
              rest.set?.slot == spot.slot, rest.set?.setNo == spot.setNo else { return nil }
        return rest
    }

    private func waitForRest() async {
        guard let rest = model.rest.rest else { return }
        let left = rest.endsAt.timeIntervalSince(AppClock.now())
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        if Task.isCancelled { return }
        endedRest = rest.endsAt
        if left > 0 { say("Rest over. Set \(spot.setNo) of \(now.exercise).") } // spoken
    }

    /// The screen has changed by itself: VoiceOver says to what.
    private func say(_ line: String) { AccessibilityNotification.Announcement(line).post() }

    /// After the screen was closed in the middle of a rest: the set it came from, still to put right.
    private func lastSaved(_ rest: GymRest) -> GymSaved? {
        guard let from = rest.from, let set = model.gym.loggedSets(rest.exercise, split: split.name).first(where: { $0.setNo == from.setNo }) else { return nil }
        return GymSaved(spot: from, line: GymFormat.lift(set.reps, set.weight, unit: model.gym.exercise(rest.exercise).unit), isBest: false)
    }

    // MARK: - The top

    private func header(accent: Color) -> some View {
        let palette = Tokens.Palette.dark
        let count = model.gym.setCount(split)
        return VStack(spacing: Tokens.Space.s3) {
            HStack {
                Button(action: close) {
                    Image(systemName: "chevron.down")
                        .scaledFont(17, weight: .semibold)
                        .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                        .background(Circle().fill(palette.ink.opacity(Tokens.Alpha.wash)))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Back to the day")
                .accessibilityIdentifier("gym.log.back")
                Spacer()
                if restShowing == nil, let rest = model.rest.rest, let set = rest.set, set.split == split.name, !rest.isOver(at: AppClock.now()) {
                    Button { spot = GymSpot(slot: set.slot, setNo: set.setNo) } label: {
                        GymRestLeft()
                            .padding(.horizontal, Tokens.Space.s4)
                            .frame(minHeight: Tokens.Size.target)
                            .background(Capsule().fill(accent.opacity(Tokens.Alpha.tag)))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("gym.rest.show")
                } else if model.gym.isTraining(split) {
                    GymClock(session: model.gym.session)
                }
                Spacer()
                Button { showsDay = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet")
                        Text("\(count.done)/\(count.all)")
                    }
                    .scaledFont(15, weight: .semibold, relativeTo: .subheadline, digits: true)
                    .padding(.horizontal, Tokens.Space.s3)
                    .frame(minHeight: Tokens.Size.target)
                    .background(Capsule().fill(palette.ink.opacity(Tokens.Alpha.wash)))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("The whole day, \(count.done) of \(count.all) sets done")
                .accessibilityIdentifier("gym.log.day")
            }
            GymBlockBars(split: split, accent: accent)
        }
        .padding(.horizontal, Tokens.Space.s4)
    }

    // MARK: - The set

    private func set(slot: GymSlot, accent: Color) -> some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let name = gym.chosen(slot)
        let ex = gym.exercise(name)
        let group = split.groups.first { $0.slots.contains(slot) }
        let logged = gym.loggedSets(name, split: split.name)
        let isLogged = logged.contains { $0.setNo == spot.setNo }
        return VStack(spacing: Tokens.Space.s3) {
            ScreenScroll {
                VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                    if let group, GymPlan.takesTurns(group, paired: gym.isPaired(group, split: split.name)) {
                        GymTurns(split: split, group: group, current: slot.key, accent: accent) { other in
                            spot = gym.firstOpen(other, split: split.name)
                        }
                        .padding(.bottom, Tokens.Space.s1)
                    }
                    Button { showsDetails = true } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                            Text(name)
                                .scaledDisplay(Tokens.Text.xxl, digits: false)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                            Image(systemName: "info.circle")
                                .scaledFont(17)
                                .foregroundStyle(palette.muted)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint("Shows how to do it and your progress")
                    .accessibilityIdentifier("gym.log.name")
                    HStack(spacing: Tokens.Space.s2) {
                        Text("Set \(spot.setNo) of \(max(slot.plannedSets, spot.setNo))")
                            .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("screen.gym.log")
                        if let range = slot.range {
                            Text(range).scaledFont(Tokens.Text.md, digits: true).foregroundStyle(palette.muted)
                        }
                    }
                    Text(lastLine(ex, setNo: spot.setNo, slot: slot))
                        .scaledFont(15, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("gym.log.last")
                    if let cues = GymWorkoutScreen.cues(slot: slot, exercise: ex, block: group?.block) {
                        Text(cues)
                            .scaledFont(15, weight: .medium, relativeTo: .subheadline, digits: true)
                            .foregroundStyle(accent)
                            .accessibilityIdentifier("gym.log.cues")
                    }
                    if spot.setNo == 1, !isLogged, slot.warmup ?? (group?.block == nil),
                       let warmup = GymFormat.warmup(GymPlan.warmup(for: weight > 0 ? weight : nil, exercise: ex), unit: ex.unit) {
                        warmUp(warmup, slot: slot, accent: accent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Tokens.Space.s4)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: Tokens.Space.s3) {
                GymSetChips(slot: slot, logged: logged, current: spot.setNo, accent: accent) { spot = GymSpot(slot: slot.key, setNo: $0) }
                GymNumberCard(field: .weight, value: number(\.weight), shown: GymWorkoutScreen.shown(weight, ex), unit: weight > 0 ? ex.unit : nil,
                              step: ex.step, mark: 0.5, last: 600, gap: 11, middle: 2, big: 10, lit: nil, accent: accent) { typing = .weight }
                GymNumberCard(field: .reps, value: number(\.reps), shown: GymFormat.number(reps), unit: reps == 1 ? "Rep" : "Reps",
                              step: 1, mark: 1, last: 100, gap: 26, middle: 5, big: 5,
                              lit: slot.repsHigh.map { Double(min(slot.repsLow ?? $0, $0))...Double($0) }, accent: accent) { typing = .reps }
                HStack(spacing: Tokens.Space.s3) {
                    if isLogged {
                        Button("Clear") { clear(slot: slot, name: name) }
                            .buttonStyle(PillButtonStyle(primary: false))
                            .frame(width: 104)
                            .accessibilityIdentifier("gym.clearSet")
                    } else {
                        Button("Swap") { showsSwap = true }
                            .buttonStyle(PillButtonStyle(primary: false))
                            .frame(width: 104)
                            .accessibilityHint("Another exercise, or skip this one")
                            .accessibilityIdentifier("gym.log.swap")
                    }
                    Button(isLogged ? "Update Set" : "Save Set") { save(slot: slot, name: name) }
                        .buttonStyle(PillButtonStyle())
                        .accessibilityIdentifier("gym.saveSet")
                }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.bottom, Tokens.Space.s4)
        }
    }

    private func warmUp(_ line: String, slot: GymSlot, accent: Color) -> some View {
        let isDone = model.gym.isWarmedUp(slot, split: split.name)
        return Button {
            withAnimation(Motion.state(reduceMotion)) { model.gym.warmUp(slot, split: split.name, !isDone) }
            if !isDone { Haptics.play(.start) }
        } label: {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                    .scaledFont(22)
                    .foregroundStyle(isDone ? accent : Tokens.Palette.dark.muted)
                Text(line)
                    .scaledFont(15, weight: .medium, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(isDone ? Tokens.Palette.dark.muted : Tokens.Palette.dark.ink)
                    .multilineTextAlignment(.leading)
            }
            .frame(minHeight: Tokens.Size.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(isDone ? "done" : "to do")
        .accessibilityIdentifier("gym.warmup")
    }

    /// "Last Time 7 at 24 kg", or why there is more on the bar today.
    private func lastLine(_ ex: GymExercise, setNo: Int, slot: GymSlot) -> String {
        guard let last = GymFormat.lastTime(model.gym.lastTime(ex.name), setNo: setNo, unit: ex.unit)
                ?? GymFormat.lastTime(model.gym.lastTime(ex.name), unit: ex.unit) else { return "Your First Time" }
        guard ex.suggestion?.change == "up", model.gym.loggedSets(ex.name, split: split.name).isEmpty else { return last }
        return last + ", So One Step Up"
    }

    /// "Half Reps · Pulley at 6 · Each Arm"
    static func cues(slot: GymSlot, exercise: GymExercise, block: GymBlock?) -> String? {
        var parts = block?.half == true ? ["Half Reps"] : []
        parts += slot.cues.map(\.titled)
        // Where the pin or seat goes, unless the plan has just said it.
        if slot.cues.isEmpty, !exercise.settings.isEmpty { parts.append(exercise.settings.titled) }
        if exercise.isOneSided { parts.append("Each Side") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func shown(_ weight: Double, _ exercise: GymExercise) -> String {
        weight > 0 ? GymFormat.number(weight) : (exercise.isBodyweight ? "Bodyweight" : "No Weight")
    }

    // MARK: - Doing

    private func save(slot: GymSlot, name: String) {
        // The next set comes up under the same finger: a double tap saves one.
        guard Date().timeIntervalSince(savedAt) > 0.6 else { return }
        savedAt = Date()
        let gym = model.gym
        let set = GymSet(reps: Int(reps), weight: weight > 0 ? weight : nil)
        let corrects = gym.loggedSets(name, split: split.name).contains { $0.setNo == spot.setNo }
        // Finished a moment ago, and on again: the same workout.
        if !corrects { gym.reopen(split: split.name) }
        let best = gym.isBest(set, exercise: name, setNo: spot.setNo, split: split.name)
        if gym.isSkipped(slot, split: split.name) { gym.skip(slot, split: split.name, false) }
        gym.log(exercise: name, setNo: spot.setNo, reps: set.reps, weight: set.weight, split: split.name,
                target: gym.target(for: slot, exercise: name))
        changed = nil
        Haptics.play(.done)
        saved = GymSaved(spot: spot, line: GymFormat.lift(set.reps, set.weight, unit: gym.exercise(name).unit), isBest: best)
        goOn(from: spot, name: name, startsRest: !corrects)
    }

    /// To the next set, with the rest before it, or to the end of the workout.
    private func goOn(from done: GymSpot, name: String, startsRest: Bool) {
        let gym = model.gym
        // A set put right while the rest runs: back to that rest.
        if !startsRest, let rest = model.rest.rest?.set, rest.split == split.name {
            spot = GymSpot(slot: rest.slot, setNo: rest.setNo)
            return
        }
        guard let next = gym.nextSpot(after: done, in: split) else {
            model.rest.stop()
            // Nothing is left, so the clock stops here, also if he puts the phone away now. Past midnight an
            // ended workout belongs to yesterday and would leave the summary empty: there his button ends it.
            if gym.isTraining(split), gym.session?.day == gym.today { gym.end() }
            finish()
            return
        }
        say("\(saved?.line ?? "Saved"). Next, set \(next.setNo).") // spoken
        if startsRest, gym.isTraining(split), let set = gym.nextSet(at: next, in: split) {
            model.rest.start(exercise: name, setNo: done.setNo,
                             next: GymView.words(set, after: name),
                             set: set, planned: gym.rest(after: done, before: next, in: split), from: done)
        }
        spot = next
    }

    private func clear(slot: GymSlot, name: String) {
        model.gym.clear(exercise: name, setNo: spot.setNo, split: split.name)
        model.rest.setCleared(exercise: name, setNo: spot.setNo)
        saved = nil
        Haptics.play(.undo)
        changed = nil
    }

    private func swap(_ slot: GymSlot, to name: String) {
        model.gym.swap(slot: slot, to: name, split: split.name)
        spot = model.gym.firstOpen(slot, split: split.name)
    }

    private func skip(_ slot: GymSlot) {
        model.gym.skip(slot, split: split.name)
        if let next = model.gym.nextSpot(after: spot, in: split) { spot = next } else { finish() }
    }

    private func daySheet(accent: Color) -> some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                Text(split.name)
                    .scaledDisplay(Tokens.Text.xl, digits: false)
                    .foregroundStyle(Tokens.Palette.dark.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("gym.day.sheet")
                GymBlockList(split: split, accent: accent, current: spot.slot) { slot in
                    showsDay = false
                    if model.gym.isSkipped(slot, split: split.name) { model.gym.skip(slot, split: split.name, false) }
                    spot = model.gym.firstOpen(slot, split: split.name)
                }
                Button("Finish Workout") {
                    showsDay = false
                    finish()
                }
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityIdentifier("gym.sheet.finish")
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
        }
        .background(Tokens.Palette.dark.paper2.ignoresSafeArea())
        .environment(model)
        .environment(\.colorScheme, .dark)
        .presentationDragIndicator(.visible)
    }
}

/// The sets of the exercise side by side: what was lifted on those done, and a tap to any of them.
struct GymSetChips: View {
    let slot: GymSlot
    let logged: [LocalGymSet]
    let current: Int
    let accent: Color
    let open: (Int) -> Void

    var body: some View {
        let palette = Tokens.Palette.dark
        let count = max(slot.plannedSets, logged.map(\.setNo).max() ?? 1, current)
        HStack(spacing: Tokens.Space.s2) {
            ForEach(1...count, id: \.self) { setNo in
                let done = logged.first { $0.setNo == setNo }
                let on = setNo == current
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                Button { open(setNo) } label: {
                    VStack(spacing: 0) {
                        Text("Set \(setNo)")
                            .scaledFont(Tokens.Text.xs, weight: .medium, digits: true)
                            .foregroundStyle(on || done != nil ? palette.ink : palette.muted)
                        Text(done.map(GymSetChips.line) ?? (on ? "Now" : "To Do"))
                            .scaledFont(15, weight: .semibold, relativeTo: .subheadline, digits: true)
                            .foregroundStyle(done != nil ? accent : on ? palette.ink : palette.muted)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, Tokens.Space.s1)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(shape.fill(done != nil ? accent.opacity(Tokens.Alpha.tag) : palette.paper3))
                    .overlay(shape.strokeBorder(on ? palette.ink : palette.ink.opacity(Tokens.Alpha.rule), lineWidth: on ? 1.5 : 1))
                    .contentShape(shape)
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("gym.chip.\(setNo)")
            }
        }
    }

    /// "8 × 24", or only the reps with no weight.
    static func line(_ set: LocalGymSet) -> String {
        set.weight.map { "\(set.reps) × \(GymFormat.number($0))" } ?? GymFormat.reps(set.reps)
    }
}

/// The set just saved: what the rest shows, and where Change goes back to.
struct GymSaved: Equatable {
    var spot: GymSpot
    /// "8 Reps at 24 kg"
    var line: String
    var isBest: Bool
}

/// Which number the keypad types.
enum GymTyping: String, Identifiable {
    case weight, reps
    var id: String { rawValue }
    var title: String { self == .weight ? "Weight" : "Reps" }
}

/// One bar a block, filling as its sets are done.
struct GymBlockBars: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let split: GymSplit
    let accent: Color

    var body: some View {
        HStack(spacing: 5) {
            ForEach(split.groups) { group in
                let count = model.gym.setCount(group.slots, split: split.name)
                let part = count.all == 0 ? 1 : Double(count.done) / Double(count.all)
                Capsule()
                    .fill(Tokens.Palette.dark.neutral)
                    .overlay {
                        GeometryReader { space in
                            Capsule().fill(accent).frame(width: space.size.width * part)
                        }
                    }
                    .clipShape(Capsule())
                    .frame(height: 5)
                    .animation(Motion.settle(reduceMotion), value: part)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The two exercises of a pair, side by side: the one to do now is lit, and the light steps across.
struct GymTurns: View {
    @Environment(AppModel.self) private var model
    let split: GymSplit
    let group: GymGroup
    let current: String
    let accent: Color
    let open: (GymSlot) -> Void
    @Namespace private var space

    var body: some View {
        let palette = Tokens.Palette.dark
        HStack(spacing: Tokens.Space.s1) {
            ForEach(group.slots) { slot in
                let on = slot.key == current
                let name = model.gym.chosen(slot)
                Button { open(slot) } label: {
                    Text(name)
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(on ? Tokens.Gym.on : palette.ink)
                        .padding(.horizontal, Tokens.Space.s3)
                        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                        .background {
                            if on { Capsule().fill(accent).modifier(Glides(id: "turn", in: space)) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("gym.turn.\(name)")
            }
        }
        .padding(4)
        .background(Capsule().fill(palette.paper2))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("A pair, done in turns")
    }
}

/// One number of the set, three ways to change it: drag the ruler, tap − and +, or tap the number and type.
struct GymNumberCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let field: GymTyping
    @Binding var value: Double
    let shown: String
    let unit: String?
    /// What − and + change it by.
    let step: Double
    /// What one mark of the ruler is worth.
    let mark: Double
    let last: Int
    let gap: CGFloat
    let middle: Int
    let big: Int
    let lit: ClosedRange<Double>?
    let accent: Color
    let type: () -> Void

    var body: some View {
        let palette = Tokens.Palette.dark
        VStack(spacing: Tokens.Space.s1) {
            HStack(spacing: Tokens.Space.s2) {
                round("minus") { value = max(0, (value - step).rounded(toPlaces: 2)) }
                Button(action: type) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(shown)
                            .scaledDisplay(value > 0 || field == .reps ? 56 : Tokens.Text.xxl)
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: value))
                            .animation(Motion.state(reduceMotion), value: value)
                        if let unit {
                            Text(unit).scaledFont(Tokens.Text.md, weight: .medium).foregroundStyle(palette.muted)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(field.title)
                .accessibilityValue(shown)
                .accessibilityHint("Type it")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("gym.\(field.rawValue).value")
                round("plus") { value = min(Double(last) * mark, (value + step).rounded(toPlaces: 2)) }
            }
            NumberRuler(title: "\(field.title) Ruler", value: $value, step: mark, last: last, gap: gap, middle: middle, big: big,
                        lit: lit, accent: accent, id: "gym.\(field.rawValue).ruler")
        }
        .padding(.horizontal, Tokens.Space.s3)
        .padding(.top, Tokens.Space.s2)
        .padding(.bottom, Tokens.Space.s1)
        .card(fill: palette.paper3)
    }

    private func round(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.play(.drop)
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Tokens.Palette.dark.ink)
                .frame(width: 60, height: 60)
                .background(Circle().fill(Tokens.Palette.dark.ink.opacity(Tokens.Alpha.wash)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(symbol == "plus" ? "\(field.title) up" : "\(field.title) down")
        .accessibilityIdentifier("gym.\(field.rawValue).\(symbol)")
    }
}
