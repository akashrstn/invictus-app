import SwiftData
import SwiftUI

/// The night-wide switch: the lock takes effect only when the synced setting `night_lock` is
/// "on". It ships off (no row means off) and go-live turns it on. This is the one place that
/// decides it: with the switch off the screen is always normal, whatever the time or inputs.
enum NightLockSwitch {
    static let settingKey = "night_lock"

    /// `override` is the `-nightLock on|off` launch argument (UI tests); it wins over the setting.
    static func isOn(setting: String?, override: String? = nil) -> Bool {
        let value = override ?? setting
        return value?.trimmingCharacters(in: .whitespaces).lowercased() == "on"
    }

    /// The screen to show: the decision when the switch is on, normal tabs when it is off.
    static func screen(isOn: Bool, decided: LockScreen) -> LockScreen {
        isOn ? decided : .normal
    }
}

/// The lock's current screen, shared with the tab shell (which hides its tab bar from it).
@MainActor
@Observable
final class LockState {
    var screen: LockScreen = .normal
}

/// The launch arguments for testing the lock: `-lockClock HH:MM` fixes the clock (today's
/// date at that London time), `-lockInputs <json>` fixes the inputs (the table's six keys).
enum LockClock {
    static func fixedNow(_ text: String?, today: Date = Date()) -> Date? {
        guard let text, let minutes = LockDecider.minutes(of: text) else { return nil }
        var parts = DayKey.calendar.dateComponents([.year, .month, .day], from: today)
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        return DayKey.calendar.date(from: parts)
    }
}

/// Routes the normal screen through the lock. It reads the cached inputs (blocks, the lock
/// row, queued actions, the focus timer) and the clock, decides with `LockDecider`, applies
/// the night switch, and shows:
/// 1 and 4 to 5 the normal tabs (4 and 5 with a line on top), 2 the night screen, 3 the week
/// screen then the night screen, 6 only the running timer or session, 7 the tabs with the
/// morning planning sheet over them. "Not tonight" sits on the night screen.
struct LockGate<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var settings: [Setting]
    @Query private var blocks: [Block]
    @Query private var queued: [QueuedAction]
    @Query private var caches: [LockCache]
    @Query private var picks: [Pick]

    private let state: LockState
    private let content: Content

    @Environment(\.colorScheme) private var scheme
    @State private var showingNotTonight = false
    /// The day the morning planning sheet was put away for, so it opens once a day.
    @State private var planningClosedDay: String?
    @State private var showingPlanning = false

    init(state: LockState, @ViewBuilder content: () -> Content) {
        self.state = state
        self.content = content()
    }

    var body: some View {
        Group {
            if let fixed = LockClock.fixedNow(model.options.lockClock) {
                routed(now: fixed)
            } else {
                TimelineView(.everyMinute) { timeline in
                    routed(now: AppClock.shifted(timeline.date))
                }
            }
        }
    }

    // MARK: - Deciding

    private struct Route: Equatable {
        let screen: LockScreen
        let today: String
        let target: String
    }

    private func decideRoute(now: Date) -> Route {
        let today = DayKey.key(for: now)
        let target = DayKey.key(today, addingDays: 1)
        let snapshot = caches.first?.snapshot
        var local = LockLocal()
        // A gym session being logged counts like a running timer (D57).
        local.timerRunning = model.focus.isRunning(at: now) || model.gym.isRunning
        for action in queued where action.type == "skip_plan" {
            if let day = action.dataObject["day"] as? String { local.queuedSkipDays.insert(day) }
        }
        let inputs: LockInputs
        if let text = model.options.lockInputs, let forced = LockInputs.fromJSON(text) {
            inputs = LockInputsDeriver.overlay(forced, target: target, snapshot: snapshot, local: local)
        } else {
            inputs = LockInputsDeriver.derive(now: now, blockDays: Set(blocks.map(\.day)),
                                              snapshot: snapshot, local: local)
        }
        let decided = LockDecider.decide(now: now, inputs: inputs).screen
        let setting = settings.first { $0.key == NightLockSwitch.settingKey }?.value
        let on = NightLockSwitch.isOn(setting: setting, override: model.options.nightLock)
        return Route(screen: NightLockSwitch.screen(isOn: on, decided: decided), today: today, target: target)
    }

    // MARK: - Showing

    private func routed(now: Date) -> some View {
        let route = decideRoute(now: now)
        return screen(for: route)
            .onChange(of: route, initial: true) { _, current in
                state.screen = current.screen
                model.lockHoldsScreen = current.screen.holdsScreen
                if current.screen == .runningOnly, model.focus.timer != nil {
                    model.focus.isPresented = true
                }
                showingPlanning = current.screen == .morningPlanning && planningClosedDay != current.today
                if current.screen != .nightLocked && current.screen != .weekThenNight {
                    showingNotTonight = false
                }
            }
            .sheet(isPresented: $showingNotTonight) {
                NotTonightView(day: route.target, picksWaiting: picksWaiting(for: route.target),
                               onUnlock: { reason in notTonight(day: route.target, reason: reason) },
                               onCancel: { showingNotTonight = false })
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingPlanning, onDismiss: { planningClosedDay = route.today }) {
                MorningPlanningPlaceholder(onClose: {
                    planningClosedDay = route.today
                    showingPlanning = false
                })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
    }

    @ViewBuilder
    private func screen(for route: Route) -> some View {
        switch route.screen {
        case .normal, .morningPlanning, .normalTomorrowShown, .normalMorningPlanning:
            // One branch with an optional banner, so a route change between these keeps Today
            // the same view (its scroll position, open blocks and sheets). Today shows the banner
            // at the top of its page, where it scrolls with the rest.
            content.environment(\.lockBanner, banner(for: route))
        case .nightLocked:
            night
        case .weekThenNight:
            WeekView(store: model.week) { weekDone(target: route.target) }
        case .runningOnly:
            // The tab shell shows the focus timer over this, with the "plan after this" line.
            RunningOnlyPlaceholder(openTimer: openTimerAction())
        }
    }

    private func banner(for route: Route) -> LockBannerInfo? {
        switch route.screen {
        case .normalTomorrowShown:
            return LockBannerInfo(text: tomorrowLine(target: route.target), identifier: "lock.tomorrowShown")
        case .normalMorningPlanning:
            return LockBannerInfo(text: "Not tonight. The morning opens on the planning sheet.",
                                  identifier: "lock.skippedBanner")
        default:
            return nil
        }
    }

    /// The night screen (built separately) with "Not tonight" in its own row at the top right: the
    /// page scrolls under that row, so the button never sits over a title (testers, 5 Dec).
    private var night: some View {
        NightView()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("lock.nightScreen")
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Spacer(minLength: 0)
                    Button { showingNotTonight = true } label: {
                        Text("Not tonight")
                            .scaledFont(Tokens.Text.sm, weight: .semibold)
                            .frame(minHeight: Tokens.Size.target - 14)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("lock.notTonight")
                }
                .padding(.horizontal, Tokens.Space.s4)
                .background(Tokens.Palette.for(scheme).paper.ignoresSafeArea(edges: .top))
            }
    }

    // MARK: - Doing

    /// "Open timer" when this phone has a focus timer running; nil otherwise.
    private func openTimerAction() -> (() -> Void)? {
        guard model.focus.timer != nil else { return nil }
        let focus = model.focus
        return { focus.isPresented = true }
    }

    private func notTonight(day: String, reason: String) {
        guard NotTonightRule.isValid(reason) else { return }
        showingNotTonight = false
        // Recorded on the phone first, so the lock lifts at once, with or without signal.
        if let cache = try? LockCache.current(in: context) {
            cache.localSkipDay = day
            try? context.save()
        }
        model.engine?.perform(.skipPlan(day: day, reason: NotTonightRule.trimmed(reason)))
    }

    private func weekDone(target: String) {
        if let cache = try? LockCache.current(in: context) {
            cache.localWeekDoneDay = target
            try? context.save()
        }
    }

    private func picksWaiting(for day: String) -> Int {
        picks.filter { $0.day == day }.count
    }

    /// "Tomorrow is planned: 6 blocks from 08:00."
    private func tomorrowLine(target: String) -> String {
        let starts = blocks.filter { $0.day == target }.compactMap(\.start).sorted()
        guard let first = starts.first else { return "Tomorrow is planned." }
        let count = starts.count == 1 ? "1 block" : "\(starts.count) blocks"
        return "Tomorrow is planned: \(count) from \(LockDecider.clockText(at: first))."
    }
}

/// Over the running timer (row 6): the plan comes after it.
struct PlanAfterThisBanner: View {
    var body: some View {
        LockBanner(text: "Plan tomorrow after this.", identifier: "lock.planAfterThis")
    }
}
