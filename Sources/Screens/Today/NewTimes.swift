import SwiftUI

extension Block {
    /// This block as it would be at another time, for showing only: it is never saved.
    func at(_ start: Date, _ end: Date, day: String) -> Block {
        Block(id: id, planId: planId, day: day, startAt: ISOTime.string(from: start), endAt: ISOTime.string(from: end), title: title,
              kind: kind, chunkId: chunkId, linkType: linkType, link: link, state: state, firstStep: firstStep,
              changedAt: changedAt, board: board, lane: lane)
    }
}

/// Under the day: the missed blocks whose new time is another day, those that come back by themselves,
/// and those with no free time yet. Each group says why, once a block.
struct NewTimesElsewhere<Card: View>: View {
    let planner: ReplanPlanner
    let entries: [ReplanPlanner.Entry]
    @ViewBuilder let card: (ReplanPlanner.Entry) -> Card
    @Environment(\.colorScheme) private var scheme

    private struct Part: Identifiable {
        let id: String
        let entries: [ReplanPlanner.Entry]
    }

    private var groups: [Part] {
        var found: [(String, [ReplanPlanner.Entry])] = []
        for entry in entries {
            let title: String
            switch entry.destination {
            case .slot(let start, _):
                let day = DayKey.key(for: start)
                if day == planner.day { continue }
                title = PlannerWords.near(day, today: planner.day)
            case .off: title = "For Later"
            case .noRoom: title = "No Time Yet"
            }
            if let at = found.firstIndex(where: { $0.0 == title }) { found[at].1.append(entry) } else { found.append((title, [entry])) }
        }
        return found.map { Part(id: $0.0, entries: $0.1) }
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ForEach(groups) { group in
            Text(group.id)
                .scaledFont(Tokens.Text.md, weight: .medium)
                .foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, Tokens.Space.s1)
                .padding(.top, Tokens.Space.s3)
            ForEach(group.entries) { entry in
                card(entry)
                if let reason = planner.reason(entry) {
                    Text(reason)
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                        .foregroundStyle(palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Tokens.Space.s1)
                }
            }
        }
    }
}
