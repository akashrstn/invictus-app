import Foundation

// His changes to the calendar, the deadlines and the boards: each queued at once, shown at once, and said
// at the foot of the screen with its Undo.

extension AppModel {
    /// The planner's rows, once the server sends them; nil before that, and the pages are not offered.
    var planner: PlannerStore? {
        guard let store = engine?.queue.planner, store.isLoaded else { return nil }
        return store
    }

    /// Queues changes in order and sends them. `undo` gets the first one's id. Without a `line` nothing is said.
    func change(_ drafts: [ActionDraft], about id: String, say line: String? = nil, undo: @escaping (String) -> [ActionDraft] = { _ in [] }) {
        guard let engine, !drafts.isEmpty else { return }
        var first: String?
        for draft in drafts {
            guard let action = try? engine.queue.enqueue(draft) else { return }
            if first == nil { first = action.id }
        }
        Task { await engine.syncNow() }
        guard let line, let first else { return }
        let back = undo(first)
        self.undo.show(line, about: id, undo: back.isEmpty ? nil : { [weak self] in self?.change(back, about: id) })
    }

    // MARK: Events

    enum EventReach { case everyDay, thisDay }

    func save(_ draft: EventDraft, for reach: EventReach = .everyDay) {
        let title = PlannerWords.quoted(draft.title)
        if draft.isNew {
            change([.planner("add_event", draft.id, draft.added.json)], about: draft.id, say: "\(title) is in the calendar.") { _ in
                [.planner("delete_event", draft.id)]
            }
        } else if reach == .thisDay {
            let changes = draft.dayChanges, day = draft.shownDay, new = UUID().uuidString.lowercased()
            guard !changes.isEmpty else { return }
            change([.changeEventDay(draft.id, day: day, newId: new, changes.json)], about: draft.id,
                   say: "\(title) is changed on \(PlannerWords.day(day)) only.") { action in
                [.undoEventDay(action, eventId: draft.id, day: day, newId: new)]
            }
        } else {
            let changes = draft.changes
            guard !changes.isEmpty else { return }
            change([.planner("edit_event", draft.id, changes.json)], about: draft.id, say: "\(title) is changed.") { _ in
                [.planner("edit_event", draft.id, draft.restoring.json)]
            }
        }
    }

    func delete(_ event: PlannerRows.Event) {
        change([.planner("delete_event", event.id)], about: event.id, say: "\(PlannerWords.quoted(event.title)) is deleted.") { _ in
            [.planner("restore_event", event.id)]
        }
    }

    /// One day of a repeating event off.
    func skip(_ event: PlannerRows.Event, on day: String) {
        change([.skipEventDay(event.id, day: day)], about: event.id,
               say: "\(PlannerWords.quoted(event.title)) is off \(PlannerWords.day(day)).") { _ in [.skipEventDay(event.id, day: day, skip: false)] }
    }

    /// This day of a repeating event and all after it. From its first day on, that is all of it.
    func end(_ event: PlannerRows.Event, before day: String) {
        guard day > event.day, let last = CalendarDay(day)?.adding(-1).key else { return delete(event) }
        change([.planner("edit_event", event.id, ["until_day": last])], about: event.id,
               say: "\(PlannerWords.quoted(event.title)) stops before \(PlannerWords.day(day)).") { _ in
            [.planner("edit_event", event.id, ["until_day": PlannerField(event.untilDay).json])]
        }
    }

    func wish(_ special: SpecialDay) {
        let day = special.next
        change([.wishEvent(special.id, day: day)], about: special.id, say: "\(PlannerWords.quoted(special.event.title)) is dealt with.") { _ in
            [.wishEvent(special.id, day: day, done: false)]
        }
    }

    // MARK: Deadlines

    func save(_ draft: DeadlineDraft) {
        let title = PlannerWords.quoted(draft.title)
        if draft.isNew {
            change([.planner("add_deadline", draft.id, draft.added.json)], about: draft.id, say: "\(title) is in your deadlines.") { _ in
                [.planner("delete_deadline", draft.id)]
            }
        } else if !draft.changes.isEmpty {
            change([.planner("edit_deadline", draft.id, draft.changes.json)], about: draft.id, say: "\(title) is changed.") { _ in
                [.planner("edit_deadline", draft.id, draft.restoring.json)]
            }
        }
    }

    func delete(_ deadline: PlannerRows.Deadline) {
        change([.planner("delete_deadline", deadline.id)], about: deadline.id, say: "\(PlannerWords.quoted(deadline.title)) is deleted.") { _ in
            [.planner("restore_deadline", deadline.id)]
        }
    }

    func toggle(_ deadline: PlannerRows.Deadline) {
        change([.planner(deadline.doneAt == nil ? "done_deadline" : "reopen_deadline", deadline.id)], about: deadline.id)
    }

    // MARK: Cards

    func save(_ draft: CardDraft) {
        let title = PlannerWords.quoted(draft.title)
        if draft.isNew {
            change([.planner("add_chunk", draft.id, draft.added.json)], about: draft.id, say: "\(title) is on the board.") { _ in
                [.planner("delete_chunk", draft.id)]
            }
            return
        }
        var drafts: [ActionDraft] = [], back: [ActionDraft] = []
        if !draft.changes.isEmpty {
            drafts.append(.planner("edit_chunk", draft.id, draft.changes.json))
            back.append(.planner("edit_chunk", draft.id, draft.restoring.json))
        }
        if !draft.move.isEmpty {
            drafts.append(.planner("move_chunk", draft.id, draft.move.json))
            var place = draft.movingBack.json
            // To the very place it had, unless it was still waiting for one.
            if let rank = draft.original?.sortRank, !rank.hasPrefix(PlannerRank.last) { place["rank"] = rank }
            back.append(.planner("move_chunk", draft.id, place))
        }
        change(drafts, about: draft.id, say: "\(title) is changed.") { _ in back }
    }

    func toggle(_ card: PlannerRows.Card) {
        let title = PlannerWords.quoted(card.title)
        if card.isDone {
            change([.planner("reopen_chunk", card.id)], about: card.id, say: "\(title) is open again.") { _ in [.planner("finish_chunk", card.id)] }
        } else {
            change([.planner("finish_chunk", card.id)], about: card.id, say: "\(title) is done.") { _ in
                // Reopened, a card goes to To Do: one he was on goes back to where it was.
                [.planner("reopen_chunk", card.id)] + (card.col == "doing" ? [.planner("move_chunk", card.id, ["col": "doing"])] : [])
            }
        }
    }

    func moveToTop(_ card: PlannerRows.Card, in rows: PlannerRows) {
        guard let rank = rows.topRank(for: card) else { return }
        let before = card.sortRank.flatMap { $0.hasPrefix(PlannerRank.last) ? nil : $0 }
        change([.planner("move_chunk", card.id, ["rank": rank])], about: card.id, say: "\(PlannerWords.quoted(card.title)) is at the top.") { _ in
            before.map { [.planner("move_chunk", card.id, ["rank": $0])] } ?? []
        }
    }

    func delete(_ card: PlannerRows.Card) {
        change([.planner("delete_chunk", card.id)], about: card.id, say: "\(PlannerWords.quoted(card.title)) is deleted.") { _ in
            [.planner("restore_chunk", card.id)]
        }
    }

    // MARK: To-dos

    func save(_ draft: TaskDraft) {
        guard !draft.changes.isEmpty else { return }
        change([.editTask(draft.id, draft.changes.json)], about: draft.id, say: "\(PlannerWords.quoted(draft.title)) is changed.") { _ in
            [.editTask(draft.id, draft.restoring.json)]
        }
    }
}

enum PlannerWords {
    /// A title inside a sentence, without what would end the sentence early.
    static func quoted(_ title: String) -> String {
        "'\(title.trimmingCharacters(in: .whitespacesAndNewlines))'" // in a sentence
    }

    /// "Wed 6 Jan", with the year when it is another one.
    static func day(_ key: String, today: String = DayKey.key(for: AppClock.now())) -> String {
        guard let date = DayKey.date(day: key, hour: 12, minute: 0) else { return key }
        let text = LondonFormat.weekdayAndDay.string(from: date)
        return key.prefix(4) == today.prefix(4) ? text : "\(text) \(key.prefix(4))"
    }

    /// "Today", "Tomorrow", else the day.
    static func near(_ key: String, today: String) -> String {
        if key == today { return "Today" }
        if key == CalendarDay(today)?.adding(1).key { return "Tomorrow" }
        return day(key, today: today)
    }
}
