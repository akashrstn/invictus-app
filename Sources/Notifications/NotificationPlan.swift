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
    /// Where a tap goes, sent back in userInfo as `open`; nil just opens the app.
    var opens: String? = nil
    /// No sound and passive (a special date at midnight): it waits in Notification Centre.
    var silent: Bool = false
}

/// Works out which notifications should be pending: one 5 minutes before each planned block,
/// plus the 06:00 and 22:00 daily ones, plus one an hour before each bedtime he set,
/// plus a silent one at 00:00 on each special date ahead.
/// iOS keeps at most 64 pending, so the daily ones are always kept, then the nearest special dates
/// (at most `specialLimit`), and the nearest blocks fill the rest.
enum NotificationPlan {
    static let limit = 64
    static let lead: TimeInterval = 5 * 60
    static let blockCategory = "BLOCK"
    static let startTimerAction = "START_TIMER"
    static let morningId = "daily-morning"
    static let eveningId = "daily-evening"
    static let specialLimit = 8
    /// `opens` for the evening and bedtime ones: Plan tomorrow.
    static let opensNight = "night"
    static let bedtimeLimit = 7

    static func make(blocks: [Block], now: Date, calendar: Calendar = DayKey.calendar,
                     specialDates: [SpecialDate] = [], dayTimes: DayTimes = DayTimes()) -> [PlannedNotification] {
        let daily = [
            PlannedNotification(id: morningId, title: "Good morning", body: "Your day is ready.",
                                when: .daily(hour: 6, minute: 0), category: nil, blockId: nil),
            PlannedNotification(id: eveningId, title: "Good evening", body: "Time to plan tomorrow.",
                                when: .daily(hour: 22, minute: 0), category: nil, blockId: nil,
                                opens: opensNight),
        ]

        var upcoming: [(start: Date, block: Block)] = []
        for block in blocks where block.state == Block.statePlanned {
            guard let start = block.start, start.timeIntervalSince(now) > lead else { continue }
            upcoming.append((start: start, block: block))
        }
        upcoming.sort { $0.start == $1.start ? $0.block.id < $1.block.id : $0.start < $1.start }

        let specials = specialNotifications(specialDates, now: now, calendar: calendar)

        // Bed at 23:00 would make two at 22:00; the evening one already asks to plan tomorrow.
        let bedtimes = dayTimes.nudges(after: now).filter { nudge in
            guard let evening = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: nudge.at) else { return true }
            return abs(nudge.at.timeIntervalSince(evening)) >= 15 * 60
        }.prefix(bedtimeLimit).map { nudge in
            PlannedNotification(id: "bed-" + nudge.day, title: "Bed in an hour", body: "Plan tomorrow?",
                                when: .at(nudge.at), category: nil, blockId: nil, opens: opensNight)
        }

        let room = max(0, limit - daily.count - specials.count - bedtimes.count)
        let forBlocks = upcoming.prefix(room).map { item -> PlannedNotification in
            let step = (item.block.firstStep ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = step.isEmpty ? "Starts at " + clockText(item.start, calendar: calendar) : step
            return PlannedNotification(id: "block-" + item.block.id, title: item.block.title, body: body,
                                       when: .at(item.start.addingTimeInterval(-lead)),
                                       category: blockCategory, blockId: item.block.id)
        }
        return daily + bedtimes + specials + forBlocks
    }

    /// One silent notification at 00:00 (the calendar's time zone) on each special date still
    /// ahead, nearest first, at most `specialLimit`. One per date; an unreadable date is skipped.
    static func specialNotifications(_ dates: [SpecialDate], now: Date,
                                     calendar: Calendar = DayKey.calendar) -> [PlannedNotification] {
        var seen = Set<String>()
        var items: [(at: Date, date: SpecialDate)] = []
        for date in dates where !seen.contains(date.date) {
            guard let midnight = midnight(of: date.date, calendar: calendar), midnight > now else { continue }
            seen.insert(date.date)
            items.append((at: midnight, date: date))
        }
        items.sort { $0.at < $1.at }
        return items.prefix(specialLimit).map { item in
            PlannedNotification(id: "special-" + item.date.date, title: item.date.title, body: "Today",
                                when: .at(item.at), category: nil, blockId: nil, silent: true)
        }
    }

    /// 00:00 on a "YYYY-MM-DD" date in the calendar's time zone.
    static func midnight(of day: String, calendar: Calendar) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = 0
        components.minute = 0
        return calendar.date(from: components)
    }

    /// "08:40" in the calendar's time zone.
    static func clockText(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
