import CoreGraphics
import Foundation

/// The maths behind moving blocks about on Today, kept apart from the views so it can be tested:
/// where a dragged block lands, the next free time, and "push the rest of the day back".
enum DayMoves {
    typealias Span = (start: Date, end: Date)

    /// Times move in 5 minute steps, as the server's planner does.
    static let step: TimeInterval = 5 * 60
    /// A gap shorter than this is only space; from here up it is a slot he can tap to fill.
    static let slotMinutes = 45

    /// Up to the next 5 minute mark.
    static func roundedUp(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / step).rounded(.up) * step)
    }

    static func roundedDown(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / step).rounded(.down) * step)
    }

    static func nearestStep(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / step).rounded() * step)
    }

    static func isFree(_ start: Date, length: TimeInterval, busy: [Span]) -> Bool {
        let end = start.addingTimeInterval(length)
        return !busy.contains { $0.start < end && $0.end > start }
    }

    /// The free start nearest to where he let go, on a 5 minute mark, not before `earliest` and
    /// ending by `latest`. Nil when the block fits nowhere.
    static func landing(near raw: Date, length: TimeInterval, busy: [Span], earliest: Date, latest: Date) -> Date? {
        let first = roundedUp(earliest)
        let last = latest.addingTimeInterval(-length)
        guard first <= last else { return nil }
        let wanted = min(max(nearestStep(raw), first), last)
        var candidates = [wanted, first]
        for span in busy {
            candidates.append(roundedUp(span.end))
            candidates.append(roundedDown(span.start.addingTimeInterval(-length)))
        }
        return candidates
            .filter { $0 >= first && $0 <= last && isFree($0, length: length, busy: busy) }
            .min { abs($0.timeIntervalSince(wanted)) < abs($1.timeIntervalSince(wanted)) }
    }

    /// The first free start at or after `from`, on a 5 minute mark, ending by `latest`.
    static func nextFree(length: TimeInterval, from: Date, busy: [Span], latest: Date) -> Date? {
        var start = roundedUp(from)
        for span in busy.sorted(by: { $0.start < $1.start }) where span.end > start {
            if span.start >= start.addingTimeInterval(length) { break }
            start = roundedUp(span.end)
        }
        return start.addingTimeInterval(length) <= latest ? start : nil
    }

    /// A height in the agenda and the moment it stands for.
    struct Knot: Equatable {
        let y: CGFloat
        let time: Date
    }

    /// The moment at a height in the agenda. The list is not drawn to scale, so the time runs evenly
    /// between the edges of the rows around it; above the first row and below the last it runs a minute a point.
    static func time(at y: CGFloat, knots: [Knot]) -> Date? {
        var line: [Knot] = []
        for knot in knots.sorted(by: { $0.y == $1.y ? $0.time < $1.time : $0.y < $1.y }) {
            // Overlapping rows never make time run backwards.
            if let last = line.last, knot.time < last.time { continue }
            line.append(knot)
        }
        guard let first = line.first, let last = line.last else { return nil }
        if y <= first.y { return first.time.addingTimeInterval(TimeInterval(y - first.y) * 60) }
        if y >= last.y { return last.time.addingTimeInterval(TimeInterval(y - last.y) * 60) }
        for (above, below) in zip(line, line.dropFirst()) where y <= below.y {
            let height = below.y - above.y
            let part = height > 0 ? TimeInterval((y - above.y) / height) : 0
            return above.time.addingTimeInterval(below.time.timeIntervalSince(above.time) * part)
        }
        return last.time
    }
}

/// Scrolling the page while a block is held near its top or bottom edge.
enum EdgeScroll {
    static let zone: CGFloat = 90
    static let fastest: CGFloat = 9

    /// Points to scroll in one frame for a finger at `y`, between the edges of what shows of the page:
    /// up is negative, 0 away from the edges, faster the closer it is.
    static func step(y: CGFloat, top: CGFloat, bottom: CGFloat) -> CGFloat {
        guard bottom - top > zone * 2 else { return 0 }
        if y < top + zone { return -fastest * min((top + zone - y) / zone, 1) }
        if y > bottom - zone { return fastest * min((y - bottom + zone) / zone, 1) }
        return 0
    }
}

/// What Today offers when a block he had started ended late and ran into what comes next. Nothing
/// happens while it runs over; the question comes when he ends it (his rule, 23 Dec 2026).
struct DayPush: Equatable {
    /// A block as this needs it: pure values, so tests need no store.
    struct Item: Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        /// Planned and not fixed: the ones that may move.
        let movable: Bool
    }

    struct Move: Equatable, Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
    }

    enum Reach {
        /// Every block still to come moves by the same time.
        case everything
        /// Only blocks in the way move, each just far enough.
        case overlapsOnly
    }

    /// How late the next block is now.
    let minutes: Int
    let moves: [Move]
    /// Blocks that no longer fit before the day ends; with any, the push is not offered.
    let unplaced: [String]

    /// Whether the block that just ended ran into a movable one: that one should have begun already.
    static func ranInto(_ items: [Item], endedStart: Date, now: Date) -> Bool {
        items.contains { $0.movable && $0.start >= endedStart && $0.start < now }
    }

    /// Whether to ask at all, at the moment he ends one. `planned` is its slot, `ran` when it really ran:
    /// it went on past its slot or began before it, over a block that should have begun meanwhile, and
    /// it was not forgotten hours ago.
    static func shouldAsk(_ items: [Item], planned: DayMoves.Span, ran: DayMoves.Span, now: Date) -> Bool {
        guard now > planned.end || ran.start < planned.start else { return false }
        guard now < max(planned.end, ran.end).addingTimeInterval(NowSummary.longestOverrun) else { return false }
        return ranInto(items, endedStart: began(items, planned: planned, ran: ran), now: now)
    }

    /// From when the rest is pushed: when it began, or the start of a block that came after it in the
    /// plan and was on by then (lunch of 15:15 begun at 17:10, in place of the gym of 17:00).
    static func began(_ items: [Item], planned: DayMoves.Span, ran: DayMoves.Span) -> Date {
        items.filter { $0.movable && $0.start >= planned.start && $0.start < ran.start && $0.end > ran.start }
            .map(\.start).min() ?? ran.start
    }

    /// `items` are the day's unfinished blocks. Whatever began before the ended one stays put, and
    /// its time is taken (a long shift he is still on).
    static func make(_ items: [Item], endedStart: Date, now: Date, latest: Date, reach: Reach) -> DayPush {
        let from = DayMoves.roundedUp(now)
        let rest = items.filter { $0.start >= endedStart }.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        let movable = rest.filter(\.movable)
        guard let first = movable.first, first.start < from else { return DayPush(minutes: 0, moves: [], unplaced: []) }
        let late = from.timeIntervalSince(first.start)
        let moving = Set(movable.map(\.id))
        var busy: [DayMoves.Span] = items.filter { !moving.contains($0.id) }.map { ($0.start, $0.end) }
        var cursor = from
        var moves: [Move] = []
        var unplaced: [String] = []
        for item in movable {
            let length = item.end.timeIntervalSince(item.start)
            let wanted = reach == .everything ? item.start.addingTimeInterval(late) : item.start
            // A block not in the way keeps its exact time, on a 5 minute mark or not.
            if reach == .overlapsOnly, item.start >= cursor, DayMoves.isFree(item.start, length: length, busy: busy) {
                cursor = item.end
                continue
            }
            guard let start = DayMoves.nextFree(length: length, from: max(wanted, cursor), busy: busy, latest: latest) else {
                unplaced.append(item.title)
                continue
            }
            let end = start.addingTimeInterval(length)
            busy.append((start, end))
            cursor = end
            if start != item.start { moves.append(Move(id: item.id, title: item.title, start: start, end: end)) }
        }
        return DayPush(minutes: Int((late / 60).rounded()), moves: moves, unplaced: unplaced)
    }

    /// The order to send the moves in: the last block first, so no block ever lands on one that has
    /// not moved out of the way yet (the server refuses an overlap).
    var sendOrder: [Move] { moves.sorted { $0.start > $1.start } }
}
