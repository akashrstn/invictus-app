import SwiftUI

/// Add or change an event, a birthday or a special day.
struct EventForm: View {
    @State private var draft: EventDraft
    @State private var asksWhich = false
    @State private var asksDelete = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(draft: EventDraft) { _draft = State(initialValue: draft) }

    private var heading: String { (draft.isNew ? "New " : "Change ") + draft.kind.title } // in a sentence

    var body: some View {
        PlanForm(title: heading, id: "screen.event", problem: draft.problem, onSave: save,
                 onDelete: draft.isNew ? nil : { delete() }) {
            if draft.isNew {
                ChipRow(values: EventDraft.Kind.allCases, title: { $0.title }, id: { "event.kind.\($0.rawValue)" }, chosen: $draft.kind)
                    .onChange(of: draft.kind) { _, kind in
                        // The other two are whole days, once a year.
                        draft.isAllDay = kind != .event
                        draft.recur = kind == .event ? nil : "yearly"
                    }
            }
            FormText(prompt: draft.kind == .birthday ? "Whose Birthday" : "Title", text: $draft.title, id: "event.title")
            when
            if draft.kind == .event {
                FormPart(title: "Repeats") {
                    ChipRow(values: EventForm.repeats, title: EventForm.repeatTitle, id: { "event.repeat.\($0 ?? "never")" }, chosen: $draft.recur)
                }
                FormText(prompt: "Place", text: $draft.place, id: "event.place")
                ReminderPicker(timed: !draft.isAllDay, chosen: $draft.remind)
            }
            FormText(prompt: "Notes", text: $draft.notes, id: "event.notes", isLong: true)
        }
        .confirmationDialog("Change Which Days?", isPresented: $asksWhich, titleVisibility: .visible) {
            Button("Just This Day") { finish(.thisDay) }
            Button("Every Time") { finish(.everyDay) }
        }
        .confirmationDialog("Delete Which Days?", isPresented: $asksDelete, titleVisibility: .visible) {
            if let event = draft.original {
                Button("Skip This Day") {
                    model.skip(event, on: draft.shownDay)
                    dismiss()
                }
                Button("Delete This and Later Days", role: .destructive) {
                    model.end(event, before: draft.shownDay)
                    dismiss()
                }
                Button("Delete Every One", role: .destructive) {
                    model.delete(event)
                    dismiss()
                }
            }
        }
    }

    private var when: some View {
        VStack(spacing: 0) {
            DayField(title: "Date", day: $draft.day, id: "event.day")
            if draft.kind == .event {
                RowDivider()
                FormSwitch(title: "All Day", isOn: $draft.isAllDay.animation(Motion.state(reduceMotion)), id: "event.allDay")
                if !draft.isAllDay {
                    RowDivider()
                    TimeField(title: "Starts", time: Binding(get: { draft.start }, set: { move(start: $0) }), id: "event.start")
                    RowDivider()
                    TimeField(title: "Ends", time: $draft.end, id: "event.end")
                }
            }
        }
        .modifier(FormCard())
    }

    /// The end moves along, so it stays as long as it was.
    private func move(start: String) {
        let length = draft.minutes
        draft.start = start
        if length <= 12 * 60, let from = ClockText.minutes(start) { draft.end = ClockText.text(from + length) }
    }

    static let repeats: [String?] = [nil, "weekly", "monthly", "yearly"]

    static func repeatTitle(_ recur: String?) -> String {
        switch recur {
        case "weekly": return "Every Week"
        case "monthly": return "Every Month"
        case "yearly": return "Every Year"
        default: return "Never"
        }
    }

    private func save() {
        if draft.asksWhich { asksWhich = true } else { finish(.everyDay) }
    }

    private func finish(_ reach: AppModel.EventReach) {
        Haptics.play(.done)
        model.save(draft, for: reach)
        dismiss()
    }

    private func delete() {
        guard let event = draft.original else { return }
        // A birthday comes once a year: there is nothing to choose.
        if draft.repeats && draft.kind == .event {
            asksDelete = true
        } else {
            model.delete(event)
            dismiss()
        }
    }
}

struct FormCard: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.card(fill: Tokens.Palette.for(scheme).paper3)
    }
}
