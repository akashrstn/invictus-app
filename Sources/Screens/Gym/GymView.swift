import SwiftUI

/// Where the Gym tab is: the split, one exercise, or logging a set of it.
enum GymRoute: Equatable {
    case split
    case exercise(slot: String)
    case log(slot: String, setNo: Int)

    /// The exercise open, also while a set of it is being logged.
    var slotKey: String? {
        switch self {
        case .split: return nil
        case .exercise(let slot): return slot
        case .log(let slot, _): return slot
        }
    }

    var setNo: Int? {
        if case .log(_, let setNo) = self { return setNo }
        return nil
    }
}

/// The light under the next exercise: the day's accent, drifting into the next split's.
extension GymAccent {
    static func light(for split: String, index: Int = 0) -> LightHue {
        let all = [Tokens.Gym.push, Tokens.Gym.pull, Tokens.Gym.legs, Tokens.Gym.armsCore]
        let own = all.firstIndex(of: color(for: split, index: index)) ?? 0
        let tones: [LightHue.Tone] = [.init(0xFF4D8D), .init(0x22D3EE), .init(0xB18CFF), .init(0xC6F135)]
        // Its neighbour on the wheel, so the two mix cleanly.
        let sides: [LightHue.Tone] = [.init(0xB098FA), .init(0x726EFF), .init(0x3FAFF3), .init(0x08C6AB)]
        return LightHue(accent: tones[own], side: sides[own])
    }
}

/// The day's accent (design.md pick 12): one bright colour per split, text on it near-black.
enum GymAccent {
    static func color(for split: String, index: Int = 0) -> Color {
        let name = split.lowercased()
        if name.contains("push") { return Tokens.Gym.push }
        if name.contains("pull") { return Tokens.Gym.pull }
        if name.contains("leg") { return Tokens.Gym.legs }
        if name.contains("arm") || name.contains("core") { return Tokens.Gym.armsCore }
        let cycle = [Tokens.Gym.push, Tokens.Gym.pull, Tokens.Gym.legs, Tokens.Gym.armsCore]
        return cycle[abs(index) % cycle.count]
    }
}

/// The Gym tab (N10, pick 12A): the split days across the top, the next exercise leading in the
/// day's accent, then the split grouped by muscle group. Always dark. Works offline from the cache.
struct GymView: View {
    @Environment(AppModel.self) private var model
    @Environment(TabBarState.self) private var tabBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var picked: String?
    /// The day `picked` was for: a new day opens on its own split.
    @State private var pickedDay: String?
    @State private var route: GymRoute = .split

    var body: some View {
        let gym = model.gym
        ZStack {
            Tokens.Palette.dark.paper.ignoresSafeArea()
            if let split = currentSplit(gym) {
                let slot = split.slots.first { $0.key == route.slotKey }
                // The screens lie on each other: opening one slides it over the last, going back
                // slides it off again, and the one below keeps its place in the list.
                GymSplitScreen(split: split, splits: gym.payload.splits, picked: $picked, route: animated)
                    .covered(slot != nil)
                if let slot {
                    GymExerciseScreen(split: split, slot: slot, route: animated)
                        .pushedScreen(paper: Tokens.Palette.dark.paper, isTop: route.setNo == nil) { route = .split }
                        .covered(route.setNo != nil)
                        .id(slot.key)
                        .transition(slide)
                        .zIndex(1)
                }
                if let slot, let setNo = route.setNo {
                    GymLogSetScreen(split: split, slot: slot, setNo: setNo, route: animated)
                        .pushedScreen(paper: Tokens.Palette.dark.paper, isTop: true) { route = .exercise(slot: slot.key) }
                        .transition(slide)
                        .zIndex(2)
                }
            } else {
                GymEmptyScreen(offline: model.engine?.isOffline ?? false) { await model.refresh() }
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: scenePhase, initial: true) { _, _ in turnDay(gym) }
        .onChange(of: model.lastSyncedAt) { _, _ in turnDay(gym) }
        // The splits changed under an open exercise that is no longer among them.
        .onChange(of: isRouteLost(gym)) { _, lost in
            if lost { route = .split }
        }
        // A tap when the rest ends with the app open; the notification adds its sound, and covers a locked phone.
        .task(id: model.rest.rest?.endsAt) { await restEnds() }
        // Log Set on the card: straight to that set.
        .onChange(of: model.gymRequest, initial: true) { _, set in
            guard let set else { return }
            model.gymRequest = nil
            pickedDay = gym.today
            picked = set.split
            route = .log(slot: set.slot, setNo: set.setNo)
        }
        .onChange(of: route) { _, now in
            // The tab bar hides inside an exercise; the + stays (design.md, N10 picks).
            withAnimation(Motion.state(reduceMotion)) { tabBar.isHidden = now != .split }
        }
    }

    private var slide: AnyTransition { reduceMotion ? .opacity : .move(edge: .trailing) }

    /// The route as the buttons set it. The swipe back sets `route` itself, on its own spring.
    private var animated: Binding<GymRoute> {
        Binding(get: { route }, set: { next in
            withAnimation(Motion.state(reduceMotion)) { route = next }
        })
    }

    private func restEnds() async {
        guard let rest = model.rest.rest else { return }
        let left = rest.endsAt.timeIntervalSince(AppClock.now())
        if left > 0 {
            try? await Task.sleep(for: .seconds(left))
            if Task.isCancelled { return }
            // Not when the phone slept through the end and is only now looked at.
            if AppClock.now().timeIntervalSince(rest.endsAt) < 2 { Haptics.play(.start) }
        }
        let shown = rest.endsAt.addingTimeInterval(GymRestTimer.lingers).timeIntervalSince(AppClock.now())
        if shown > 0 { try? await Task.sleep(for: .seconds(shown)) }
        if Task.isCancelled { return }
        withAnimation(Motion.state(reduceMotion)) { model.rest.stop() }
    }

    private func turnDay(_ gym: GymStore) {
        let day = gym.today
        if pickedDay == day { return }
        pickedDay = day
        picked = nil
    }

    private func isRouteLost(_ gym: GymStore) -> Bool {
        guard let key = route.slotKey else { return false }
        return !(currentSplit(gym)?.slots.contains { $0.key == key } ?? false)
    }

    private func currentSplit(_ gym: GymStore) -> GymSplit? {
        let name = picked ?? gym.defaultSplit
        return gym.payload.split(named: name) ?? gym.payload.splits.first
    }
}

/// No splits yet: before the first sync, or a server without the gym update.
private struct GymEmptyScreen: View {
    let offline: Bool
    let sync: () async -> Void
    @State private var syncing = false

    var body: some View {
        let palette = Tokens.Palette.dark
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Gym")
                .scaledDisplay(Tokens.Text.xxxl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.gym")
            Spacer()
            VStack(spacing: Tokens.Space.s3) {
                Image(systemName: "dumbbell")
                    .scaledFont(40, weight: .semibold)
                    .foregroundStyle(palette.muted)
                    .accessibilityHidden(true)
                Text(offline ? "Could not reach the server. Your splits arrive with the next sync."
                             : "Your splits arrive with the next sync.")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
                    .multilineTextAlignment(.center)
                Button(syncing ? "Syncing…" : "Sync Now") {
                    syncing = true
                    Task {
                        await sync()
                        syncing = false
                    }
                }
                .buttonStyle(PillButtonStyle(primary: false))
                .disabled(syncing)
                .accessibilityIdentifier("gym.sync")
            }
            .frame(maxWidth: .infinity)
            Spacer()
            Spacer()
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Pick 12A: next exercise leads, the rest grouped by muscle group.
struct GymSplitScreen: View {
    @Environment(AppModel.self) private var model
    @State private var asksToFinish = false
    let split: GymSplit
    let splits: [GymSplit]
    @Binding var picked: String?
    @Binding var route: GymRoute

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let accent = GymAccent.color(for: split.name, index: splits.firstIndex(of: split) ?? 0)
        let done = gym.doneCount(split)
        let total = split.slots.count
        let running = gym.isTraining(split)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(split.name)
                        .scaledDisplay(Tokens.Text.xxxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.gym")
                    Spacer()
                    Text("\(done) of \(total) Done")
                        .scaledDisplay(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("gym.progress")
                }

                Text(GymFormat.week(gym.sessionsThisWeek))
                    .scaledFont(Tokens.Text.sm, digits: true)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("gym.week")

                GymDayStrip(splits: splits, current: split.name) { name in
                    picked = name
                }

                GymRestBar(accent: accent, id: "gym.split.rest")

                if let next = gym.nextSlot(split) {
                    GymNextCard(split: split, group: next.group, slot: next.slot,
                                light: GymAccent.light(for: split.name, index: splits.firstIndex(of: split) ?? 0)) {
                        route = .exercise(slot: next.slot.key)
                    }
                } else if total > 0 {
                    Text(running ? "Every exercise is done. Finish when you are ready." : "Every exercise is done today.")
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Tokens.Space.s4)
                        .card(fill: palette.paper3)
                }

                ForEach(split.groups) { group in
                    GymGroupSection(split: split, group: group, accent: accent) { slot in
                        route = .exercise(slot: slot.key)
                    }
                }

                if running {
                    Button("Finish Session") {
                        if done < total { asksToFinish = true } else { finish(gym) }
                    }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("gym.finish")
                        .padding(.top, Tokens.Space.s3)
                        // A finished session cannot be opened again, so a slip is asked about.
                        .confirmationDialog(GymFormat.finishQuestion(split.name, left: total - done),
                                            isPresented: $asksToFinish, titleVisibility: .visible) {
                            Button("Finish \(split.name)") { finish(gym) }
                            Button("Keep Going", role: .cancel) {}
                        }
                }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.top, Tokens.Space.s5)
            // Room for the floating tab bar and the + over the end of the list.
            .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s7 * 2)
        }
        .statusBarPaper(Tokens.Palette.dark.paper)
    }

    private func finish(_ gym: GymStore) {
        gym.end()
        model.rest.stop()
    }
}

/// The four split days across the top, one coloured dot each; the current one stands out.
struct GymDayStrip: View {
    let splits: [GymSplit]
    let current: String
    let pick: (String) -> Void

    var body: some View {
        let palette = Tokens.Palette.dark
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Tokens.Space.s1) {
                ForEach(Array(splits.enumerated()), id: \.element.id) { index, split in
                    let on = split.name == current
                    let accent = GymAccent.color(for: split.name, index: index)
                    Button {
                        pick(split.name)
                    } label: {
                        HStack(spacing: Tokens.Space.s1) {
                            Circle().fill(on ? Tokens.Gym.on : accent).frame(width: 10, height: 10)
                            Text(split.name)
                                .scaledFont(Tokens.Text.sm, weight: .semibold)
                                .foregroundStyle(on ? Tokens.Gym.on : palette.ink)
                        }
                        .padding(.horizontal, Tokens.Space.s3)
                        .frame(minHeight: Tokens.Size.target)
                        .background(Capsule().fill(on ? accent : palette.ink.opacity(Tokens.Alpha.wash)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("gym.split.\(split.name)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

/// The next exercise: the lit card, in the day's accent, with the weight, sets and Start.
struct GymNextCard: View {
    @Environment(AppModel.self) private var model
    let split: GymSplit
    let group: GymGroup
    let slot: GymSlot
    let light: LightHue
    let start: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let name = gym.chosen(slot)
        let ex = gym.exercise(name)
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            Text("Next, \(group.name.titled)")
                .scaledFont(15, weight: .medium, relativeTo: .subheadline)
                .foregroundStyle(palette.muted)
            Text(name)
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .lineLimit(2)
                .accessibilityIdentifier("gym.next.name")
            if let warmup = GymFormat.warmup(ex.warmup, unit: ex.unit) {
                Text(warmup)
                    .scaledFont(15, relativeTo: .subheadline)
                    .accessibilityIdentifier("gym.next.warmup")
            }
            if let last = GymFormat.lastTime(gym.lastTime(name), unit: ex.unit) {
                Text(last)
                    .scaledFont(15, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("gym.next.last")
            }
            // At the largest text sizes Start goes under the figures, so the weight is never cut.
            let row = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s2))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Tokens.Space.s3))
            row {
                Text(GymFormat.weight(ex.weight, unit: ex.unit) ?? "No Weight")
                    .scaledDisplay(ex.weight == nil ? Tokens.Text.xl : Tokens.Text.xxxl)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(slot.setsReps)
                    .scaledDisplay(Tokens.Text.lg, digits: false)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: start) {
                    Text("Start")
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.buttonInk)
                        .padding(.horizontal, Tokens.Space.s5)
                        .frame(minHeight: Tokens.Size.control)
                        .background(Capsule().fill(palette.button))
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("gym.next.start")
            }
            .padding(.top, Tokens.Space.s1)
        }
        .foregroundStyle(palette.ink)
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { AreaLight(hue: light, level: 0.22).clipShape(RoundedRectangle(cornerRadius: NowCard.radius, style: .continuous)) }
        .modifier(CardEdge(shape: RoundedRectangle(cornerRadius: NowCard.radius, style: .continuous)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gym.next")
    }
}

/// One muscle group: its name in the accent with a count, then one row per slot.
struct GymGroupSection: View {
    @Environment(AppModel.self) private var model
    let split: GymSplit
    let group: GymGroup
    let accent: Color
    let open: (GymSlot) -> Void
    // The two number columns widen with the text.
    @ScaledMetric(relativeTo: .title) private var setsWidth: CGFloat = 52
    @ScaledMetric(relativeTo: .title) private var weightWidth: CGFloat = 64
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let gym = model.gym
        let palette = Tokens.Palette.dark
        let done = group.slots.filter { gym.isDone($0, split: split.name) }.count
        // At the largest text sizes the figures go under the name, which needs the whole width.
        let stacked = typeSize.isAccessibilitySize
        let row = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s1))
                          : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.name.titled)
                    .scaledDisplay(Tokens.Text.sm, weight: .semibold, digits: false)
                    .foregroundStyle(accent)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(done) of \(group.slots.count)")
                    .scaledFont(Tokens.Text.xs, digits: true)
                    .foregroundStyle(palette.muted)
            }
            .padding(.top, Tokens.Space.s3)
            .padding(.bottom, Tokens.Space.s1)
            ForEach(group.slots) { slot in
                let name = gym.chosen(slot)
                let ex = gym.exercise(name)
                let isDone = gym.isDone(slot, split: split.name)
                // A done row shows what was lifted, not the plan.
                let lifted = isDone ? GymFormat.lifted(gym.loggedSets(name, split: split.name)) : nil
                Button {
                    open(slot)
                } label: {
                    row {
                        if isDone {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.muted)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(name)
                                .scaledFont(Tokens.Text.md, weight: .semibold)
                                .strikethrough(isDone)
                                .foregroundStyle(isDone ? palette.muted : palette.ink)
                                .lineLimit(2)
                            if slot.isPickOne, !isDone {
                                Text("Or " + slot.options.filter { $0 != name }.joined(separator: ", "))
                                    .scaledFont(Tokens.Text.sm)
                                    .foregroundStyle(palette.muted)
                                    .lineLimit(2)
                            }
                            if !isDone, let last = GymFormat.lastTime(gym.lastTime(name), unit: ex.unit) {
                                Text(last)
                                    .scaledFont(Tokens.Text.sm, digits: true)
                                    .foregroundStyle(palette.muted)
                                    .lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(lifted?.setsReps ?? (slot.given ? slot.setsReps : "?"))
                            .scaledDisplay(Tokens.Text.sm, weight: .semibold)
                            .foregroundStyle(palette.muted)
                            .frame(width: stacked ? nil : setsWidth, alignment: .trailing)
                        Text(GymFormat.weight(lifted != nil ? lifted?.weight : ex.weight, unit: ex.unit) ?? "–")
                            .scaledDisplay(Tokens.Text.sm, weight: .semibold)
                            .foregroundStyle(isDone ? palette.muted : palette.ink)
                            .frame(width: stacked ? nil : weightWidth, alignment: .trailing)
                    }
                    .padding(.vertical, Tokens.Space.s1)
                    .frame(minHeight: Tokens.Size.target)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("gym.row.\(name)")
                .accessibilityValue(isDone ? "done" : "")
                if slot != group.slots.last {
                    Rectangle().fill(palette.ink.opacity(Tokens.Alpha.rule)).frame(height: 1)
                }
            }
        }
    }
}
