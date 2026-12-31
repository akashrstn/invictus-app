import SwiftUI

/// The day: which split, one card that starts, carries on or sums up the workout, then the day's
/// blocks in the order they are done, and his last workouts.
struct GymDayScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let split: GymSplit
    @Binding var picked: String?
    let open: (GymSlot) -> Void
    let train: () -> Void
    let finish: () -> Void

    var body: some View {
        let gym = model.gym
        let splits = gym.payload.splits
        let palette = Tokens.Palette.dark
        let index = splits.firstIndex(of: split) ?? 0
        let accent = GymAccent.color(for: split.name, index: index)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                // The week goes under the name when the two do not fit on one line.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        title.lineLimit(1).fixedSize()
                        Spacer(minLength: Tokens.Space.s3)
                        weekLine(accent).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                        title
                        weekLine(accent)
                    }
                }

                GymDayStrip(splits: splits, current: split.name) { name in
                    withAnimation(Motion.state(reduceMotion)) { picked = name }
                }

                GymDayCard(split: split, accent: accent, light: GymAccent.light(for: split.name, index: index),
                           train: train, finish: finish)

                GymBlockList(split: split, accent: accent, current: nil, open: open)

                if !gym.payload.past.isEmpty {
                    GymPastList(sessions: gym.payload.past)
                }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.top, Tokens.Space.s5)
            // Room for the floating tab bar and the + over the end of the list.
            .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s7 * 2)
        }
        .statusBarPaper(palette.paper)
    }

    private var title: some View {
        Text(split.name)
            .scaledDisplay(Tokens.Text.xxxl, digits: false)
            .foregroundStyle(Tokens.Palette.dark.ink)
            .contentTransition(reduceMotion ? .opacity : .numericText())
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("screen.gym")
    }

    private func weekLine(_ accent: Color) -> some View {
        let week = model.gym.sessionsThisWeek
        return HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
            HStack(spacing: Tokens.Space.s1) {
                ForEach(0..<GymFormat.weeklyGoal, id: \.self) { n in
                    Circle().fill(n < week ? accent : Tokens.Palette.dark.ink.opacity(0.2)).frame(width: 9, height: 9)
                }
            }
            .accessibilityHidden(true)
            Text(GymFormat.week(week))
                .scaledFont(Tokens.Text.sm, digits: true)
                .foregroundStyle(Tokens.Palette.dark.muted)
                .accessibilityIdentifier("gym.week")
        }
    }
}

/// The split days across the top. The highlight glides to the one he picks.
struct GymDayStrip: View {
    let splits: [GymSplit]
    let current: String
    let pick: (String) -> Void
    @Namespace private var space
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        // A snapshot cannot draw a scroll view.
        if isSnapshot {
            days.fixedSize().frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.horizontal, showsIndicators: false) { days }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private var days: some View {
        let palette = Tokens.Palette.dark
        return HStack(spacing: Tokens.Space.s1) {
            ForEach(splits) { split in
                let on = split.name == current
                Button {
                    pick(split.name)
                } label: {
                    Text(split.name)
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(on ? palette.buttonInk : palette.ink)
                        .padding(.horizontal, Tokens.Space.s4)
                        .frame(minHeight: Tokens.Size.target)
                        .background {
                            if on { Capsule().fill(palette.button).modifier(Glides(id: "day", in: space)) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("gym.split.\(split.name)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(palette.paper2))
    }
}

/// The lit card. Before: what the day holds, and Start Workout. During: the clock, where he is, the
/// rest left, and Continue. After: how it went.
struct GymDayCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let split: GymSplit
    let accent: Color
    let light: LightHue
    let train: () -> Void
    let finish: () -> Void

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let count = gym.setCount(split)
        let running = gym.isTraining(split)
        let next = gym.nextSpot(in: split)
        let isDone = next == nil && count.done > 0
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            if running {
                HStack(alignment: .firstTextBaseline) {
                    GymClock(session: gym.session, size: Tokens.Text.hero)
                    Spacer()
                    GymRestLeft()
                }
            } else {
                Text(isDone ? "Done Today" : lengthLine)
                    .scaledDisplay(Tokens.Text.xl, digits: true)
                    .accessibilityIdentifier("gym.day.length")
            }
            Text(line(running: running, isDone: isDone, count: count))
                .scaledFont(15, relativeTo: .subheadline, digits: true)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("gym.progress")
            if let next, let slot = split.slots.first(where: { $0.key == next.slot }) {
                Text((running ? "Next: " : "First: ") + gym.chosen(slot))
                    .scaledFont(Tokens.Text.md, weight: .medium)
                    .lineLimit(2)
                    .accessibilityIdentifier("gym.next.name")
            }
            HStack(spacing: Tokens.Space.s2) {
                if running {
                    Button("Finish", action: finish)
                        .buttonStyle(PillButtonStyle(primary: false, pane: Color.black.opacity(0.35)))
                        .accessibilityIdentifier("gym.finish")
                }
                if next != nil {
                    Button(running || count.done > 0 ? "Continue" : "Start Workout", action: train)
                        .buttonStyle(PillButtonStyle())
                        .accessibilityIdentifier("gym.start")
                }
            }
            .padding(.top, Tokens.Space.s4)
        }
        .foregroundStyle(palette.ink)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { AreaLight(hue: light, level: 0.24).clipShape(RoundedRectangle(cornerRadius: NowCard.radius, style: .continuous)) }
        .modifier(CardEdge(shape: RoundedRectangle(cornerRadius: NowCard.radius, style: .continuous)))
        .animation(Motion.state(reduceMotion), value: running)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gym.next")
    }

    /// "6 Exercises, 13 Sets"
    private var lengthLine: String {
        let count = split.slots.count, sets = split.slots.reduce(0) { $0 + $1.plannedSets }
        return (count == 1 ? "1 Exercise" : "\(count) Exercises") + ", " + (sets == 1 ? "1 Set" : "\(sets) Sets")
    }

    private func line(running: Bool, isDone: Bool, count: (done: Int, all: Int)) -> String {
        if running || count.done > 0 { return "\(count.done) of \(count.all) Sets Done" }
        guard let day = split.lastDay else { return "Not Done Yet" }
        return "Last Done \(GymFormat.day(day))"
    }
}

/// How long the workout has taken. It counts by the clock, so it is right after the phone slept.
struct GymClock: View {
    let session: LocalGymSession?
    var size: CGFloat = Tokens.Text.lg

    var body: some View {
        if let session {
            TimelineView(.periodic(from: session.startedAt, by: 1)) { _ in
                let gone = (session.endedAt ?? AppClock.now()).timeIntervalSince(session.startedAt)
                Text(GymFormat.clock(gone))
                    .scaledDisplay(size)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel("Workout time, \(GymRestTimer.spoken(max(0, Int(gone))))")
                    .accessibilityIdentifier("gym.clock")
            }
        }
    }
}

/// "Rest 1:12" while a rest runs, so it is never out of sight on another gym screen.
struct GymRestLeft: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let rest = model.rest.rest {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let left = rest.secondsLeft(at: AppClock.now())
                Text(left > 0 ? "Rest \(GymRestTimer.clock(left))" : "Rest Is Over")
                    .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                    .foregroundStyle(Tokens.Palette.dark.ink)
                    .lineLimit(1)
                    .accessibilityIdentifier("gym.rest.left")
            }
        }
    }
}

/// The day's blocks in order. A pair shares one card, joined by a line, with its rest beside the name.
struct GymBlockList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let split: GymSplit
    let accent: Color
    /// The exercise the workout is on.
    let current: String?
    let open: (GymSlot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            ForEach(split.groups) { group in
                VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                    header(group)
                    VStack(spacing: 0) {
                        ForEach(group.slots) { slot in
                            GymSlotRow(split: split, slot: slot, accent: accent, isCurrent: slot.key == current,
                                       showsHow: group.block != nil) { open(slot) }
                            if slot != group.slots.last { RowDivider() }
                        }
                    }
                    // The lit row keeps to the card's corners.
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
                    .card(fill: Tokens.Palette.dark.paper3)
                }
            }
        }
    }

    @ViewBuilder
    private func header(_ group: GymGroup) -> some View {
        let palette = Tokens.Palette.dark
        let paired = model.gym.isPaired(group, split: split.name)
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
            Text((group.block?.title ?? group.name).titled)
                .scaledFont(Tokens.Text.md, weight: .medium)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let block = group.block, block.canPair, group.slots.count > 1 {
                Button(paired ? "Paired" : "Do As a Pair") {
                    withAnimation(Motion.state(reduceMotion)) { model.gym.pair(group, split: split.name, !paired) }
                }
                .buttonStyle(TextButtonStyle())
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(paired ? accent : palette.ink)
                .accessibilityIdentifier("gym.pair.\(group.name)")
                .accessibilityAddTraits(paired ? .isSelected : [])
            }
            if let rest = group.block?.rest {
                Text("Rest \(GymRestTimer.clock(rest))")
                    .scaledFont(Tokens.Text.sm, digits: true)
                    .foregroundStyle(palette.muted)
                    .accessibilityLabel("Rest \(GymRestTimer.spoken(rest))")
            }
        }
        .padding(.horizontal, Tokens.Space.s1)
    }
}

/// One exercise of the day: its sets as dots that fill, what he did last time, and today's weight.
struct GymSlotRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let split: GymSplit
    let slot: GymSlot
    let accent: Color
    let isCurrent: Bool
    let showsHow: Bool
    let open: () -> Void

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let name = gym.chosen(slot)
        let ex = gym.exercise(name)
        let logged = gym.loggedSets(name, split: split.name)
        let isDone = gym.isDone(slot, split: split.name)
        let isSkipped = gym.isSkipped(slot, split: split.name) && !isDone
        let quiet = isDone || isSkipped
        // At the largest text sizes the weight goes under the name, which needs the whole width.
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s1))
                                               : AnyLayout(HStackLayout(alignment: .center, spacing: Tokens.Space.s3))
        Button(action: open) {
            row {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(quiet ? palette.muted : palette.ink)
                        .lineLimit(2)
                    if let detail = detail(ex: ex, logged: logged, isDone: isDone, isSkipped: isSkipped) {
                        Text(detail)
                            .scaledFont(Tokens.Text.sm, digits: true)
                            .foregroundStyle(palette.muted)
                            .lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 6) {
                    Text(isDone ? GymFormat.load(logged.compactMap(\.weight).max(), ex)
                                : GymFormat.load(gym.startValues(for: slot, setNo: 1, split: split.name).weight, ex))
                        .scaledFont(15, weight: .semibold, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(quiet ? palette.muted : palette.ink)
                        .lineLimit(1)
                    GymSetDots(done: Set(logged.map(\.setNo)), count: slot.plannedSets, accent: accent)
                }
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s3)
            .background(isCurrent ? accent.opacity(Tokens.Alpha.tag) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("gym.row.\(name)")
        .accessibilityValue(isDone ? "done" : isSkipped ? "skipped" : "")
    }

    private func detail(ex: GymExercise, logged: [LocalGymSet], isDone: Bool, isSkipped: Bool) -> String? {
        if isSkipped { return "Skipped Today" }
        if !logged.isEmpty {
            return GymFormat.setsLine(logged.map { GymHistorySet(setNo: $0.setNo, reps: $0.reps, weight: $0.weight) }, unit: ex.unit)
        }
        var parts = [slot.given ? slot.setsReps : "Sets Not Set Yet"]
        if slot.isPickOne { parts.append("Or " + slot.options.filter { $0 != ex.name }.joined(separator: ", ")) }
        if let last = GymFormat.lastTime(model.gym.lastTime(ex.name), unit: ex.unit) { parts.append(last) }
        return parts.joined(separator: " · ")
    }
}

/// One dot a set, filled once it is done.
struct GymSetDots: View {
    let done: Set<Int>
    let count: Int
    let accent: Color

    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...max(count, done.max() ?? 1), id: \.self) { n in
                Capsule()
                    .fill(done.contains(n) ? accent : Tokens.Palette.dark.ink.opacity(0.2))
                    .frame(width: 14, height: 6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// His last workouts, newest first. A tap opens one to what was lifted.
struct GymPastList: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sessions: [GymPastSession]
    @State private var opened: String?

    var body: some View {
        let palette = Tokens.Palette.dark
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("Last Workouts")
                .scaledFont(Tokens.Text.md, weight: .medium)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Tokens.Space.s1)
            VStack(spacing: 0) {
                ForEach(sessions) { session in
                    let isOpen = session.id == opened
                    Button {
                        withAnimation(Motion.state(reduceMotion)) { opened = isOpen ? nil : session.id }
                    } label: {
                        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(session.split), \(GymFormat.day(session.day))")
                                    .scaledFont(Tokens.Text.md, weight: .semibold)
                                    .foregroundStyle(palette.ink)
                                Spacer(minLength: Tokens.Space.s2)
                                Text(GymPastList.line(session))
                                    .scaledFont(Tokens.Text.sm, digits: true)
                                    .foregroundStyle(palette.muted)
                            }
                            if isOpen {
                                ForEach(session.exercises, id: \.name) { ex in
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(ex.name).scaledFont(Tokens.Text.sm).foregroundStyle(palette.muted)
                                        Text(GymFormat.setsLine(ex.sets, unit: "kg"))
                                            .scaledFont(15, weight: .medium, relativeTo: .subheadline, digits: true)
                                            .foregroundStyle(palette.ink)
                                    }
                                }
                                .transition(.opacity)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Tokens.Space.s4)
                        .padding(.vertical, Tokens.Space.s3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint(isOpen ? "Closes it" : "Shows what was lifted")
                    .accessibilityIdentifier("gym.past.\(session.day)")
                    if session.id != sessions.last?.id { RowDivider() }
                }
            }
            .card(fill: palette.paper3)
        }
    }

    /// "13 Sets, 47 Min"
    static func line(_ session: GymPastSession) -> String {
        let sets = session.setCount == 1 ? "1 Set" : "\(session.setCount) Sets"
        return session.minutes.map { "\(sets), \($0) Min" } ?? sets
    }
}
