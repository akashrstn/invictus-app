import Foundation
import SwiftData

enum PlannerTaskRules {
    /// The to-dos whose time is still theirs: from the open day on, one with a block that was not taken
    /// off. The server leaves the time on a to-do that was missed or taken off, so only the block tells.
    struct Held {
        let today: String
        /// Blocks still to do that only this phone has yet, by name alone: one carried over with no signal
        /// has its new day only here.
        private let waiting: Set<String>
        /// Every block, done ones too, by day and name, as the server ties the two.
        private let onDay: Set<String>

        init(_ blocks: [Block], today: String) {
            self.today = today
            var waiting = Set<String>(), onDay = Set<String>()
            for block in blocks where block.linkType == "routine" && block.day >= today && block.state != Block.stateNotNeeded {
                for name in [block.title, block.link ?? block.title] {
                    onDay.insert(block.day + "|" + name)
                    if !block.isFinished, block.changedAt == nil { waiting.insert(name) }
                }
            }
            self.waiting = waiting
            self.onDay = onDay
        }

        func contains(_ task: PlannerTask) -> Bool {
            waiting.contains(task.title) || onDay.contains((task.dueDay ?? "") + "|" + task.title)
        }
    }

    /// One with a time is its block's while that can still be done. Missed or taken off, it is listed like
    /// the others. Done, it is only listed when it was ticked after its day: else its block shows it.
    static func isListed(_ task: PlannerTask, held: Held) -> Bool {
        if task.deletedAt != nil { return false }
        if task.anchor == nil { return true }
        if let done = task.doneAt.flatMap({ ISOTime.parse($0) }) {
            return task.dueDay.map { $0 < DayKey.key(for: done) } ?? true
        }
        return !held.contains(task)
    }

    /// Open before done, overdue and due today first, then in his own order.
    static func grouped(_ tasks: [PlannerTask], held: Held) -> [PlannerTaskList: [PlannerTask]] {
        func key(_ task: PlannerTask) -> (Int, String, String, String) {
            let due = task.dueDay.flatMap { $0 <= held.today ? $0 : nil }
            // Rows waiting to sync get their server rank later. Show them at the end for now.
            return (task.doneAt == nil ? 0 : 1, due ?? "9999", task.sortRank ?? "~", task.id)
        }
        let sorted = tasks.filter { isListed($0, held: held) }.sorted { key($0) < key($1) }
        var groups: [PlannerTaskList: [PlannerTask]] = [:]
        for task in sorted {
            if let list = PlannerTaskList(rawValue: task.list) {
                groups[list, default: []].append(task)
            }
        }
        return groups
    }

    static func openTodoCount(_ tasks: [PlannerTask], held: Held) -> Int {
        tasks.filter { isListed($0, held: held) && $0.list == PlannerTaskList.todo.rawValue && $0.doneAt == nil }.count
    }

    /// The same for a screen that holds only the to-dos: the blocks come from the store they are in.
    static func openTodoCount(_ tasks: [PlannerTask], now: Date = AppClock.now()) -> Int {
        let context = tasks.first { $0.anchor != nil && $0.doneAt == nil }?.modelContext
        let blocks = (try? context?.fetch(FetchDescriptor<Block>())) ?? []
        let settings = (try? context?.fetch(FetchDescriptor<Setting>())) ?? []
        let days = (try? context?.fetch(FetchDescriptor<DaySetting>())) ?? []
        let today = OpenDay.shown(settings: settings, days: days, now: now)
        return openTodoCount(tasks, held: Held(blocks, today: today))
    }
}
