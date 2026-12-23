import Foundation
import WidgetKit

/// Hands the home screen widget the blocks still to come after each sync and each change here.
@MainActor
enum WidgetSync {
    /// The blocks not yet finished, with readable times, as the widget's items: every day the phone
    /// has, so tomorrow morning is right before the app is opened. The snapshot leaves out the past.
    static func items(from blocks: [Block]) -> [WidgetSnapshot.Item] {
        blocks.compactMap { block in
            guard !block.isFinished, let start = block.start, let end = block.end else { return nil }
            return WidgetSnapshot.Item(title: block.title, start: start, end: end,
                                       areaHex: block.area.activityHex, firstStep: block.firstStep)
        }
    }

    /// Writes the snapshot into the App Group (when there is one) and asks the widget to redraw.
    static func write(blocks: [Block], now: Date) {
        let snapshot = WidgetSnapshot.make(items: items(from: blocks), at: now)
        if WidgetSnapshotStore.write(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
