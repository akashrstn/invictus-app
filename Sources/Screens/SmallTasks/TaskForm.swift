import SwiftUI

/// A to-do's name, area and due day.
struct TaskForm: View {
    @State private var draft: TaskDraft
    private let hasArea: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ task: PlannerTask) {
        _draft = State(initialValue: TaskDraft(task))
        hasArea = task.list == PlannerTaskList.todo.rawValue
    }

    var body: some View {
        PlanForm(title: "Change Task", id: "screen.task", problem: draft.problem, onSave: {
            Haptics.play(.done)
            model.save(draft)
            dismiss()
        }, onDelete: nil) {
            FormText(prompt: "What to Do", text: $draft.title, id: "task.title")
            VStack(spacing: 0) {
                FormSwitch(title: "Has a Due Day", isOn: hasDay.animation(Motion.state(reduceMotion)), id: "task.hasDay")
                if let day = draft.day {
                    RowDivider()
                    DayField(title: "Due", day: Binding(get: { day }, set: { draft.day = $0 }), id: "task.day")
                }
            }
            .modifier(FormCard())
            if hasArea {
                FormPart(title: "Area") { AreaChips(area: $draft.area) { "task.area." + $0.lowercased().replacingOccurrences(of: " ", with: "-") } }
            }
        }
    }

    private var hasDay: Binding<Bool> {
        Binding(get: { draft.day != nil }, set: { on in draft.day = on ? DayKey.key(for: AppClock.now()) : nil })
    }
}
