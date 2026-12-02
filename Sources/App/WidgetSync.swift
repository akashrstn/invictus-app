import Foundation
import WidgetKit

/// Hands the home screen widget the current and next block after each sync.
@MainActor
enum WidgetSync {
    /// The day's blocks not yet finished, with readable times, as the widget's items.
    static func items(from blocks: [Block], day: String) -> [WidgetSnapshot.Item] {
        blocks.compactMap { block in
            guard block.day == day, !block.isFinished, let start = block.start, let end = block.end else { return nil }
            return WidgetSnapshot.Item(title: block.title, start: start, end: end,
                                       areaHex: block.area.activityHex, firstStep: block.firstStep)
        }
    }

    /// Writes the snapshot into the App Group (when there is one) and asks the widget to redraw.
    static func write(blocks: [Block], now: Date) {
        let snapshot = WidgetSnapshot.make(items: items(from: blocks, day: DayKey.key(for: now)), at: now)
        if WidgetSnapshotStore.write(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
