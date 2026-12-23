import SwiftUI

/// The Goals tab (6 Dec 2026, from his screenshot): Today and Week, one row per goal with its
/// colour dot, a progress bar, the time done and "% of target", and a tick once the target is hit.
/// Targets live in the planner (set on the laptop's Goals screen since the 17 Dec cut-over; the
/// Goals note before it); time comes from the server, which counts
/// only timers, done blocks and gym sessions. Cached, so it shows with no signal.
struct GoalsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        GoalsPage(store: model.goals)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(palette.paper.ignoresSafeArea())
            // Each sync (and the first at launch) asks for fresh minutes, at most once a minute.
            .task(id: model.lastSyncedAt) { await model.goals.refreshWhenDue() }
    }
}

struct GoalsPage: View {
    let store: GoalsStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s6) {
                Text("Goals")
                    .scaledDisplay(Tokens.Text.xxxl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.goals")
                if let payload = store.payload {
                    content(payload, palette: palette)
                } else {
                    Text(store.lastFailed ? "Could not reach the server. Goals show after the next sync."
                                          : "Goals show after the first sync.")
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("goals.empty")
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s5)
            .padding(.bottom, 160)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func content(_ payload: GoalsPayload, palette: Tokens.Palette) -> some View {
        if !payload.noteFound {
            Text("No goals yet. Add your targets on the laptop planner's Goals screen and they show here.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("goals.noNote")
        }
        GoalsSection(id: "today", title: "Today", trailing: GoalsFormat.day(payload.today.day),
                     goals: payload.today.goals, empty: "No daily goals yet. Add them on the laptop planner.")
        GoalsSection(id: "week", title: "Week", trailing: GoalsFormat.range(payload.week.start, payload.week.end),
                     goals: payload.week.goals, empty: "No weekly goals yet. Add them on the laptop planner.")
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            if !payload.unread.isEmpty {
                Label {
                    Text("Not read: \(payload.unread.joined(separator: "; ")).")
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                }
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(Tokens.warningText(scheme))
                .accessibilityIdentifier("goals.unread")
            }
            Text("Time comes from your timers and gym sessions. A block you mark done without a timer counts its planned length. Targets are set on the laptop planner's Goals screen.")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("goals.source")
            if let at = store.fetchedAt {
                Text(MoneyFormat.updated(at, now: AppClock.now()))
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("goals.updated")
            }
        }
    }
}

/// "Today" or "Week" with its date on the right and a hairline under it, then the goals in one
/// card: a soft outer tray and the paper card inside it, corners kept concentric.
struct GoalsSection: View {
    let id: String
    let title: String
    let trailing: String
    let goals: [GoalsPayload.Goal]
    let empty: String
    @Environment(\.colorScheme) private var scheme

    private let inset: CGFloat = 6

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                Text(title)
                    .scaledDisplay(Tokens.Text.xl, weight: .bold, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("goals.\(id).title")
                Spacer(minLength: Tokens.Space.s2)
                Text(trailing)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("goals.\(id).date")
            }
            Rectangle()
                .fill(palette.ink.opacity(Tokens.Alpha.rule))
                .frame(height: 1)
                .accessibilityHidden(true)
            if goals.isEmpty {
                Text(empty)
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("goals.\(id).empty")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(goals.enumerated()), id: \.offset) { index, goal in
                        if index > 0 {
                            Rectangle()
                                .fill(palette.ink.opacity(Tokens.Alpha.rule))
                                .frame(height: 1)
                                .padding(.leading, Tokens.Space.s4)
                                .accessibilityHidden(true)
                        }
                        GoalRow(goal: goal, color: GoalsPalette.color(for: goal.name, palette: palette),
                                isModule: GoalsPalette.isModule(goal.name))
                            .accessibilityIdentifier("goals.row.\(id).\(index)")
                    }
                }
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card - inset, style: .continuous).fill(palette.paper2))
                .padding(inset)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
                .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                    .stroke(palette.ink.opacity(Tokens.Alpha.rule * 0.6), lineWidth: 1))
            }
        }
    }
}

/// One goal: dot and name (a tick once hit, "Timing" while a timer runs), the bar, then the time
/// done on the left and "% of target" on the right. Text stays in the inks; colour is the dot and bar,
/// and says the goal's area.
struct GoalRow: View {
    let goal: GoalsPayload.Goal
    let color: Color
    /// A module is part of Study: indented, with a ring dot in place of a filled one.
    var isModule = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            HStack(spacing: Tokens.Space.s2) {
                Circle()
                    .strokeBorder(color, lineWidth: isModule ? 3 : 6)
                    .frame(width: 12, height: 12)
                Text(goal.name)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                Spacer(minLength: Tokens.Space.s2)
                if goal.running {
                    Text("Timing")
                        .scaledFont(Tokens.Text.xs, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .padding(.horizontal, Tokens.Space.s2)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(palette.ink.opacity(Tokens.Alpha.wash)))
                }
                if goal.isHit {
                    Image(systemName: "checkmark")
                        .scaledFont(Tokens.Text.md, weight: .bold)
                        .foregroundStyle(color)
                        .accessibilityIdentifier("goals.tick")
                }
            }
            GoalBar(fraction: goal.fraction, color: color)
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                Text(GoalsFormat.done(goal.doneMinutes))
                    .scaledFont(Tokens.Text.md, weight: .semibold, digits: true)
                    .foregroundStyle(palette.ink)
                Spacer(minLength: Tokens.Space.s2)
                Text(GoalsFormat.progress(goal))
                    .scaledFont(Tokens.Text.sm, digits: true)
                    .foregroundStyle(palette.muted)
                    .multilineTextAlignment(.trailing)
            }
            if goal.plannedMinutes > 0 {
                Text("\(GoalsFormat.done(goal.plannedMinutes)) of it from blocks marked done without a timer")
                    .scaledFont(Tokens.Text.xs)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, isModule ? Tokens.Space.s4 + Tokens.Space.s5 : Tokens.Space.s4)
        .padding(.trailing, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GoalsFormat.spoken(goal))
    }
}

/// The bar: a neutral track and the goal's colour filled to the share done (full past 100%),
/// round ends, never thinner than its height once anything is done.
struct GoalBar: View {
    let fraction: Double
    let color: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let height: CGFloat = 8

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let share = min(1, max(0, fraction))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(palette.neutral)
                if share > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(GoalBar.height, geo.size.width * share))
                }
            }
        }
        .frame(height: GoalBar.height)
        .animation(Motion.state(reduceMotion), value: share)
        .accessibilityHidden(true)
    }
}
