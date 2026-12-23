import Foundation
import CoreGraphics
import SwiftData

/// The maths behind Today, kept apart from the views so it can be tested.
///
/// The rail runs at true scale (`scale` points a minute) from `dayStart`. Each block sits at its
/// start time and is as tall as it is long, but never under `minHeight`; a block raised to the
/// minimum pushes the next one down rather than overlap it. The screen draws the day as a
/// column of segments: the gap before each block, the block, and a tail after the last one.
struct TimelineLayout {
    static let defaultScale: CGFloat = 1.1
    static let defaultMinHeight: CGFloat = 44
    static let defaultSpacing: CGFloat = 4
    /// Blocks this long or longer show their first step under the title.
    static let stepMinutes = 45
    /// "Due" lists deadlines from today to this many days ahead.
    static let dueDays = 3

    struct Item: Equatable {
        let id: String
        let start: Date
        let end: Date
        var finished: Bool = false
    }

    struct Slot: Equatable {
        let id: String
        let y: CGFloat
        let height: CGFloat
        var bottom: CGFloat { y + height }
    }

    enum Segment: Equatable {
        case gap(before: Int)
        case block(Int)
        case tail
    }

    /// A point on the rail: which segment, and how far down it.
    struct Mark: Equatable {
        let segment: Segment
        let offset: CGFloat
    }

    struct HourMark: Equatable {
        let label: String
        let mark: Mark
    }

    let items: [Item]
    let dayStart: Date
    let railEnd: Date
    let scale: CGFloat
    let minHeight: CGFloat
    let spacing: CGFloat
    let slots: [Slot]

    /// `items` must be in time order.
    init(items: [Item], dayStart: Date, scale: CGFloat = TimelineLayout.defaultScale,
         minHeight: CGFloat = TimelineLayout.defaultMinHeight, spacing: CGFloat = TimelineLayout.defaultSpacing) {
        self.items = items
        self.dayStart = dayStart
        self.scale = scale
        self.minHeight = minHeight
        self.spacing = spacing
        let lastEnd = items.map(\.end).max() ?? dayStart
        self.railEnd = TimelineLayout.railEnd(lastEnd: lastEnd)

        var made: [Slot] = []
        var bottom: CGFloat? = nil
        for item in items {
            var y = TimelineLayout.minutes(from: dayStart, to: item.start) * scale
            // Raised, touching or overlapping: start just after the one before.
            if let bottom, y < bottom + spacing {
                y = bottom + spacing
            }
            let height = max(TimelineLayout.minutes(from: item.start, to: item.end) * scale, minHeight)
            let slot = Slot(id: item.id, y: max(0, y), height: height)
            made.append(slot)
            bottom = slot.bottom
        }
        self.slots = made
    }

    // MARK: - Segment heights

    /// The empty space above block `index`.
    func gapHeight(before index: Int) -> CGFloat {
        guard slots.indices.contains(index) else { return 0 }
        let above: CGFloat = index == 0 ? 0 : slots[index - 1].bottom
        return max(0, slots[index].y - above)
    }

    /// The rail after the last block, to the next whole hour.
    var tailHeight: CGFloat {
        guard let last = items.last else { return 0 }
        return max(0, TimelineLayout.minutes(from: last.end, to: railEnd) * scale)
    }

    var totalHeight: CGFloat {
        (slots.last?.bottom ?? 0) + tailHeight
    }

    // MARK: - Positions

    /// Where a moment falls on the rail; nil before the start or after the end of the rail.
    func position(of date: Date) -> Mark? {
        if date < dayStart { return nil }
        var gapStart = dayStart
        for (index, item) in items.enumerated() where index < slots.count {
            if date < item.start {
                let span = item.start.timeIntervalSince(gapStart)
                let fraction = span > 0 ? CGFloat(date.timeIntervalSince(gapStart) / span) : 0
                return Mark(segment: .gap(before: index), offset: min(max(fraction, 0), 1) * gapHeight(before: index))
            }
            if date < item.end {
                let span = item.end.timeIntervalSince(item.start)
                let fraction = span > 0 ? CGFloat(date.timeIntervalSince(item.start) / span) : 0
                return Mark(segment: .block(index), offset: min(max(fraction, 0), 1) * slots[index].height)
            }
            gapStart = max(gapStart, item.end)
        }
        let offset = TimelineLayout.minutes(from: gapStart, to: date) * scale
        if offset > tailHeight + 0.0001 { return nil }
        return Mark(segment: .tail, offset: offset)
    }

    /// A label for every whole hour on the rail, from its start to its end.
    func hourMarks() -> [HourMark] {
        var marks: [HourMark] = []
        var moment = dayStart
        while moment <= railEnd {
            if let mark = position(of: moment) {
                marks.append(HourMark(label: TimelineLayout.clock(moment), mark: mark))
            }
            guard let next = DayKey.calendar.date(byAdding: .hour, value: 1, to: moment) else { break }
            moment = next
        }
        return marks
    }

    // MARK: - The rail's ends

    /// The whole hour (London) at or before the first block; 04:00 when there are none.
    static func railStart(firstStart: Date?, day: String) -> Date {
        guard let firstStart else { return DayKey.date(day: day, hour: 4, minute: 0) ?? Date() }
        let calendar = DayKey.calendar
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: firstStart)
        return calendar.date(from: parts) ?? firstStart
    }

    /// The whole hour (London) at or after the last block's end.
    static func railEnd(lastEnd: Date) -> Date {
        let calendar = DayKey.calendar
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: lastEnd)
        guard let floor = calendar.date(from: parts) else { return lastEnd }
        if floor == lastEnd { return floor }
        return calendar.date(byAdding: .hour, value: 1, to: floor) ?? lastEnd
    }

    // MARK: - Which block is which

    /// The block "now" is inside, if it is not finished.
    static func currentIndex(_ items: [Item], now: Date) -> Int? {
        items.firstIndex { !$0.finished && $0.start <= now && now < $0.end }
    }

    /// The block opened with Start: the first not finished one, other than the current one,
    /// that has not ended yet; failing that, the first not finished one missed earlier.
    static func firstOpenIndex(_ items: [Item], now: Date) -> Int? {
        let current = currentIndex(items, now: now)
        let candidates = items.indices.filter { !items[$0].finished && $0 != current }
        if let ahead = candidates.first(where: { items[$0].end > now }) { return ahead }
        return candidates.first
    }

    /// The ids of the block on now and the one opened with Start. `onNow` is the block the Now card
    /// shows as on: while it runs over, the one waiting behind it is next, not on.
    static func marks(_ items: [Item], onNow: String?, now: Date) -> (current: String?, firstOpen: String?) {
        guard let onNow else {
            return (currentIndex(items, now: now).map { items[$0].id }, firstOpenIndex(items, now: now).map { items[$0].id })
        }
        return (onNow, items.first { $0.id != onNow && !$0.finished && now < $0.end }?.id)
    }

    /// Whole minutes left in a block, a part minute counting as one.
    static func minutesLeft(_ item: Item, now: Date) -> Int {
        let seconds = item.end.timeIntervalSince(now)
        if seconds <= 0 { return 0 }
        return Int((seconds / 60).rounded(.up))
    }

    static func showsStep(minutes: Int) -> Bool {
        minutes >= stepMinutes
    }

    // MARK: - Titles and lengths

    /// "MECH0026 Read the brief" gives ("MECH0026", "Read the brief"): a module code (four
    /// capitals, four digits) at the start of a title goes in the block's chip, so the words get
    /// the room.
    static func splitModuleCode(_ title: String) -> (code: String?, rest: String) {
        let parts = title.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 8 else { return (nil, title) }
        let code = parts[0]
        let rest = parts[1].trimmingCharacters(in: .whitespaces)
        let letters = code.prefix(4).allSatisfy { $0.isASCII && $0.isUppercase }
        let digits = code.suffix(4).allSatisfy { $0.isASCII && $0.isNumber }
        guard letters, digits, !rest.isEmpty else { return (nil, title) }
        return (String(code), rest)
    }

    /// "25 min", "1 h", "1 h 30".
    static func durationText(minutes: Int) -> String {
        if minutes < 60 { return "\(max(0, minutes)) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest)"
    }

    // MARK: - Due

    /// Deadlines due from today to `days` days ahead, soonest first. Ticked ones stay, shown ticked.
    static func dueSoon(_ deadlines: [Deadline], today: String, days: Int = TimelineLayout.dueDays) -> [Deadline] {
        let last = DayKey.key(today, addingDays: days)
        return deadlines
            // One he has not ticked stays when its day passes; a ticked one goes.
            .filter { $0.due <= last && ($0.due >= today || !$0.ticked) }
            .sorted { $0.due == $1.due ? $0.title < $1.title : $0.due < $1.due }
    }

    /// "Due today", "Due tomorrow", "Due in 3 days".
    static func dueLabel(_ due: String, today: String) -> String {
        if due < today {
            var late = 1
            while late < 400 && DayKey.key(due, addingDays: late) < today { late += 1 }
            return late == 1 ? "Overdue by 1 day" : "Overdue by \(late) days"
        }
        var days = 0
        while days < 400 && DayKey.key(today, addingDays: days) < due { days += 1 }
        switch days {
        case 0: return "Due today"
        case 1: return "Due tomorrow"
        default: return "Due in \(days) days"
        }
    }

    // MARK: - The foot line

    /// "2 small tasks, 2 things stuck", leaving out a part that is zero; nil when both are.
    static func footerLine(smallTasks: Int, stuck: Int) -> String? {
        var parts: [String] = []
        if smallTasks > 0 { parts.append(smallTasks == 1 ? "1 small task" : "\(smallTasks) small tasks") }
        if stuck > 0 { parts.append(stuck == 1 ? "1 thing stuck" : "\(stuck) things stuck") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: - Helpers

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = DayKey.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    /// "09:30", London time.
    static func clock(_ date: Date) -> String {
        clockFormatter.string(from: date)
    }

    static func minutes(from start: Date, to end: Date) -> CGFloat {
        CGFloat(end.timeIntervalSince(start) / 60)
    }
}
