import SwiftUI

/// The light in the day's card: its accent, drifting into the next split's.
extension GymAccent {
    static func light(for split: String, index: Int = 0) -> LightHue {
        let all = [Tokens.Gym.push, Tokens.Gym.pull, Tokens.Gym.legs, Tokens.Gym.armsCore]
        let own = all.firstIndex(of: color(for: split, index: index)) ?? 0
        let tones: [LightHue.Tone] = [.init(0x3FAFF3), .init(0xB098FA), .init(0x8ED86F), .init(0x08C6AB)]
        // Its neighbour on the wheel, so the two mix cleanly.
        let sides: [LightHue.Tone] = [.init(0x726EFF), .init(0x3FAFF3), .init(0x08C6AB), .init(0x3FAFF3)]
        return LightHue(accent: tones[own], side: sides[own])
    }
}

/// The day's accent: one of the app's own colours per split, text on it near-black. (The neon ones of
/// design.md pick 12 went on 31 Dec.)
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

/// The Gym tab. The day leads: what is in it and Start Workout. The workout itself is one screen that
/// always shows the set to do now, with the rest between sets on the same screen, then a page that
/// sums it up. Always dark. Works offline from the cache.
struct GymView: View {
    @Environment(AppModel.self) private var model
    @Environment(TabBarState.self) private var tabBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var picked: String?
    /// The day `picked` was for: a new day opens on its own split.
    @State private var pickedDay: String?
    /// The exercise whose page is open.
    @State private var page: String?
    /// The set the workout is on; nil when it is not open.
    @State private var spot: GymSpot?
    /// The page that sums the workout up.
    @State private var isSummingUp = false

    var body: some View {
        let gym = model.gym
        ZStack {
            Tokens.Palette.dark.paper.ignoresSafeArea()
            if let split = currentSplit(gym) {
                // The screens lie on each other: opening one slides it over the last, going back
                // slides it off again, and the one below keeps its place in the list.
                GymDayScreen(split: split, picked: $picked, open: { slot in animate { page = slot.key } },
                             train: { train(split) }, finish: { animate { isSummingUp = true } })
                    .covered(page != nil || spot != nil || isSummingUp)
                if let page, let slot = split.slots.first(where: { $0.key == page }) {
                    GymExerciseScreen(split: split, slot: slot, back: { animate { self.page = nil } },
                                      open: { setNo in animate { spot = GymSpot(slot: slot.key, setNo: setNo) } })
                        .pushedScreen(paper: Tokens.Palette.dark.paper, isTop: spot == nil && !isSummingUp) { self.page = nil }
                        .covered(spot != nil || isSummingUp)
                        .id(slot.key)
                        .transition(slide)
                        .zIndex(1)
                }
                if let spot, split.slots.contains(where: { $0.key == spot.slot }) {
                    GymWorkoutScreen(split: split, spot: Binding(get: { self.spot ?? spot }, set: { self.spot = $0 }),
                                     close: { animate { self.spot = nil } }, finish: { animate { isSummingUp = true } })
                        .pushedScreen(paper: Tokens.Palette.dark.paper, isTop: !isSummingUp) { self.spot = nil }
                        .covered(isSummingUp)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                        .zIndex(2)
                }
                if isSummingUp {
                    GymRecapScreen(split: split, back: { animate { isSummingUp = false } }, done: {
                        animate {
                            page = nil
                            spot = nil
                            isSummingUp = false
                        }
                    })
                    .pushedScreen(paper: Tokens.Palette.dark.paper, isTop: true) { isSummingUp = false }
                    .transition(slide)
                    .zIndex(3)
                }
            } else {
                GymEmptyScreen(offline: model.engine?.isOffline ?? false) { await model.refresh() }
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: scenePhase, initial: true) { _, _ in turnDay(gym) }
        .onChange(of: model.lastSyncedAt) { _, _ in turnDay(gym) }
        // The splits changed under an open exercise that is no longer among them.
        .onChange(of: isLost(gym)) { _, lost in
            if lost {
                page = nil
                spot = nil
                isSummingUp = false
            }
        }
        // A tap when the rest ends with the app open; the notification adds its sound, and covers a locked phone.
        .task(id: model.rest.rest?.endsAt) { await restEnds() }
        // Log Set on the card: straight to that set.
        .onChange(of: model.gymRequest, initial: true) { _, set in
            guard let set else { return }
            model.gymRequest = nil
            pickedDay = gym.today
            picked = set.split
            isSummingUp = false
            page = nil
            spot = GymSpot(slot: set.slot, setNo: set.setNo)
        }
        // The workout has moved on to another exercise: the page under it goes, so closing leads to the day.
        .onChange(of: spot) { _, now in
            if let now, page != nil, page != now.slot { page = nil }
        }
        .onChange(of: page != nil || spot != nil || isSummingUp, initial: true) { _, inside in
            withAnimation(Motion.state(reduceMotion)) { tabBar.isHidden = inside }
        }
        // The + stays on the day and on an exercise. In a workout its corner belongs to Save Set.
        .onChange(of: spot != nil || isSummingUp, initial: true) { _, training in
            tabBar.isPlusAway = training
        }
    }

    private var slide: AnyTransition { reduceMotion ? .opacity : .move(edge: .trailing) }

    private func animate(_ change: () -> Void) { withAnimation(Motion.state(reduceMotion), change) }

    /// Start or Continue: the set that comes next. Starting begins the clock.
    private func train(_ split: GymSplit) {
        let gym = model.gym
        guard let next = resting(in: split) ?? gym.nextSpot(in: split) else {
            animate { isSummingUp = true }
            return
        }
        if !gym.isTraining(split) { gym.start(split: split.name) }
        Haptics.play(.start)
        animate { spot = next }
    }

    /// The set the rest under way leads to.
    private func resting(in split: GymSplit) -> GymSpot? {
        guard let set = model.rest.rest?.set, set.split == split.name, split.slots.contains(where: { $0.key == set.slot }) else { return nil }
        return GymSpot(slot: set.slot, setNo: set.setNo)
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

    private func isLost(_ gym: GymStore) -> Bool {
        guard let key = spot?.slot ?? page else { return false }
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
