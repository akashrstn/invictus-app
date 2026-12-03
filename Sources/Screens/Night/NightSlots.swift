import Foundation

/// Tomorrow in miniature for the place-a-chunk sheet: what is already there (blocks of the day
/// and chunks placed with a slot) and the free gaps between, in minutes after midnight.
enum NightSlots {
    /// The window the sheet shows: 08:00 to 23:00, as the server's gaps.
    static let dayStart = 8 * 60
    static let dayEnd = 23 * 60

    struct Busy: Equatable, Identifiable {
        let id: String
        let title: String
        let start: Int
        let end: Int
        let area: BlockArea
    }

    struct Gap: Equatable, Identifiable {
        let start: Int
        let end: Int
        var id: String { "gap-\(start)" }
        var minutes: Int { end - start }

        func fits(_ length: Int) -> Bool { minutes >= length }
    }

    /// One row of the miniature, in time order.
    enum Row: Equatable, Identifiable {
        case busy(Busy)
        case gap(Gap)

        var id: String {
            switch self {
            case .busy(let busy): return "busy-" + busy.id
            case .gap(let gap): return gap.id
            }
        }

        var start: Int {
            switch self {
            case .busy(let busy): return busy.start
            case .gap(let gap): return gap.start
            }
        }
    }

    /// "HH:MM" to minutes after midnight; nil when it cannot be read.
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    /// Minutes after midnight to "HH:MM".
    static func clock(_ minutes: Int) -> String {
        let value = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    /// The free gaps inside the window, around the busy spans (which may overlap or spill out).
    static func gaps(busy: [Busy], from start: Int = dayStart, to end: Int = dayEnd) -> [Gap] {
        var result: [Gap] = []
        var cursor = start
        for item in busy.sorted(by: { $0.start < $1.start }) {
            let from = max(item.start, start)
            let to = min(item.end, end)
            if to <= from { continue }
            if from > cursor { result.append(Gap(start: cursor, end: from)) }
            cursor = max(cursor, to)
        }
        if end > cursor { result.append(Gap(start: cursor, end: end)) }
        return result
    }

    /// Busy spans and gaps, in time order. Busy spans outside the window are left out.
    static func rows(busy: [Busy], from start: Int = dayStart, to end: Int = dayEnd) -> [Row] {
        let inside = busy.filter { $0.end > start && $0.start < end }
        let rows = inside.map { Row.busy($0) } + gaps(busy: busy, from: start, to: end).map { Row.gap($0) }
        return rows.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
    }

    /// The busy spans for a day: the night's fixed events, its cached blocks (London clock times)
    /// and the placed chunk picks.
    static func busy(day: String, blocks: [Block], picks: [Pick], chunks: [NightChunk],
                     events: [NightEvent] = []) -> [Busy] {
        var result: [Busy] = []
        for (index, event) in events.enumerated() {
            guard let start = minutes(event.start) else { continue }
            var stop = minutes(event.end) ?? start + 60
            if stop <= start { stop = start + 60 }
            result.append(Busy(id: "event-\(index)", title: event.title, start: start, end: stop, area: .neutral))
        }
        let calendar = DayKey.calendar
        for block in blocks where block.day == day {
            guard let from = block.start, let to = block.end else { continue }
            let a = calendar.dateComponents([.hour, .minute], from: from)
            let b = calendar.dateComponents([.hour, .minute], from: to)
            let start = (a.hour ?? 0) * 60 + (a.minute ?? 0)
            var stop = (b.hour ?? 0) * 60 + (b.minute ?? 0)
            if stop <= start { stop = 1440 }
            result.append(Busy(id: block.id, title: block.title, start: start, end: stop, area: block.area))
        }
        for pick in picks where pick.day == day && pick.isActive && pick.type == Pick.typeChunk {
            guard let text = pick.slotStart, let start = minutes(text) else { continue }
            let chunk = chunks.first { $0.id == pick.ref }
            let length = pick.slotMin ?? chunk?.min ?? 30
            result.append(Busy(id: pick.id, title: chunk?.title ?? (pick.ref ?? "Chunk"),
                               start: start, end: start + max(length, 5), area: chunk?.area ?? .education))
        }
        return result
    }
}
