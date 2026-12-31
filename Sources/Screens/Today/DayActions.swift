import Foundation

/// What he wants to get done by the end of the open day, with no time. Ordinary to-dos with that due day:
/// no table and no action of their own, so the Tasks sheet and the laptop show the same rows.
struct DayActionRow: Identifiable, Equatable {
    let id: String
    let title: String
    let isDone: Bool
    /// "From 30 Dec" on one left from an earlier day; nil on the open day's own.
    let from: String?
}

enum DayActions {
    /// How many show before "N More".
    static let first = 2

    /// The open day's own in his order, then what is left from days before, the latest day first.
    /// One ticked a moment ago (`held`) keeps its place. One with a time is a block, so it is not here.
    static func rows(_ tasks: [PlannerTask], day: String, held: Set<String> = []) -> [DayActionRow] {
        let mine = tasks.filter { isOn($0, day: day, held: held) }
        return mine.sorted { comes($0, before: $1) }.map { task in
            let due = task.dueDay ?? day
            return DayActionRow(id: task.id, title: task.title, isDone: task.doneAt != nil, from: due < day ? tag(due) : nil)
        }
    }

    private static func isOn(_ task: PlannerTask, day: String, held: Set<String>) -> Bool {
        guard task.list == PlannerTaskList.todo.rawValue, task.deletedAt == nil, task.anchor == nil,
              let due = task.dueDay, due <= day else { return false }
        return task.doneAt == nil || held.contains(task.id)
    }

    private static func comes(_ left: PlannerTask, before right: PlannerTask) -> Bool {
        // No row is due later than the open day, so its own come first and then the latest day.
        let leftDay = left.dueDay ?? "", rightDay = right.dueDay ?? ""
        if leftDay != rightDay { return leftDay > rightDay }
        // Rows waiting to sync get their server rank later: at the end for now, in the order he made them.
        let leftRank = left.sortRank ?? "~", rightRank = right.sortRank ?? "~"
        if leftRank != rightRank { return leftRank < rightRank }
        if left.sortRank == nil {
            let leftMade = left.changedAt ?? "", rightMade = right.changedAt ?? ""
            if leftMade != rightMade { return leftMade < rightMade }
        }
        return left.id < right.id
    }

    /// The ticked rows that keep their place: all of them while he may still be ticking (`isBusy`) or while the
    /// Undo of one is there, however long a sheet keeps that waiting. Then they go at once.
    static func stillHeld(_ held: Set<String>, isBusy: Bool, hasUndo: (String) -> Bool) -> Set<String> {
        isBusy || held.contains(where: hasUndo) ? held : []
    }

    static func tag(_ day: String) -> String {
        guard let date = DayKey.date(day: day, hour: 12, minute: 0) else { return "From " + day }
        return "From " + LondonFormat.shortDay.string(from: date)
    }

    /// The first ones, and any in `keeping` (just added, or being edited); all of them once he has opened it.
    static func shown(_ rows: [DayActionRow], expanded: Bool, keeping: Set<String> = []) -> [DayActionRow] {
        if expanded { return rows }
        return rows.enumerated().filter { $0.offset < first || keeping.contains($0.element.id) }.map { $0.element }
    }
}

/// The words in the add field. They stay until they are queued or he cancels, also over a relaunch.
struct DayActionDraft: Equatable {
    static let key = "today.dayActionDraft"
    static let notSaved = "The phone couldn't save that. Your words are still here."

    var words = ""
    var isOpen = false
    var problem: String?

    /// `saved`: what he had typed when the app or the screen last went.
    init(saved: String = "") {
        words = saved
        isOpen = !SmallTaskRules.cleanTitle(saved).isEmpty
    }

    var isEmpty: Bool { SmallTaskRules.cleanTitle(words).isEmpty }

    /// Return: the title to queue, with the field empty already, so a second Return finds nothing to add.
    /// Nil with no words: the field closes.
    mutating func submit() -> String? {
        let title = SmallTaskRules.cleanTitle(words)
        words = ""
        problem = nil
        if title.isEmpty {
            isOpen = false
            return nil
        }
        return title
    }

    /// It could not be queued.
    mutating func putBack(_ typed: String) {
        words = typed
        isOpen = true
        problem = DayActionDraft.notSaved
    }
}

/// The row whose words he is changing.
struct DayActionEdit: Equatable {
    let id: String
    /// The words as they were when he opened it.
    let opened: String
    var words: String
    var problem: String?
}

extension AppModel {
    /// Queues one change to a day action and sends it. False when the phone could not save it.
    func saveDayAction(_ draft: ActionDraft, about id: String, say line: String? = nil, undo back: ActionDraft? = nil) -> Bool {
        guard let engine, engine.enqueueOnly(draft) else { return false }
        Task { await engine.syncNow() }
        if let line, let back {
            self.undo.show(line, about: id, undo: { [weak self] in self?.change([back], about: id) })
        }
        return true
    }
}
