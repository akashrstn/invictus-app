import Foundation

// What the Home Screen widgets work out from the one snapshot the app writes.

extension WidgetSnapshot {
    /// Minutes of focus done on one of his days (`day` is WidgetDay.start).
    struct FocusDay: Codable, Equatable {
        var day: Date
        var minutes: Int
    }

    /// The nearest deadline with cards in its part of the board.
    struct Goal: Codable, Equatable {
        var title: String
        /// WidgetDay.start of the day it is due.
        var due: Date
        var done: Int
        var total: Int

        var left: Int { max(0, total - done) }

        func days(from date: Date) -> Int {
            // Noon, as the days of the widget turn at 04:00.
            WidgetDay.days(from: date, to: due.addingTimeInterval(12 * 3600))
        }

        /// The sum done for him: how many a day, and how early he is then.
        func pace(from date: Date) -> String {
            let days = self.days(from: date)
            if left == 0 { return "Every card is done." }
            if days <= 0 { return "It is today. Do what matters most." }
            if left > days { return "\(Int((Double(left) / Double(days)).rounded(.up))) a day gets you there in time." }
            let early = days - left
            return early == 0 ? "One a day gets you there in time." : "One a day gets you there \(early) \(early == 1 ? "day" : "days") early."
        }
    }

    /// The minutes of Monday to Sunday of the week `date` is in.
    func focusWeek(at date: Date) -> [Int] {
        let today = WidgetDay.start(of: date)
        let weekday = WidgetDay.weekday(date)
        return (0..<7).map { index in
            focus?.first { WidgetDay.calendar.dateComponents([.day], from: today, to: $0.day).day == index - weekday }?.minutes ?? 0
        }
    }

    func focusToday(at date: Date) -> Int {
        let today = WidgetDay.start(of: date)
        return focus?.first { $0.day == today }?.minutes ?? 0
    }

    /// The mean of the earlier days with any focus, to the nearest five minutes. Nil: there are none.
    func usualFocus(at date: Date) -> Int? {
        let today = WidgetDay.start(of: date)
        let days = (focus ?? []).filter { $0.day < today && $0.minutes > 0 }.map(\.minutes)
        return days.isEmpty ? nil : max(5, Int((Double(days.reduce(0, +)) / Double(days.count) / 5).rounded()) * 5)
    }

    /// The next block with a fixed time he can still leave for.
    func leaving(at date: Date, travel: Int) -> (item: Item, by: Date)? {
        left(at: date).first { $0.fixed == true && $0.start > date }
            .map { ($0, $0.start.addingTimeInterval(TimeInterval(-travel * 60))) }
    }

    /// What is still between him and his free time today, routines and meals aside.
    func beforeFree(at date: Date) -> [Item] {
        left(at: date).filter { !["Routine", "Meal"].contains($0.place ?? "") }
    }

    /// The areas of the blocks done on the day of `date`, in the order of the day. Never what was not done.
    func doneToday(at date: Date) -> [String?] {
        guard WidgetDay.start(of: writtenAt) == WidgetDay.start(of: date) else { return [] }
        return (ruler ?? []).filter { $0.done == true }.sorted { $0.start < $1.start }.map(\.area)
    }

    /// From 19:00 no work is on show, unless he has started it himself.
    func withoutWork() -> WidgetSnapshot {
        func stays(_ item: Item) -> Bool { item.started == true || !["education", "applications"].contains(item.area ?? "") }
        var calm = self
        calm.current = current.flatMap { stays($0) ? $0 : nil }
        calm.next = next.flatMap { stays($0) ? $0 : nil }
        calm.later = later?.filter(stays)
        return calm
    }

    /// The next meal still to come, or up to 45 minutes past its time.
    func nextMeal(at date: Date) -> Meal? {
        (more?.meals ?? []).filter { $0.at.addingTimeInterval(2700) > date && WidgetDay.days(from: date, to: $0.at) <= 1 }.min { $0.at < $1.at }
    }

    /// The first block of tomorrow, routines aside.
    func firstTomorrow(at date: Date) -> Item? {
        (later ?? []).filter { WidgetDay.days(from: date, to: $0.start) == 1 && $0.place != "Routine" }.min { $0.start < $1.start }
    }

    func dayAhead(_ days: Int, from date: Date) -> Date { WidgetDay.calendar.date(byAdding: .day, value: days, to: WidgetDay.start(of: date)) ?? date }
}

extension WidgetSnapshot {
    /// What the two pages need beside his blocks (nil in older snapshots).
    struct More: Codable, Equatable {
        var meals: [Meal] = []
        /// Birthdays and other special days.
        var dates: [Day] = []
        var gym: Gym?
        /// Cards of his Adventures board, and of Learning.
        var ideas: [String] = []
        var lessons: [Lesson] = []
        /// The book he is in, from his Reading cards.
        var book: String?
        /// One small way back in after some days away, on the day it was sent.
        var back: Back?
    }

    struct Meal: Codable, Equatable {
        /// "Lunch"
        var slot: String
        var at: Date
        var name: String
        var note: String
    }

    struct Day: Codable, Equatable {
        /// WidgetDay.start
        var day: Date
        var title: String
    }

    struct Gym: Codable, Equatable {
        var name: String
        /// WidgetDay.start; nil when no day is planned.
        var day: Date?
        var first: String
        var sets: String
        var others: Int
    }

    struct Lesson: Codable, Equatable {
        var name: String
        var step: String
    }

    struct Back: Codable, Equatable {
        var day: Date
        var step: String
        var blockId: String?
    }

    /// One of a list, another each day, the same all day.
    static func daily<T>(_ list: [T], at date: Date) -> T? {
        guard !list.isEmpty else { return nil }
        let number = Int((WidgetDay.start(of: date).timeIntervalSinceReferenceDate / 86400).rounded())
        return list[((number % list.count) + list.count) % list.count]
    }
}

/// The four fixed places of his first page. What is in each changes with the day; where it is never does.
enum HomePlace: String {
    case top, left, right, bottom

    /// He sees the time to leave from this long before it.
    static let leaveAhead: TimeInterval = 90 * 60

    func widget(_ snapshot: WidgetSnapshot?, at date: Date, travel: Int, book: String, pages: Int) -> HomeWidget {
        let evening = WidgetDay.isEvening(date), day = evening ? snapshot?.withoutWork() : snapshot
        switch self {
        case .top:
            guard let day else { return .next }
            if !evening, let back = day.more?.back, back.day == WidgetDay.start(of: date), day.shown(at: date).now == nil, day.doneToday(at: date).isEmpty { return .back }
            guard evening else { return .next }
            // A routine or a meal is a line on the evening card; his gym or a plan of his own has its Start.
            let own = day.beforeFree(at: date).first
            return own.map { $0.start.timeIntervalSince(date) < HomePlace.leaveAhead } == true ? .next : .rest
        case .left: return evening ? .tomorrow : .free
        case .right:
            let meal = snapshot?.nextMeal(at: date)
            return meal.map { WidgetDay.days(from: date, to: $0.at) <= 0 } == true || snapshot == nil ? .meal : .petals
        case .bottom:
            if let next = day?.leaving(at: date, travel: travel), next.by.timeIntervalSince(date) <= HomePlace.leaveAhead { return .leave(travel: travel) }
            let hasGoal = snapshot?.goal.map { $0.days(from: date) >= 0 } == true
            return evening || (!hasGoal && snapshot != nil) ? .reading(book: book, pages: pages) : .path
        }
    }
}

extension WidgetDay {
    /// 0 for Monday.
    static func weekday(_ date: Date) -> Int { (calendar.component(.weekday, from: start(of: date)) + 5) % 7 }

    /// His evening starts at 19:00: nothing asks for work from then on.
    static func isEvening(_ date: Date) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 19 || hour < 4
    }
}
