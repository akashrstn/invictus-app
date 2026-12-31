import Foundation
import WidgetKit

/// Hands the home screen widget the blocks still to come after each sync and each change here.
@MainActor
enum WidgetSync {
    /// The blocks not yet finished, with readable times, as the widget's items: every day the phone
    /// has, so tomorrow morning is right before the app is opened. The snapshot leaves out the past.
    /// The block the timer runs on has the timer's times, as on the Now card.
    static func items(from blocks: [Block], timer: FocusTimerState? = nil, now: Date = AppClock.now()) -> [WidgetSnapshot.Item] {
        blocks.compactMap { block in
            guard !block.isFinished, let span = NowSummary.span(block, timer: timer, at: now) else { return nil }
            // A fixed block ends when it ends: it never runs over.
            let started = block.kind != "fixed" && (block.state == Block.stateStarted || timer?.blockId == block.id)
            return WidgetSnapshot.Item(title: block.titleWords, start: span.start, end: span.end,
                                       areaHex: block.area.activityHex, firstStep: block.firstStep,
                                       started: started ? true : nil, id: block.id, place: block.kindText,
                                       symbol: block.symbol, light: block.area.light.hexes,
                                       isPrivate: PrivateWords.found(in: block.title) ? true : nil,
                                       fixed: block.kind == "fixed" && block.linkType == "none" ? true : nil,
                                       starts: block.kind != "fixed", area: block.area.rawValue)
        }
    }

    /// The day's blocks for the ruler, done ones too, but not those off the day.
    static func ruler(from blocks: [Block], timer: FocusTimerState?, now: Date) -> [WidgetSnapshot.Span] {
        let day = WidgetDay.start(of: now)
        return blocks.compactMap { block in
            guard block.state != Block.stateNotNeeded, let span = NowSummary.span(block, timer: timer, at: now),
                  WidgetDay.start(of: span.start) == day else { return nil }
            return WidgetSnapshot.Span(start: span.start, end: span.end, hex: block.area.activityHex, done: block.state == Block.stateDone, area: block.area.rawValue)
        }
    }

    /// Study and applications count as focus, at the length of the blocks marked done.
    static func focus(from blocks: [Block], timer: FocusTimerState?, now: Date, before: [WidgetSnapshot.FocusDay]) -> [WidgetSnapshot.FocusDay] {
        let today = WidgetDay.start(of: now)
        var days = Dictionary(before.map { ($0.day, $0.minutes) }, uniquingKeysWith: { $1 })
        days[today] = 0
        for block in blocks where block.state == Block.stateDone && [.education, .applications].contains(block.area) {
            guard let span = NowSummary.span(block, timer: timer, at: now), WidgetDay.start(of: span.start) == today else { continue }
            days[today, default: 0] += Int((span.end.timeIntervalSince(span.start) / 60).rounded())
        }
        return Array(days.map { WidgetSnapshot.FocusDay(day: $0.key, minutes: $0.value) }.sorted { $0.day < $1.day }.suffix(15))
    }

    /// The nearest deadline not yet met whose part of the board has two cards or more.
    static func goal(from rows: PlannerRows, now: Date) -> WidgetSnapshot.Goal? {
        let today = DayKey.key(for: now)
        let ahead = rows.deadlines.values.filter { $0.doneAt == nil && $0.deletedAt == nil && $0.laneId != nil && ($0.dueDay ?? "") >= today }
            .sorted { ($0.dueDay ?? "", $0.id) < ($1.dueDay ?? "", $1.id) }
        for deadline in ahead {
            let cards = rows.chunks.values.filter { $0.laneId == deadline.laneId && $0.deletedAt == nil && $0.recur == nil }
            guard cards.count > 1, let day = deadline.dueDay, let due = DayKey.date(day: day, hour: 12, minute: 0) else { continue }
            return WidgetSnapshot.Goal(title: plain(deadline.title), due: WidgetDay.start(of: due), done: cards.filter(\.isDone).count, total: cards.count)
        }
        return nil
    }

    /// Without what stands in brackets at the end: "Five Dialogues (Plato)".
    static func plain(_ title: String) -> String {
        guard title.hasSuffix(")"), let open = title.firstIndex(of: "("), open > title.startIndex else { return title }
        return title[..<open].trimmingCharacters(in: .whitespaces)
    }

    /// Food, special days, the gym, his lists and the way back in, for his two pages.
    static func more(rows: PlannerRows, meals: MealsPayload, gym: GymPayload, dates: [SpecialDate], restart: RestartPayload?,
                     blocks: [Block], now: Date) -> WidgetSnapshot.More {
        func start(_ key: String) -> Date? { DayKey.date(day: key, hour: 12, minute: 0).map(WidgetDay.start) }
        func cards(_ fits: (PlannerRows.Card) -> Bool) -> [PlannerRows.Card] {
            rows.chunks.values.filter { $0.deletedAt == nil && !$0.isDone && $0.recur == nil && fits($0) }
                .sorted { ($0.sortRank ?? "~", $0.id) < ($1.sortRank ?? "~", $1.id) }
        }
        func lane(_ title: String) -> Set<String> {
            Set(rows.lanes.values.filter { $0.boardId == "interests" && $0.title == title && $0.archivedAt == nil }.map(\.id))
        }
        var more = WidgetSnapshot.More()
        more.meals = meals.days.flatMap(\.meals).compactMap { meal in
            guard meal.state == "planned", let clock = meal.at?.split(separator: ":").compactMap({ Int($0) }), clock.count >= 2,
                  let at = DayKey.date(day: meal.day, hour: clock[0], minute: clock[1]), at > now.addingTimeInterval(-3600) else { return nil }
            return WidgetSnapshot.Meal(slot: meal.slotTitle, at: at, name: meal.recipe ?? "Pick Anything",
                                       note: meal.isOpen ? "Whatever is quick." : meal.isLeftover ? "Leftovers, Just Heat" : "To Cook")
        }
        more.dates = dates.compactMap { date in start(date.date).map { WidgetSnapshot.Day(day: $0, title: date.title) } }
        more.ideas = cards { $0.boardId == "adventures" }.map { plain($0.title) }
        let learning = lane("Learning"), reading = lane("Reading")
        more.lessons = cards { learning.contains($0.laneId ?? "") }.map { card in
            let parts = card.title.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let step = parts.count > 1 ? parts[1].prefix(1).uppercased() + parts[1].dropFirst() + "." : "Pick any piece."
            return WidgetSnapshot.Lesson(name: parts.first ?? card.title, step: step)
        }
        let books = cards { reading.contains($0.laneId ?? "") }
        more.book = (books.first { $0.col == "doing" } ?? books.first).map { plain($0.title) }
        more.gym = nextGym(gym, now: now)
        if let restart, let item = restart.items.first, let day = restart.day.flatMap(start) {
            let block = item.blockId.flatMap { id in blocks.first { $0.id == id && !$0.isFinished } }
            more.back = WidgetSnapshot.Back(day: day, step: item.opens, blockId: block?.id)
        }
        return more
    }

    /// Today's split, else tomorrow's, else the one after the last he trained, with no day.
    private static func nextGym(_ gym: GymPayload, now: Date) -> WidgetSnapshot.Gym? {
        let today = WidgetDay.start(of: now), days = WidgetDay.calendar
        let choices: [(GymSplit?, Date?)] = [(gym.split(named: gym.todaySplit), today), (gym.split(named: gym.tomorrowSplit), days.date(byAdding: .day, value: 1, to: today)), (gym.split(named: gym.nextSplit) ?? gym.splits.first, nil)]
        guard let (split, day) = choices.first(where: { $0.0 != nil }), let split else { return nil }
        let slots = split.slots
        return WidgetSnapshot.Gym(name: split.name, day: day, first: slots.first?.options.first ?? "Your First Lift", sets: slots.first?.setsReps ?? "", others: max(0, slots.count - 1))
    }

    /// Writes the snapshot into the App Group (when there is one) and asks the widget to redraw.
    static func write(blocks: [Block], timer: FocusTimerState?, goal: WidgetSnapshot.Goal? = nil, more: WidgetSnapshot.More? = nil, now: Date) {
        var snapshot = WidgetSnapshot.make(items: items(from: blocks, timer: timer, now: now), at: now)
        snapshot.ruler = ruler(from: blocks, timer: timer, now: now)
        snapshot.focus = focus(from: blocks, timer: timer, now: now, before: WidgetSnapshotStore.read()?.focus ?? [])
        snapshot.goal = goal
        snapshot.more = more
        if WidgetSnapshotStore.write(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
