import Foundation

// Compiled into both the app (which writes it after each sync) and the widget (which reads it).

/// What the home screen widget shows: the block on now and the next one, as the app last saw them.
struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Equatable {
        var title: String
        var start: Date
        var end: Date
        /// "#RRGGBB": the block's area colour.
        var areaHex: String
        var firstStep: String?
        /// He started it, so it stays on now while it runs over (nil in older snapshots).
        var started: Bool? = nil
        /// What the look and the tick need (nil in older snapshots).
        var id: String? = nil
        /// Its module, or what kind of block it is.
        var place: String? = nil
        var symbol: String? = nil
        /// Its area's light: deep, main, light and side.
        var light: [String]? = nil
        /// About medication: not named on the Lock Screen.
        var isPrivate: Bool? = nil
        /// It has a fixed time, so he may have to leave for it (nil in older snapshots).
        var fixed: Bool? = nil
        /// False for a shift, a lecture or a meal, which have no timer to start.
        var starts: Bool? = nil
        /// BlockArea's name: the widgets have a colour of their own for each.
        var area: String? = nil

        /// The last moment it can be on now.
        var staysUntil: Date {
            started == true ? end.addingTimeInterval(WidgetSnapshot.longestOverrun) : end
        }
    }

    /// A started block still counts as on now for this long past its end, in the app and here.
    static let longestOverrun: TimeInterval = 3 * 3600

    var current: Item?
    var next: Item?
    var writtenAt: Date
    /// Every block of the day still to come when it was written, so the widget stays right all
    /// day without the app writing again (older snapshots have none: then current and next).
    var later: [Item]? = nil
    /// Every block of the day it was written on, done ones too, for the ruler.
    var ruler: [Span]? = nil
    /// Minutes of focus done, by day: the phone keeps today's blocks only, so the week builds up here.
    var focus: [FocusDay]? = nil
    var goal: Goal? = nil
    var more: More? = nil

    struct Span: Codable, Equatable {
        var start: Date
        var end: Date
        var hex: String
        /// nil in older snapshots.
        var done: Bool? = nil
        var area: String? = nil
    }

    /// From the day's blocks not yet finished (any order): the one on at `date`, the one next, and all
    /// of them that have not ended.
    static func make(items: [Item], at date: Date) -> WidgetSnapshot {
        let sorted = items.sorted { $0.start < $1.start }
        return WidgetSnapshot(current: onNow(sorted, at: date), next: next(sorted, at: date), writtenAt: date,
                              later: sorted.filter { $0.staysUntil > date })
    }

    /// The one he started, also when it runs over, else the one whose time it is.
    private static func onNow(_ items: [Item], at date: Date) -> Item? {
        items.last { $0.started == true && $0.start <= date && date < $0.staysUntil }
            ?? items.first { $0.start <= date && date < $0.end }
    }

    /// The first other one with time left: starting later, or waiting behind the one that runs over,
    /// as Today's list has it.
    private static func next(_ items: [Item], at date: Date) -> Item? {
        let current = onNow(items, at: date)
        return items.first { $0 != current && $0.end > date }
    }

    fileprivate var all: [Item] {
        if let later, !later.isEmpty { return later }
        return [current, next].compactMap { $0 }
    }

    /// What to show at a later moment from the same snapshot: whichever block is on, and the next one.
    func shown(at date: Date) -> (now: Item?, next: Item?) {
        let items = all
        return (WidgetSnapshot.onNow(items, at: date), WidgetSnapshot.next(items, at: date))
    }

    /// The moments after `date` when what the widget shows changes, in order.
    func changeDates(after date: Date) -> [Date] {
        let moments = all.flatMap { [$0.start, $0.end, $0.staysUntil] }
        return Array(Set(moments.filter { $0 > date })).sorted()
    }
}

extension WidgetSnapshot {
    /// A line of what follows: a block, or the free time before one.
    struct Row: Equatable {
        var start: Date
        var end: Date
        /// Nil: free.
        var item: Item?
        var minutes: Int { max(0, Int((end.timeIntervalSince(start) / 60).rounded())) }
    }

    /// A gap shorter than this is not worth calling free.
    static let shortestGap: TimeInterval = 15 * 60

    /// What follows on the same day, in order, with the free time between.
    func following(at date: Date, limit: Int, showsFree: Bool = true) -> [Row] {
        let current = shown(at: date).now
        var cursor = max(date, current?.end ?? date)
        var rows: [Row] = []
        for item in left(at: date) where item != current {
            if showsFree, current != nil || !rows.isEmpty, item.start.timeIntervalSince(cursor) >= WidgetSnapshot.shortestGap {
                rows.append(Row(start: cursor, end: item.start, item: nil))
            }
            rows.append(Row(start: item.start, end: item.end, item: item))
            cursor = max(cursor, item.end)
        }
        return Array(rows.prefix(limit))
    }

    /// The blocks of his day not over yet, the one on now among them.
    func left(at date: Date) -> [Item] {
        let day = WidgetDay.start(of: date)
        return all.filter { $0.end > date || $0 == shown(at: date).now }
            .filter { WidgetDay.start(of: $0.start) == day }.sorted { $0.start < $1.start }
    }

    /// Whether it says anything about the day `date` is in: written in it, or holding a block of it.
    func knowsDay(of date: Date) -> Bool {
        let day = WidgetDay.start(of: date)
        return ([writtenAt] + (later ?? []).map(\.start)).contains { WidgetDay.start(of: $0) == day }
    }
}

/// His days in London, from 04:00 to 04:00 as in the app (DayKey, which the widget does not have).
enum WidgetDay {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()

    /// 00:00 on the date of the day a moment belongs to: before 04:00 that is the date before.
    static func start(of date: Date) -> Date {
        let midnight = calendar.startOfDay(for: date)
        if calendar.component(.hour, from: date) >= 4 { return midnight }
        return calendar.date(byAdding: .day, value: -1, to: midnight) ?? midnight
    }

    /// How many days `later` is after `date`.
    static func days(from date: Date, to later: Date) -> Int {
        calendar.dateComponents([.day], from: start(of: date), to: start(of: later)).day ?? 0
    }

    /// The next two times a day begins.
    static func turns(after date: Date) -> [Date] {
        [1, 2].compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start(of: date))
                .flatMap { calendar.date(bySettingHour: 4, minute: 0, second: 0, of: $0) }
        }
    }
}

/// The snapshot's file in the App Group container shared by the app and the widget. Without the
/// App Group (it may not be granted when signing with a free Apple ID) there is no container:
/// nothing is written, and the widget asks for the app to be opened.
enum WidgetSnapshotStore {
    static let fileName = "widget-snapshot.json"

    static var fileURL: URL? {
        AppGroup.folder?.appendingPathComponent(fileName)
    }

    @discardableResult
    static func write(_ snapshot: WidgetSnapshot, to url: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func read(from url: URL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Writes to the App Group file; false when there is no App Group.
    @discardableResult
    static func write(_ snapshot: WidgetSnapshot) -> Bool {
        guard let url = fileURL else { return false }
        return write(snapshot, to: url)
    }

    static func read() -> WidgetSnapshot? {
        guard let url = fileURL else { return nil }
        return read(from: url)
    }
}
