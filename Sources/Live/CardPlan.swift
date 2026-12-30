import Foundation

/// What the Lock Screen card shows now, and the one iOS puts up by itself at the next block's time.
/// Pure, so it is tested without a phone.
struct CardPlan: Equatable {
    var now: CardState?
    /// Not up yet: it comes at its own `startedAt`.
    var due: CardState?

    /// A block's steps and how many of them are ticked, by number from 1.
    struct Steps {
        var info: RoutineInfo
        var ticked: Set<Int>
    }

    /// An unstarted block still asks to be started for this long, however short it is.
    static let dueLasts: TimeInterval = 30 * 60

    /// A rest comes before the block it is part of, and hands back to it. With nothing running, the
    /// block whose time it is.
    @MainActor static func make(blocks: [Block], timer: FocusTimerState?, rest: GymRest?, light: (String) -> [String],
                     now: Date, canPause: Bool = false, steps: (Block) -> Steps?) -> CardPlan {
        var plan = CardPlan()
        let waiting = blocks.filter { $0.state == Block.statePlanned && $0.kind != "fixed" }
            .compactMap { block in block.start.map { (block, $0) } }.sorted { $0.1 < $1.1 }
        if let rest, now < rest.endsAt.addingTimeInterval(GymRestTimer.lingers) {
            plan.now = card(rest: rest, light: light)
        } else if let timer {
            let block = blocks.first { $0.id == timer.blockId }
            plan.now = card(timer: timer, block: block, steps: block.flatMap(steps))
            // A routine's card has its Next alone.
            if canPause, plan.now?.kind == .block { plan.now?.canPause = true }
        } else if !blocks.contains(where: { $0.state == Block.stateStarted && ($0.end ?? now) > now }) {
            let open = waiting.last { block, start in
                start <= now && now < max(block.end ?? start, start.addingTimeInterval(dueLasts))
            }
            plan.now = open.map { due($0.0, start: $0.1) }
        }
        if let next = waiting.first(where: { $0.1 > now }), next.1 < now.addingTimeInterval(86_400),
           next.1 > timer?.end(at: now) ?? now {
            plan.due = due(next.0, start: next.1)
        }
        return plan
    }

    private static func card(timer: FocusTimerState, block: Block?, steps: Steps?) -> CardState {
        let area = BlockArea(rawValue: timer.area) ?? .neutral
        var card = CardState(kind: .block, id: timer.id, blockId: timer.blockId ?? "", title: block?.titleWords ?? timer.title,
                             place: block?.kindText ?? "Now", detail: timer.firstStep, symbol: block?.symbol ?? "timer",
                             light: area.light.hexes, startedAt: timer.startedAt, endsAt: timer.endsAt)
        // Steps to walk through: a routine's and a recipe's. A study block's one first step stays under its title.
        let walks = block.map { ["routine", "recipe"].contains($0.linkType) } ?? false
        if let pausedAt = timer.pausedAt {
            card.kind = .paused
            card.pausedAt = pausedAt
        } else if walks, let steps, steps.info.steps.count > 1,
           let index = steps.info.steps.indices.first(where: { !steps.ticked.contains($0 + 1) }) {
            let next = steps.info.steps[(index + 1)...].first
            card.kind = .steps
            card.place = card.title
            card.title = steps.info.steps[index]
            card.detail = next.map { "Next: \($0)" } ?? "Last Step"
            card.step = index + 1
            card.steps = steps.info.steps.count
            card.isPrivate = PrivateWords.found(in: next)
        }
        card.isPrivate = card.isPrivate || [card.title, card.place, card.detail].contains { PrivateWords.found(in: $0) }
        return card
    }

    private static func card(rest: GymRest, light: (String) -> [String]) -> CardState {
        let id = "rest-\(ISOTime.string(from: rest.startedAt))"
        return CardState(kind: .rest, id: id, title: rest.set.map { "Set \($0.setNo) of \($0.exercise)" } ?? rest.next,
                         place: rest.set.map { "Gym: \($0.split)" } ?? "Gym", detail: rest.set?.load, symbol: "dumbbell",
                         light: light(rest.set?.split ?? ""), startedAt: rest.startedAt, endsAt: rest.endsAt)
    }

    private static func due(_ block: Block, start: Date) -> CardState {
        // The time is in it, so a block moved to later asks again.
        CardState(kind: .due, id: "due-\(block.id)-\(block.startAt)", blockId: block.id, title: block.titleWords,
                  place: block.kindText, detail: "\(block.kindText) · \(TimelineLayout.durationText(minutes: block.minutes))",
                  symbol: block.symbol, light: block.area.light.hexes, startedAt: start,
                  endsAt: block.end ?? start.addingTimeInterval(dueLasts),
                  isPrivate: PrivateWords.found(in: block.title))
    }

    /// The same moments on another clock: iOS counts down by the real one, not the fixture day's.
    func shifted(by offset: TimeInterval) -> CardPlan {
        guard offset != 0 else { return self }
        func moved(_ card: CardState?) -> CardState? {
            guard var card else { return nil }
            card.startedAt += offset
            card.endsAt += offset
            card.pausedAt = card.pausedAt.map { $0 + offset }
            return card
        }
        return CardPlan(now: moved(now), due: moved(due))
    }
}
