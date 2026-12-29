import SwiftUI

/// The calendar: a month with a dot for what is on each day, and the day he chose under it.
struct CalendarPage: View {
    let planner: PlannerStore
    let onSpecialDays: () -> Void

    @Environment(AppModel.self) private var model
    @State private var month: CalendarDay
    @State private var chosen: String
    @State private var event: EventDraft?
    @State private var deadline: DeadlineDraft?
    private let today: String

    init(planner: PlannerStore, today: String = DayKey.key(for: AppClock.now()), onSpecialDays: @escaping () -> Void) {
        self.planner = planner
        self.onSpecialDays = onSpecialDays
        self.today = today
        _chosen = State(initialValue: today)
        _month = State(initialValue: (CalendarDay(today) ?? CalendarDay(year: 2027, month: 1, day: 1)).addingMonths(0))
    }

    var body: some View {
        let rows = planner.rows
        PlanPage(title: "Calendar", id: "screen.calendar") {
            RoundButton(symbol: "gift", label: "Special Days", id: "calendar.special", action: onSpecialDays)
            RoundButton(symbol: "plus", label: "Add an Event", id: "calendar.add") { event = EventDraft(day: chosen) }
        } content: {
            MonthGrid(month: $month, chosen: $chosen, rows: rows, today: today)
            DayList(day: chosen, today: today, rows: rows,
                    onEvent: { event = EventDraft($0, on: chosen) },
                    onDeadline: { deadline = DeadlineDraft($0) })
        }
        .sheet(item: $event) { draft in
            EventForm(draft: draft)
                .environment(model)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $deadline) { draft in
            DeadlineForm(draft: draft, rows: rows)
                .environment(model)
                .presentationDragIndicator(.visible)
        }
    }
}

/// A month of days, Monday first.
struct MonthGrid: View {
    @Binding var month: CalendarDay
    @Binding var chosen: String
    let rows: PlannerRows
    let today: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What a day's dots stand for, in the order they are drawn.
    enum Mark: Int, CaseIterable {
        case event, special, deadline
    }

    /// Everything the month shows, worked out once a drawing: days with their marks.
    static func marks(_ rows: PlannerRows, from first: CalendarDay, count: Int) -> [String: Set<Mark>] {
        var marks: [String: Set<Mark>] = [:]
        let days = (0..<count).map { first.adding($0).key }
        for event in rows.events.values where event.deletedAt == nil {
            for day in event.recur == nil ? days.filter({ $0 == event.day }) : days where event.falls(on: day) {
                marks[day, default: []].insert(event.isSpecial ? .special : .event)
            }
        }
        for deadline in rows.deadlines.values where deadline.deletedAt == nil && deadline.doneAt == nil {
            if let day = deadline.dueDay { marks[day, default: []].insert(.deadline) }
        }
        return marks
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let first = month.adding(-month.weekday)
        let weeks = (month.weekday + month.monthLength + 6) / 7
        let marks = MonthGrid.marks(rows, from: first, count: weeks * 7)
        VStack(spacing: Tokens.Space.s2) {
            HStack(spacing: Tokens.Space.s2) {
                Text(MonthGrid.title(month))
                    .scaledDisplay(Tokens.Text.lg)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("calendar.month")
                Spacer(minLength: 0)
                if month.key.prefix(7) != today.prefix(7) {
                    Button("Today") { go(to: today) }
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .buttonStyle(TextButtonStyle())
                        .accessibilityIdentifier("calendar.today")
                }
                RoundButton(symbol: "chevron.left", label: "Month Before", id: "calendar.before") { turn(-1) }
                RoundButton(symbol: "chevron.right", label: "Next Month", id: "calendar.next") { turn(1) }
            }
            HStack(spacing: 0) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { pair in
                    Text(pair.element)
                        .scaledFont(Tokens.Text.xs, weight: .semibold)
                        .foregroundStyle(palette.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(0..<weeks, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { place in
                        let day = first.adding(week * 7 + place)
                        cell(day, marks: marks[day.key] ?? [], palette: palette)
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(Tokens.Space.s3)
        .card(Tokens.Radius.sheet, fill: palette.paper3)
    }

    private func cell(_ day: CalendarDay, marks: Set<Mark>, palette: Tokens.Palette) -> some View {
        let key = day.key
        let isChosen = key == chosen, isToday = key == today, inMonth = day.month == month.month
        let ink: Color = isChosen ? palette.buttonInk : palette.ink
        return Button {
            Haptics.play(.drop)
            withAnimation(Motion.state(reduceMotion)) {
                chosen = key
                if !inMonth { month = day.addingMonths(0) }
            }
        } label: {
            VStack(spacing: 3) {
                Text("\(day.day)")
                    .scaledFont(Tokens.Text.md, weight: isToday || isChosen ? .semibold : .regular, digits: true)
                    .foregroundStyle(ink.opacity(inMonth || isChosen ? 1 : 0.35))
                HStack(spacing: 3) {
                    ForEach(Mark.allCases.filter(marks.contains), id: \.self) { mark in
                        Circle().fill(MonthGrid.colour(mark, palette, scheme)).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
                .opacity(inMonth ? 1 : 0.4)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .background {
                if isChosen {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.button)
                } else if isToday {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.muted, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MonthGrid.spoken(key, marks: marks, today: today))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("day.\(key)")
    }

    static func colour(_ mark: Mark, _ palette: Tokens.Palette, _ scheme: ColorScheme) -> Color {
        switch mark {
        case .event: return Tokens.Area.education
        case .special: return SpecialDays.amber
        case .deadline: return Tokens.missedLine(scheme)
        }
    }

    // labels off: read aloud
    static func spoken(_ day: String, marks: Set<Mark>, today: String) -> String {
        var parts = [PlannerWords.near(day, today: today)]
        if marks.contains(.event) { parts.append("something on") }
        if marks.contains(.special) { parts.append("a special day") }
        if marks.contains(.deadline) { parts.append("a deadline") }
        return parts.joined(separator: ", ")
    }
    // labels on

    static func title(_ month: CalendarDay) -> String {
        let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                     "October", "November", "December"]
        return "\(names[month.month - 1]) \(String(month.year))"
    }

    private func turn(_ by: Int) {
        Haptics.play(.drop)
        withAnimation(Motion.state(reduceMotion)) { month = month.addingMonths(by) }
    }

    private func go(to day: String) {
        guard let that = CalendarDay(day) else { return }
        withAnimation(Motion.state(reduceMotion)) {
            month = that.addingMonths(0)
            chosen = day
        }
    }
}

/// What is on one day: events, then what is due.
struct DayList: View {
    let day: String
    let today: String
    let rows: PlannerRows
    let onEvent: (PlannerRows.Event) -> Void
    let onDeadline: (PlannerRows.Deadline) -> Void

    var body: some View {
        let events = rows.events(on: day), deadlines = rows.deadlines(on: day)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            GroupHeading(text: PlannerWords.near(day, today: today))
            if events.isEmpty && deadlines.isEmpty {
                EmptyLine(text: "Nothing on this day.", id: "calendar.empty")
            }
            if !events.isEmpty {
                RowGroup(items: events, divider: Tokens.Space.s4 + 38 + Tokens.Space.s3) { event in
                    EventRow(event: event, onOpen: { onEvent(event) })
                }
            }
            if !deadlines.isEmpty {
                RowGroup(items: deadlines, divider: Tokens.Space.s4 + 38 + Tokens.Space.s3) { deadline in
                    PlanRow(symbol: deadline.doneAt == nil ? "flag" : "checkmark", colour: nil, title: deadline.title,
                            detail: ["Due", deadline.dueTime].compactMap { $0 }.joined(separator: " "), value: "",
                            id: "calendar.deadline.\(deadline.id)", onOpen: { onDeadline(deadline) })
                }
            }
        }
    }
}

struct EventRow: View {
    let event: PlannerRows.Event
    let onOpen: () -> Void

    var body: some View {
        let words = [event.timeText, event.place, event.isSpecial ? nil : event.repeatText].compactMap { $0 }
        PlanRow(symbol: event.isBirthday ? "gift" : event.isSpecial ? "star" : event.kind == "shift" ? "briefcase" : "calendar",
                colour: event.isSpecial ? SpecialDays.amber : Tokens.Area.education,
                title: event.title, detail: event.isSpecial ? event.repeatText ?? event.timeText : words.joined(separator: " · "), value: "",
                id: "event.\(event.id)",
                // Shifts are kept on the laptop.
                onOpen: event.kind == "shift" ? nil : onOpen)
    }
}

/// A row with a picture on a tile, its name and a line under it.
struct PlanRow: View {
    let symbol: String
    /// Nil: quiet.
    let colour: Color?
    let title: String
    let detail: String
    let value: String
    let id: String
    /// Nil: only to read.
    let onOpen: (() -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button { onOpen?() } label: {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(colour.map { scheme == .dark ? $0 : $0.mix(with: .black, by: 0.38) } ?? palette.muted)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(colour?.opacity(scheme == .dark ? 0.2 : 0.16) ?? palette.neutral))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                    if !detail.isEmpty {
                        Text(detail)
                            .scaledFont(Tokens.Text.sm, digits: true)
                            .foregroundStyle(palette.muted)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Tokens.Space.s2)
                Text(value)
                    .scaledFont(Tokens.Text.sm, digits: true)
                    .foregroundStyle(palette.muted)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onOpen == nil)
        .accessibilityIdentifier(id)
    }
}
