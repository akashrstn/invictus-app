import Foundation

/// One local notification the app wants pending.
struct PlannedNotification: Equatable {
    enum When: Equatable {
        /// Once, at this moment.
        case at(Date)
        /// Every day at this clock time.
        case daily(hour: Int, minute: Int)
    }

    let id: String
    let title: String
    let body: String
    let when: When
    /// "BLOCK" for a block (it carries the "Start timer" action); nil for the daily ones.
    let category: String?
    /// The block it is about, sent back in userInfo as `block_id`.
    let blockId: String?
}

/// Works out which notifications should be pending: one 5 minutes before each planned block,
/// plus the 06:00 and 22:00 daily ones. iOS keeps at most 64 pending, so the daily ones are always
/// kept and the nearest blocks fill the rest.
enum NotificationPlan {
    static let limit = 64
    static let lead: TimeInterval = 5 * 60
    static let blockCategory = "BLOCK"
    static let startTimerAction = "START_TIMER"
    static let morningId = "daily-morning"
    static let eveningId = "daily-evening"

    static func make(blocks: [Block], now: Date, calendar: Calendar = DayKey.calendar) -> [PlannedNotification] {
        let daily = [
            PlannedNotification(id: morningId, title: "Good morning", body: "Your day is ready.",
                                when: .daily(hour: 6, minute: 0), category: nil, blockId: nil),
            PlannedNotification(id: eveningId, title: "Good evening", body: "Time to plan tomorrow.",
                                when: .daily(hour: 22, minute: 0), category: nil, blockId: nil),
        ]

        var upcoming: [(start: Date, block: Block)] = []
        for block in blocks where block.state == Block.statePlanned {
            guard let start = block.start, start.timeIntervalSince(now) > lead else { continue }
            upcoming.append((start: start, block: block))
        }
        upcoming.sort { $0.start == $1.start ? $0.block.id < $1.block.id : $0.start < $1.start }

        let room = max(0, limit - daily.count)
        let forBlocks = upcoming.prefix(room).map { item -> PlannedNotification in
            let step = (item.block.firstStep ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = step.isEmpty ? "Starts at " + clockText(item.start, calendar: calendar) : step
            return PlannedNotification(id: "block-" + item.block.id, title: item.block.title, body: body,
                                       when: .at(item.start.addingTimeInterval(-lead)),
                                       category: blockCategory, blockId: item.block.id)
        }
        return daily + forBlocks
    }

    /// "08:40" in the calendar's time zone.
    static func clockText(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
