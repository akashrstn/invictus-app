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
                                       isPrivate: PrivateWords.found(in: block.title) ? true : nil)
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

    /// Writes the snapshot into the App Group (when there is one) and asks the widget to redraw.
    static func write(blocks: [Block], timer: FocusTimerState?, now: Date) {
        var snapshot = WidgetSnapshot.make(items: items(from: blocks, timer: timer), at: now)
        snapshot.ruler = ruler(from: blocks, timer: timer, now: now)
        let day = WidgetDay.start(of: now)
        snapshot.done = blocks.filter { block in
            block.state == Block.stateDone && NowSummary.span(block, timer: timer).map { WidgetDay.start(of: $0.start) == day } == true
        }.count
        if WidgetSnapshotStore.write(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
