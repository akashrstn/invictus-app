enum PlannerTaskRules {
    static func isListed(_ task: PlannerTask) -> Bool {
        task.anchor == nil && task.deletedAt == nil
    }

    static func grouped(_ tasks: [PlannerTask]) -> [PlannerTaskList: [PlannerTask]] {
        let visible = tasks.filter(isListed)
        let sorted = visible.sorted {
            if ($0.doneAt == nil) != ($1.doneAt == nil) { return $0.doneAt == nil }
            // Rows waiting to sync get their server rank later. Show them at the end for now.
            return ($0.sortRank ?? "~", $0.id) < ($1.sortRank ?? "~", $1.id)
        }
        var groups: [PlannerTaskList: [PlannerTask]] = [:]
        for task in sorted {
            if let list = PlannerTaskList(rawValue: task.list) {
                groups[list, default: []].append(task)
            }
        }
        return groups
    }

    static func openTodoCount(_ tasks: [PlannerTask]) -> Int {
        tasks.filter { isListed($0) && $0.list == PlannerTaskList.todo.rawValue && $0.doneAt == nil }.count
    }
}
