import ActivityKit
import Foundation

/// Keeps the one Live Activity as the plan says, and the next block's waiting at its time. iOS holds
/// the truth (a card can be swiped away, or come up while the app is shut), so it is asked every time.
@MainActor
final class LiveCard {
    static let shownKey = "card.shown"

    private typealias Card = Activity<FocusActivityAttributes>
    private let defaults: UserDefaults
    private var work: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// One after another: an update must not overtake the one before it.
    func show(_ plan: CardPlan) {
        let before = work
        work = Task {
            await before?.value
            await apply(plan)
        }
    }

    /// Everything asked for so far is on the screen.
    func settle() async { await work?.value }

    private func apply(_ plan: CardPlan) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let all = Card.activities
        let up = all.filter { $0.activityState == .active || $0.activityState == .stale }
        let waiting = all.filter { $0.activityState == .pending }

        // First, so a card that is changed never stands beside its old self.
        for card in waiting where card.content.state != plan.due { await end(card) }

        // The one already up carries on, whatever it showed before.
        let mine = up.first { $0.content.state.id == plan.now?.id } ?? up.first
        for card in up where card.id != mine?.id || plan.now == nil { await end(card) }
        if let state = plan.now {
            if let mine {
                if mine.content.state != state { await mine.update(content(state)) }
                shown.insert(state.id)
            } else if !shown.contains(state.id) {
                // Swiped away, it stays away until there is something else to show.
                if (try? Card.request(attributes: FocusActivityAttributes(), content: content(state), pushType: nil)) != nil {
                    shown.insert(state.id)
                }
            }
        }

        if let due = plan.due, !waiting.contains(where: { $0.content.state == due }) {
            let locked = due.forLockScreen
            let alert = AlertConfiguration(title: LocalizedStringResource(stringLiteral: locked.title),
                                           body: LocalizedStringResource(stringLiteral: locked.detail ?? "It is time to start."),
                                           sound: .default)
            if (try? Card.request(attributes: FocusActivityAttributes(), content: content(due), pushType: nil, style: .standard,
                                  alertConfiguration: alert, start: due.startedAt)) != nil {
                shown.insert(due.id)
            }
        }
    }

    private func end(_ card: Card) async { await card.end(nil, dismissalPolicy: .immediate) }

    /// At its end iOS draws the card again: that is when "Time Is Up" comes.
    private func content(_ state: CardState) -> ActivityContent<CardState> {
        ActivityContent(state: state, staleDate: state.endsAt)
    }

    /// The cards that have been up. The newest few are enough.
    private var shown: RecentIds {
        get { RecentIds(ids: defaults.stringArray(forKey: LiveCard.shownKey) ?? []) }
        set { defaults.set(newValue.ids, forKey: LiveCard.shownKey) }
    }
}

struct RecentIds: Equatable {
    static let limit = 12
    private(set) var ids: [String] = []

    init(ids: [String] = []) { self.ids = ids }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    mutating func insert(_ id: String) {
        if ids.last == id { return }
        ids.removeAll { $0 == id }
        ids = Array((ids + [id]).suffix(RecentIds.limit))
    }
}
