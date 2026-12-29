import Foundation

// What the forms for an event, a deadline, a card and a to-do hold, and what of it goes to the server:
// everything for a new one, only what he changed for one that is there. Plain values, so all of it is tested.

/// A field as it goes to the server. `null` empties it.
enum PlannerField: Equatable {
    case text(String), number(Int), list([String]), null

    init(_ text: String?) { self = text.map { .text($0) } ?? .null }
    init(_ number: Int?) { self = number.map { .number($0) } ?? .null }

    var json: Any {
        switch self {
        case .text(let text): return text
        case .number(let number): return number
        case .list(let list): return list
        case .null: return NSNull()
        }
    }
}

typealias PlannerFields = [String: PlannerField]

extension PlannerFields {
    var json: [String: Any] { mapValues(\.json) }

    /// The fields that are not as they were.
    func changed(from old: PlannerFields) -> PlannerFields { filter { old[$0.key] != $0.value } }

    /// Without the ones that hold nothing: what a new row is made of.
    var filled: PlannerFields { filter { $0.value != .null && $0.value != .list([]) } }
}

/// Text he typed, as it is sent: no space at either end, and nothing at all for none.
private func cleaned(_ text: String) -> String? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : text
}

// MARK: - Reminders

/// When the server reminds him, in its own words: "min:30" before the time, or "days:1@18:00".
enum Reminder {
    /// The server keeps five.
    static let most = 5

    /// What the form offers. The ones counted in minutes need a time to count from.
    static func choices(timed: Bool, chosen: [String]) -> [String] {
        let usual = (timed ? ["min:0", "min:10", "min:30", "min:60", "min:120"] : [])
            + ["days:0@09:00", "days:1@18:00", "days:3@09:00", "days:7@09:00"]
        // One set on the laptop that is not among them keeps its chip.
        return usual + chosen.filter { !usual.contains($0) }
    }

    static func title(_ value: String) -> String {
        let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return value }
        if parts[0] == "min", let minutes = Int(parts[1]) {
            return minutes == 0 ? "At the Time" : "\(TimelineLayout.durationText(minutes: minutes)) Before"
        }
        let when = parts[1].split(separator: "@").map(String.init)
        guard parts[0] == "days", when.count == 2, let days = Int(when[0]) else { return value }
        switch days {
        case 0: return "On the Day, \(when[1])"
        case 1: return "The Day Before, \(when[1])"
        default: return "\(days) Days Before, \(when[1])"
        }
    }

    /// Without the ones that need a time, when there is none.
    static func fitting(_ values: [String], timed: Bool) -> [String] {
        timed ? values : values.filter { !$0.hasPrefix("min:") }
    }

    static func list(_ text: String?) -> [String] { (text ?? "").split(separator: " ").map(String.init) }
}

/// "HH:MM" and the minutes in it.
enum ClockText {
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    static func text(_ minutes: Int) -> String {
        let minutes = (minutes % 1440 + 1440) % 1440
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

// MARK: - Events

/// An event in its form.
struct EventDraft: Equatable, Identifiable {
    /// What he is adding. A birthday and a special day come every year, for the whole day.
    enum Kind: String, CaseIterable, Identifiable {
        case event, birthday, special
        var id: String { rawValue }
        var title: String {
            switch self {
            case .event: return "Event"
            case .birthday: return "Birthday"
            case .special: return "Special Day"
            }
        }
    }

    /// The new event's id, or the one being changed.
    let id: String
    var kind: Kind
    /// Of a birthday: whose it is.
    var title: String
    var day: String
    var isAllDay: Bool
    var start: String
    var end: String
    /// nil | weekly | monthly | yearly
    var recur: String?
    var place: String
    var notes: String
    var remind: [String]
    /// Nil for a new one.
    let original: PlannerRows.Event?
    /// The day he opened it on: one of its days when it repeats.
    let shownDay: String

    init(day: String, kind: Kind = .event) {
        id = UUID().uuidString.lowercased()
        self.kind = kind
        title = ""
        self.day = day
        isAllDay = kind != .event
        start = "09:00"
        end = "10:00"
        recur = kind == .event ? nil : "yearly"
        place = ""
        notes = ""
        remind = []
        original = nil
        shownDay = day
    }

    init(_ event: PlannerRows.Event, on day: String) {
        id = event.id
        kind = event.isBirthday ? .birthday : event.isSpecial ? .special : .event
        title = event.isBirthday ? event.name : event.title
        self.day = day
        isAllDay = event.startTime == nil
        start = event.startTime ?? "09:00"
        end = event.endTime ?? event.startTime ?? "10:00"
        recur = event.recur
        place = event.place ?? ""
        notes = event.notes ?? ""
        remind = Reminder.list(event.remind)
        original = event
        shownDay = day
    }

    var isNew: Bool { original == nil }
    var repeats: Bool { original?.recur != nil }

    /// How long it lasts. An end before the start is on the next day.
    var minutes: Int {
        guard !isAllDay, let from = ClockText.minutes(start), let to = ClockText.minutes(end) else { return 0 }
        return to >= from ? to - from : to + 1440 - from
    }

    /// What stops it from being saved, in words; nil when nothing does.
    var problem: String? {
        if cleaned(title) == nil { return kind == .birthday ? "It needs a name." : "It needs a title." }
        // A night out ends after midnight; a slip of the wheel ends "23 hours" later.
        if minutes > 12 * 60 { return "It ends before it starts." }
        return nil
    }

    private var fullTitle: String {
        let title = cleaned(title) ?? ""
        return kind == .birthday ? title + "'s Birthday" : title
    }

    /// The first day of the whole event: moved along with the day on show.
    private var firstDay: String {
        guard let original else {
            // The year of a birthday is not known: 2000 says so, and has a 29 February.
            guard recur == "yearly", kind != .event, let that = CalendarDay(day) else { return day }
            return CalendarDay(year: 2000, month: that.month, day: that.day).key
        }
        guard original.recur != nil else { return day }
        guard day != shownDay, let first = CalendarDay(original.day), let from = CalendarDay(shownDay),
              let to = CalendarDay(day) else { return original.day }
        if original.recur == "yearly" {
            let month = CalendarDay(year: first.year, month: to.month, day: 1)
            return CalendarDay(year: first.year, month: to.month, day: min(to.day, month.monthLength)).key
        }
        return first.adding(to.number - from.number).key
    }

    /// Everything in the form. `once`: for one day of a repeating event, which keeps the rest of its days.
    private func fields(once: Bool) -> PlannerFields {
        var fields: PlannerFields = [
            "title": .text(fullTitle),
            "start_time": PlannerField(isAllDay ? nil : start),
            "end_time": PlannerField(isAllDay || end == start ? nil : end),
            "place": PlannerField(cleaned(place)), "notes": PlannerField(cleaned(notes)),
            "remind": .list(kind == .event ? Reminder.fitting(remind, timed: !isAllDay) : []),
        ]
        if once {
            fields["to_day"] = .text(day)
        } else {
            fields["day"] = .text(firstDay)
            fields["recur"] = PlannerField(recur)
            fields["kind"] = .text(kind == .event ? "event" : "special")
        }
        return fields
    }

    /// What a new event is made of.
    var added: PlannerFields { fields(once: false).filled }

    /// What he changed, for every day of it.
    var changes: PlannerFields { fields(once: false).changed(from: before.fields(once: false)) }

    /// What he changed, for the day on show only.
    var dayChanges: PlannerFields { fields(once: true).changed(from: before.fields(once: true)) }

    /// The fields those changes touch, as they were: what Undo sends.
    var restoring: PlannerFields {
        var back = before.fields(once: false).filter { changes[$0.key] != nil }
        // Turned into a single event, it lost its last day too.
        if back["recur"] != nil, let until = original?.untilDay { back["until_day"] = .text(until) }
        return back
    }

    private var before: EventDraft { original.map { EventDraft($0, on: shownDay) } ?? self }

    /// He is asked whether it is for this day or for all of them. A change to how it repeats can only be
    /// for all, and a birthday is the same one every year.
    var asksWhich: Bool { repeats && kind == .event && recur == original?.recur && !dayChanges.isEmpty }
}

extension PlannerRows.Event {
    private static let birthdayEndings = ["'s birthday", "’s birthday"] // not a label

    /// Told by its title, "Maya Hill's Birthday", as on the laptop.
    var isBirthday: Bool { isSpecial && PlannerRows.Event.birthdayEndings.contains { title.lowercased().hasSuffix($0) } }

    /// Whose birthday it is; any other event's title.
    var name: String { isBirthday ? String(title.dropLast("'s Birthday".count)) : title }
}

// MARK: - Special days

/// A birthday or another day that matters, with when it comes next.
struct SpecialDay: Equatable, Identifiable {
    let event: PlannerRows.Event
    let next: String
    let daysAway: Int
    /// Which of the ring's colours is its own.
    let colour: Int

    var id: String { event.id }
    var name: String { event.name }

    /// "MH", or "" for a day that is not a person's, which shows a star.
    var initials: String {
        guard event.isBirthday else { return "" }
        let words = event.name.split(separator: " ").filter { $0.first?.isLetter == true }
        let ends = words.count > 1 ? [words.first, words.last] : [words.first]
        return ends.compactMap { $0?.first.map { String($0).uppercased() } }.joined()
    }

    var awayText: String {
        switch daysAway {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return "In \(daysAway) Days"
        }
    }

    /// Where it sits on the year's ring, from 0 at 1 January to 1.
    var share: Double { SpecialDay.share(of: next) }

    static func share(of day: String) -> Double {
        guard let that = CalendarDay(day) else { return 0 }
        let first = CalendarDay(year: that.year, month: 1, day: 1).number
        let length = CalendarDay(year: that.year + 1, month: 1, day: 1).number - first
        return Double(that.number - first) / Double(length)
    }

    /// The ring's six (SpecialDays.colours), the same on the laptop.
    static let colours = 6

    /// Where the dots go: ones that would nearly touch are pushed apart along the ring, evenly round their
    /// middle, so each can be pressed. At least a week's worth from centre to centre, as on the laptop.
    static func spread(_ shares: [Double], gap wanted: Double = 7.0 / 365) -> [Double] {
        guard shares.count > 1 else { return shares }
        let gap = min(wanted, 1 / Double(shares.count))
        // Groups of dots side by side, each round its own middle, in order from the start of the year.
        var groups: [(middle: Double, members: [Int])] = shares.indices.sorted { (shares[$0], $0) < (shares[$1], $1) }
            .map { (shares[$0], [$0]) }
        var index = 0, untouched = 0
        while groups.count > 1, untouched < groups.count {
            index %= groups.count
            let next = (index + 1) % groups.count
            let one = groups[index], other = groups[next]
            // Past the end of the year the ring goes on.
            let there = next == 0 ? other.middle + 1 : other.middle
            let sizes = (Double(one.members.count), Double(other.members.count))
            guard there - one.middle < gap * (sizes.0 + sizes.1) / 2 - 1e-9 else {
                index += 1
                untouched += 1
                continue
            }
            let middle = (one.middle * sizes.0 + there * sizes.1) / (sizes.0 + sizes.1)
            groups[index] = (middle, one.members + other.members)
            groups.remove(at: next)
            index = max(0, min(index, groups.count - 1))
            untouched = 0
        }
        var placed = shares
        for group in groups {
            for (place, member) in group.members.enumerated() {
                let at = group.middle + (Double(place) - Double(group.members.count - 1) / 2) * gap
                placed[member] = at - at.rounded(.down)
            }
        }
        return placed
    }
}

extension PlannerRows {
    /// Every special day still to come, the soonest first. The colours go round the yearly ones in the order
    /// of the year, so each is the same colour all year, in both apps, and neighbours differ.
    func specialDays(from today: String) -> [SpecialDay] {
        guard let now = CalendarDay(today) else { return [] }
        let all = events.values.filter { $0.isSpecial && $0.deletedAt == nil }
            .sorted { a, b in
                let first = (a.recur == "yearly" ? 0 : 1, String(a.day.suffix(5)), a.title, a.id)
                return first < (b.recur == "yearly" ? 0 : 1, String(b.day.suffix(5)), b.title, b.id)
            }
        return all.enumerated().compactMap { index, event -> SpecialDay? in
            guard let next = event.next(from: today), let that = CalendarDay(next) else { return nil }
            return SpecialDay(event: event, next: next, daysAway: that.number - now.number, colour: index % SpecialDay.colours)
        }.sorted { ($0.next, $0.name, $0.id) < ($1.next, $1.name, $1.id) }
    }

    /// Today's, until he has swiped each away.
    func toWish(on today: String) -> [SpecialDay] {
        specialDays(from: today).filter { $0.next == today && $0.event.wishedDay != today }
    }
}

// MARK: - Deadlines

/// A deadline in its form.
struct DeadlineDraft: Equatable, Identifiable {
    let id: String
    var title: String
    var day: String?
    var time: String?
    var lane: String?
    var notes: String
    var remind: [String]
    let original: PlannerRows.Deadline?

    init(day: String?) {
        id = UUID().uuidString.lowercased()
        title = ""
        self.day = day
        notes = ""
        remind = []
        original = nil
    }

    init(_ deadline: PlannerRows.Deadline) {
        id = deadline.id
        title = deadline.title
        day = deadline.dueDay
        time = deadline.dueTime
        lane = deadline.laneId
        notes = deadline.notes ?? ""
        remind = Reminder.list(deadline.remind)
        original = deadline
    }

    var isNew: Bool { original == nil }
    var problem: String? { cleaned(title) == nil ? "It needs a title." : nil }

    private var fields: PlannerFields {
        let time = day == nil ? nil : time
        return ["title": .text(cleaned(title) ?? ""), "due_day": PlannerField(day), "due_time": PlannerField(time),
                "lane": PlannerField(lane), "notes": PlannerField(cleaned(notes)),
                "remind": .list(day == nil ? [] : Reminder.fitting(remind, timed: time != nil))]
    }

    private var before: DeadlineDraft { original.map { DeadlineDraft($0) } ?? self }

    var added: PlannerFields { fields.filled }
    var changes: PlannerFields { fields.changed(from: before.fields) }
    var restoring: PlannerFields { before.fields.filter { changes[$0.key] != nil } }
}

// MARK: - Cards

/// A board's card in its sheet. Its column and place are one kind of change for the server, the rest another.
struct CardDraft: Equatable, Identifiable {
    let id: String
    var title: String
    var col: String
    var board: String
    var lane: String?
    var minutes: Int?
    var recur: String?
    let original: PlannerRows.Card?

    init(board: String, lane: String?) {
        id = UUID().uuidString.lowercased()
        title = ""
        col = "todo"
        self.board = board
        self.lane = lane
        original = nil
    }

    init(_ card: PlannerRows.Card) {
        id = card.id
        title = card.title
        col = card.col
        board = card.boardId
        lane = card.laneId
        minutes = card.minutes
        recur = card.recur
        original = card
    }

    var isNew: Bool { original == nil }
    var problem: String? { cleaned(title) == nil ? "It needs a title." : nil }

    private var words: PlannerFields {
        ["title": .text(cleaned(title) ?? ""), "minutes": PlannerField(minutes), "recur": PlannerField(recur)]
    }
    private var place: PlannerFields { ["board": .text(board), "lane": PlannerField(lane), "col": .text(col)] }
    private var before: CardDraft { original.map { CardDraft($0) } ?? self }

    var added: PlannerFields { words.merging(place) { word, _ in word }.filled }
    var changes: PlannerFields { words.changed(from: before.words) }
    /// All three, as a part belongs to its board; empty when it stays where it is.
    var move: PlannerFields { place == before.place ? [:] : place }
    var restoring: PlannerFields { before.words.filter { changes[$0.key] != nil } }
    var movingBack: PlannerFields { move.isEmpty ? [:] : before.place }
}

// MARK: - To-dos

/// A to-do's name, area and due day.
struct TaskDraft: Equatable, Identifiable {
    let id: String
    var title: String
    var area: String?
    var day: String?
    private let was: PlannerFields
    private let anchor: String?

    init(_ task: PlannerTask) {
        id = task.id
        title = task.title
        area = task.area
        day = task.dueDay
        anchor = task.anchor
        was = ["title": .text(task.title), "area": PlannerField(task.area), "due_day": PlannerField(task.dueDay)]
    }

    var problem: String? { cleaned(title) == nil ? "It needs a title." : nil }

    var changes: PlannerFields {
        var next = (["title": .text(cleaned(title) ?? ""), "area": PlannerField(area), "due_day": PlannerField(day)] as PlannerFields)
            .changed(from: was)
        // Its time was for the old day.
        if next["due_day"] != nil, anchor != nil { next["anchor"] = .null }
        return next
    }

    var restoring: PlannerFields {
        var back = was.filter { changes[$0.key] != nil }
        if changes["anchor"] != nil { back["anchor"] = PlannerField(anchor) }
        return back
    }
}
