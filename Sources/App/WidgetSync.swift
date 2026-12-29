import Foundation
import WidgetKit

/// Hands the home screen widget the blocks still to come after each sync and each change here.
@MainActor
enum WidgetSync {
    /// The blocks not yet finished, with readable times, as the widget's items: every day the phone
    /// has, so tomorrow morning is right before the app is opened. The snapshot leaves out the past.
    /// The block the timer runs on has the timer's times, as on the Now card.
    static func items(from blocks: [Block], timer: FocusTimerState? = nil) -> [WidgetSnapshot.Item] {
        blocks.compactMap { block in
            guard !block.isFinished, let span = NowSummary.span(block, timer: timer) else { return nil }
            // A fixed block ends when it ends: it never runs over.
            let started = block.kind != "fixed" && (block.state == Block.stateStarted || timer?.blockId == block.id)
            return WidgetSnapshot.Item(title: block.titleWords, start: span.start, end: span.end,
                                       areaHex: block.area.activityHex, firstStep: block.firstStep,
                                       started: started ? true : nil, id: block.id, place: block.kindText,
                                       symbol: block.symbol, light: block.area.light.hexes,
                                       isPrivate: PrivateWords.found(in: block.title) ? true : nil,
                                       fixed: block.kind == "fixed" && block.linkType == "none" ? true : nil)
        }
    }

    /// The day's blocks for the ruler, done ones too, but not those off the day.
    static func ruler(from blocks: [Block], timer: FocusTimerState?, now: Date) -> [WidgetSnapshot.Span] {
        let day = WidgetDay.start(of: now)
        return blocks.compactMap { block in
            guard block.state != Block.stateNotNeeded, let span = NowSummary.span(block, timer: timer),
                  WidgetDay.start(of: span.start) == day else { return nil }
            return WidgetSnapshot.Span(start: span.start, end: span.end, hex: block.area.activityHex)
        }
    }

    /// Study and applications count as focus, at the length of the blocks marked done.
    static func focus(from blocks: [Block], timer: FocusTimerState?, now: Date, before: [WidgetSnapshot.FocusDay]) -> [WidgetSnapshot.FocusDay] {
        let today = WidgetDay.start(of: now)
        var days = Dictionary(before.map { ($0.day, $0.minutes) }, uniquingKeysWith: { $1 })
        days[today] = 0
        for block in blocks where block.state == Block.stateDone && [.education, .applications].contains(block.area) {
            guard let span = NowSummary.span(block, timer: timer), WidgetDay.start(of: span.start) == today else { continue }
            days[today, default: 0] += Int((span.end.timeIntervalSince(span.start) / 60).rounded())
        }
        return Array(days.map { WidgetSnapshot.FocusDay(day: $0.key, minutes: $0.value) }.sorted { $0.day < $1.day }.suffix(7))
    }

    /// The nearest deadline not yet met whose part of the board has two cards or more.
    static func goal(from rows: PlannerRows, now: Date) -> WidgetSnapshot.Goal? {
        let today = DayKey.key(for: now)
        let ahead = rows.deadlines.values.filter { $0.doneAt == nil && $0.deletedAt == nil && $0.laneId != nil && ($0.dueDay ?? "") >= today }
            .sorted { ($0.dueDay ?? "", $0.id) < ($1.dueDay ?? "", $1.id) }
        for deadline in ahead {
            let cards = rows.chunks.values.filter { $0.laneId == deadline.laneId && $0.deletedAt == nil && $0.recur == nil }
            guard cards.count > 1, let day = deadline.dueDay, let due = DayKey.date(day: day, hour: 12, minute: 0) else { continue }
            return WidgetSnapshot.Goal(title: deadline.title, due: WidgetDay.start(of: due), done: cards.filter(\.isDone).count, total: cards.count)
        }
        return nil
    }

    /// Writes the snapshot into the App Group (when there is one) and asks the widget to redraw.
    static func write(blocks: [Block], timer: FocusTimerState?, goal: WidgetSnapshot.Goal? = nil, now: Date) {
        var snapshot = WidgetSnapshot.make(items: items(from: blocks, timer: timer), at: now)
        snapshot.ruler = ruler(from: blocks, timer: timer, now: now)
        let day = WidgetDay.start(of: now)
        snapshot.done = blocks.filter { block in
            block.state == Block.stateDone && NowSummary.span(block, timer: timer).map { WidgetDay.start(of: $0.start) == day } == true
        }.count
        snapshot.focus = focus(from: blocks, timer: timer, now: now, before: WidgetSnapshotStore.read()?.focus ?? [])
        snapshot.goal = goal
        if WidgetSnapshotStore.write(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
