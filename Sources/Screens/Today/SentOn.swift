import SwiftUI

/// Work that a late start left no room for, which the server gave a time on a later day: its answer to
/// set_day_times. Kept until he presses OK, since a block that changes day by itself must be said.
struct SentOn: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let day: String
    let startAt: String

    static let key = "today.sentOn"

    static func read(_ saved: Data) -> [SentOn] { (try? JSONDecoder().decode([SentOn].self, from: saved)) ?? [] }

    /// Every answer to a change of the day's times says the whole of it: none means they are back.
    static func keep(_ blocks: [SentOn]?) {
        let saved = (blocks ?? []).isEmpty ? nil : try? JSONEncoder().encode(blocks)
        UserDefaults.standard.set(saved, forKey: key)
    }

    /// "2 Blocks Moved to Tomorrow"; with more than one day among them, each line has its own.
    static func title(_ blocks: [SentOn], today: String) -> String {
        let count = blocks.count == 1 ? "1 Block" : "\(blocks.count) Blocks"
        guard let day = blocks.first?.day, blocks.allSatisfy({ $0.day == day }) else { return "\(count) Moved to Later Days" }
        return "\(count) Moved to \(PlannerWords.near(day, today: today))"
    }

    /// "Tomorrow, 09:30"
    func when(today: String) -> String {
        guard let start = ISOTime.parse(startAt) else { return PlannerWords.near(day, today: today) }
        return "\(PlannerWords.near(day, today: today)), \(TimelineLayout.clock(start))"
    }
}

/// On Today, above the day, until he presses OK.
struct SentOnCard: View {
    let blocks: [SentOn]
    let today: String
    let onDone: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Text(SentOn.title(blocks, today: today))
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("today.sentOn")
            ForEach(blocks) { block in
                VStack(alignment: .leading, spacing: 2) {
                    Text(block.title)
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.ink)
                    Text(block.when(today: today))
                        .scaledFont(Tokens.Text.sm, digits: true)
                        .foregroundStyle(palette.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            Text("There was no room for \(blocks.count == 1 ? "it" : "them") before 19:00.")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button("OK", action: onDone)
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityIdentifier("today.sentOn.ok")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Tokens.Space.s4)
        .card(fill: palette.paper3)
    }
}
