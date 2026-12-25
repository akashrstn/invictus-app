import Foundation

/// One local notification the app wants pending.
struct PlannedNotification: Equatable {
    enum When: Equatable {
        /// Once, at this moment.
        case at(Date)
    }

    let id: String
    let title: String
    let body: String
    let when: When
    /// "BLOCK" for a block (it carries the "Start timer" action); nil for a fixed one and for the
    /// morning and evening ones.
    let category: String?
    /// The block it is about, sent back in userInfo as `block_id`.
    let blockId: String?
    /// Where a tap goes, sent back in userInfo as `open`; nil just opens the app.
    var opens: String? = nil
    /// No sound and passive (a special date at midnight): it waits in Notification Centre.
    var silent: Bool = false
}

/// What the phone knows about the days ahead, beyond their blocks: it holds only today and tomorrow.
/// Today, the 22:00 reminder and the morning alert all ask it whether a day is planned.
struct PlanKnowledge: Equatable {
    /// Days the server says are planned, or that a plan made here will have planned once it is sent.
    var plannedDays: Set<String> = []
    /// The last day the server has told the phone about; nothing is known of the days after it.
    var through: String? = nil
    /// Days he said he would not plan the night before ("Not tonight"): settled, so not asked about.
    var skippedDays: Set<String> = []
    /// The day he has open (OpenDay). Blocks of days before it are over.
    var openDay: String? = nil

    init(plannedDays: Set<String> = [], through: String? = nil, skippedDays: Set<String> = [], openDay: String? = nil) {
        self.plannedDays = plannedDays
        self.through = through
        self.skippedDays = skippedDays
        self.openDay = openDay
    }

    /// From the last sync's night and lock objects, and the days planned here since (`queued`:
    /// ActionQueue.plannedDays).
    init(night: NightPayload, lock: LockCache?, openDay: String? = nil, queued: Set<String> = []) {
        self.openDay = openDay
        plannedDays = queued
        if night.hasDay && night.plan.isAccepted { plannedDays.insert(night.day) }
        if let lock {
            if lock.planForToday, let day = lock.serverToday { plannedDays.insert(day) }
            // With a day opened early the server always says yes here: that night is over. It is not a
            // plan for the day after.
            if lock.planForTargetDay, !lock.openedEarly, let day = lock.serverTargetDay { plannedDays.insert(day) }
            if lock.skipLogged, let day = lock.serverTargetDay { skippedDays.insert(day) }
            if let day = lock.localSkipDay { skippedDays.insert(day) }
        }
        through = night.hasDay ? night.day : lock?.serverTargetDay
    }

    /// The server's rule: a day is planned once he has planned it. Blocks on it say nothing, as routines,
    /// events, a block carried over, a to-do with a time and a suggested block all stand on unplanned days.
    func isPlanned(_ day: String) -> Bool { plannedDays.contains(day) }
}

/// Works out which notifications should be pending: one 5 minutes before each planned block, the
/// morning and evening ones for the next 7 days, one an hour before each bedtime he set, and a
/// silent one at 00:00 on each special date ahead. After those 7 days one more says that they have
/// stopped. iOS keeps at most 64 pending, so the morning, evening and bedtime ones are always kept, then the nearest special dates (at most
/// `specialLimit`), and the nearest blocks fill the rest.
enum NotificationPlan {
    /// One less than iOS keeps: the last place is for the end of a focus timer.
    static let limit = 63
    static let lead: TimeInterval = 5 * 60
    static let blockCategory = "BLOCK"
    static let startTimerAction = "START_TIMER"
    /// Each is followed by its day key.
    static let morningId = "daily-morning-"
    static let eveningId = "daily-evening-"
    static let dailyDays = 7
    static let lastId = "alerts-end"
    static let specialLimit = 8
    /// `opens` for the evening and bedtime ones: Plan tomorrow.
    static let opensNight = "night"
    static let bedtimeLimit = 7

    static func make(blocks: [Block], now: Date, calendar: Calendar = DayKey.calendar,
                     specialDates: [SpecialDate] = [], known: PlanKnowledge = PlanKnowledge(),
                     dayTimes: DayTimes = DayTimes()) -> [PlannedNotification] {
        let daily = dailyNotifications(blocks: blocks, now: now, known: known, dayTimes: dayTimes)

        var upcoming: [(start: Date, block: Block)] = []
        for block in blocks where block.state == Block.statePlanned && block.day >= (known.openDay ?? "") {
            guard let start = block.start, start.timeIntervalSince(now) > lead else { continue }
            upcoming.append((start: start, block: block))
        }
        upcoming.sort { $0.start == $1.start ? $0.block.id < $1.block.id : $0.start < $1.start }

        let specials = specialNotifications(specialDates, now: now, calendar: calendar)

        // Bed at 23:00 would make two at 22:00; an evening one already asks to plan tomorrow.
        let evenings = daily.compactMap { item -> Date? in
            guard item.id.hasPrefix(eveningId), case .at(let moment) = item.when else { return nil }
            return moment
        }
        let bedtimes = dayTimes.nudges(after: now).filter { nudge in
            !evenings.contains { abs(nudge.at.timeIntervalSince($0)) < 15 * 60 }
        }.prefix(bedtimeLimit).map { nudge -> PlannedNotification in
            let next = DayKey.key(nudge.day, addingDays: 1)
            let isSettled = known.isPlanned(next) || known.skippedDays.contains(next)
            let body = known.isPlanned(next) ? "Tomorrow is planned." : (isSettled ? "" : "Plan Tomorrow?")
            return PlannedNotification(id: "bed-" + nudge.day, title: "Bed in an Hour", body: body,
                                       when: .at(nudge.at), category: nil, blockId: nil, opens: isSettled ? nil : opensNight)
        }

        let last = [lastNotification(now: now)].compactMap { $0 }
        let room = max(0, limit - daily.count - last.count - specials.count - bedtimes.count)
        let forBlocks = upcoming.prefix(room).map { item -> PlannedNotification in
            let step = (item.block.firstStep ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let body = step.isEmpty ? "Starts at " + clockText(item.start, calendar: calendar) : step
            return PlannedNotification(id: "block-" + item.block.id, title: item.block.title, body: body,
                                       when: .at(item.start.addingTimeInterval(-lead)),
                                       // A shift or a lecture has no timer to start.
                                       category: item.block.kind == "fixed" ? nil : blockCategory,
                                       blockId: item.block.id)
        }
        return daily + last + bedtimes + specials + forBlocks
    }

    /// The morning and evening ones in the next 7 days, each once: a repeating one would go on
    /// saying the same thing whatever had been planned.
    static func dailyNotifications(blocks: [Block], now: Date, known: PlanKnowledge,
                                   dayTimes: DayTimes) -> [PlannedNotification] {
        let byDay = Dictionary(grouping: blocks, by: { $0.day })
        let today = DayKey.key(for: now)
        let last = now.addingTimeInterval(TimeInterval(dailyDays) * 86_400)
        var items: [PlannedNotification] = []
        for offset in 0...dailyDays {
            let day = DayKey.key(today, addingDays: offset)
            let next = DayKey.key(day, addingDays: 1)
            let morning = morningNotification(day: day, blocks: byDay[day] ?? [], known: known,
                                              wake: dayTimes.wake(day))
            let evening = eveningNotification(day: day, next: next, known: known)
            for item in [morning, evening].compactMap({ $0 }) {
                if case .at(let moment) = item.when, moment > now, moment <= last { items.append(item) }
            }
        }
        return items
    }

    /// The phone was not opened for the whole window: at the first noon after it, one that says why it
    /// has gone quiet. Each rebuild moves it on.
    private static func lastNotification(now: Date) -> PlannedNotification? {
        let end = now.addingTimeInterval(TimeInterval(dailyDays) * 86_400)
        let day = DayKey.key(for: end)
        let noons = [0, 1].compactMap { DayKey.date(day: DayKey.key(day, addingDays: $0), hour: 12, minute: 0) }
        guard let noon = noons.first(where: { $0 > end }) else { return nil }
        return PlannedNotification(id: lastId, title: "Daily Alerts Have Stopped",
                                   body: "Open Invictus to start them again.",
                                   when: .at(noon), category: nil, blockId: nil)
    }

    /// At the day's wake time (06:00 when there is none), or when the first block starts if that is
    /// sooner. None on a day the phone knows to be empty.
    private static func morningNotification(day: String, blocks: [Block], known: PlanKnowledge,
                                            wake: String?) -> PlannedNotification? {
        guard let wakeAt = DayTimes.wakeDate(day: day, wake: wake)
                ?? DayKey.date(day: day, hour: 6, minute: 0) else { return nil }
        let first = blocks.filter { $0.state != Block.stateNotNeeded }.compactMap { $0.start }.min()
        let body: String
        if first != nil && known.isPlanned(day) {
            body = "Your day is ready."
        } else if first != nil && isKnown(day, known: known) {
            body = "Today is not planned yet. Open Invictus to plan it."
        } else if !isKnown(day, known: known) {
            body = "Open Invictus to see your day."
        } else {
            return nil
        }
        let moment = first.map { min($0, wakeAt) } ?? wakeAt
        return PlannedNotification(id: morningId + day, title: "Good Morning", body: body,
                                   when: .at(moment), category: nil, blockId: nil)
    }

    /// At 22:00, unless the next day is planned or he said not tonight.
    private static func eveningNotification(day: String, next: String, known: PlanKnowledge) -> PlannedNotification? {
        if known.skippedDays.contains(next) || known.isPlanned(next) { return nil }
        guard let moment = DayKey.date(day: day, hour: 22, minute: 0) else { return nil }
        // Routines may stand on a day the last sync said nothing else about.
        let isSure = isKnown(next, known: known)
        return PlannedNotification(id: eveningId + day, title: "Good Evening",
                                   body: isSure ? "Time to plan tomorrow." : "Is tomorrow planned? Open Invictus to check.",
                                   when: .at(moment), category: nil, blockId: nil, opens: opensNight)
    }

    private static func isKnown(_ day: String, known: PlanKnowledge) -> Bool {
        guard let through = known.through else { return false }
        return day <= through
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
