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
    }

    var current: Item?
    var next: Item?
    var writtenAt: Date

    /// From the day's blocks not yet finished (any order): the one on at `date`, and the first
    /// one starting after it.
    static func make(items: [Item], at date: Date) -> WidgetSnapshot {
        let sorted = items.sorted { $0.start < $1.start }
        let current = sorted.first { $0.start <= date && date < $0.end }
        let next = sorted.first { $0.start > date }
        return WidgetSnapshot(current: current, next: next, writtenAt: date)
    }

    /// What to show at a later moment from the same snapshot: the next block becomes the one on
    /// once it starts, and the current one drops off when it ends.
    func shown(at date: Date) -> (now: Item?, next: Item?) {
        let items = [current, next].compactMap { $0 }
        let now = items.first { $0.start <= date && date < $0.end }
        let after = items.first { $0.start > date }
        return (now, after)
    }

    /// The moments after `date` when what the widget shows changes, in order.
    func changeDates(after date: Date) -> [Date] {
        let moments = [current?.start, current?.end, next?.start, next?.end].compactMap { $0 }
        return Array(Set(moments.filter { $0 > date })).sorted()
    }
}

/// The snapshot's file in the App Group container shared by the app and the widget. Without the
/// App Group (it may not be granted when signing with a free Apple ID) there is no container:
/// nothing is written, and the widget asks for the app to be opened.
enum WidgetSnapshotStore {
    static let appGroup = "group.io.github.akashrstn.invictus"
    static let fileName = "widget-snapshot.json"

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName)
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
