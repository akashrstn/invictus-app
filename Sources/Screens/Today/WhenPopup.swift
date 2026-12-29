import SwiftUI

/// Another day and time for a block, as a pop-up over Today: tap a day, drag to the time (Akash, 29 Dec 2026).
/// It only offers what the planner would take, so work stays out of the evening.
struct WhenPopup: View {
    let item: ReplanPlanner.Item
    let planner: ReplanPlanner
    let onSet: (Date) -> Void
    let onCancel: () -> Void

    @State private var day: String
    @State private var picked: Date
    /// The Monday the two weeks on show begin with.
    @State private var from: CalendarDay
    @State private var shown = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(item: ReplanPlanner.Item, planner: ReplanPlanner, onSet: @escaping (Date) -> Void, onCancel: @escaping () -> Void) {
        self.item = item
        self.planner = planner
        self.onSet = onSet
        self.onCancel = onCancel
        let start = WhenPopup.opening(item, planner)
        let day = DayKey.key(for: start)
        _day = State(initialValue: day)
        _picked = State(initialValue: start)
        let today = CalendarDay(planner.day) ?? CalendarDay(year: 2027, month: 1, day: 1)
        _from = State(initialValue: today.adding(-today.weekday))
    }

    /// It opens on the first free time: today, or the first day after it that has one.
    static func opening(_ item: ReplanPlanner.Item, _ planner: ReplanPlanner) -> Date {
        for ahead in 0...7 {
            if let start = planner.first(item, on: DayKey.key(planner.day, addingDays: ahead)) { return start }
        }
        return planner.earliest
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ZStack {
            Color.black.opacity(shown ? 0.62 : 0)
                .ignoresSafeArea()
                .onTapGesture { close(then: onCancel) }
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                card(palette)
                ScrollView { card(palette) }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .scaleEffect(shown || reduceMotion ? 1 : 0.94)
            .opacity(shown ? 1 : 0)
        }
        .onAppear { withAnimation(Motion.state(reduceMotion)) { shown = true } }
        .accessibilityAction(.escape) { close(then: onCancel) }
    }

    private func close(then action: @escaping () -> Void) {
        withAnimation(Motion.state(reduceMotion)) { shown = false } completion: { action() }
    }

    private func card(_ palette: Tokens.Palette) -> some View {
        let lands = planner.landing(item, near: picked)
        return VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                Text(item.title)
                    .scaledDisplay(Tokens.Text.lg, digits: false)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("when.title")
                Text("Move to Another Time, \(ReplanPlanner.lengthText(minutes: item.minutes))")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
            }
            days(palette)
            time(palette, lands: lands)
            HStack(spacing: Tokens.Space.s2) {
                Button("Cancel") { close(then: onCancel) }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("when.cancel")
                Button("Set This Time") {
                    guard let lands else { return }
                    close { onSet(lands) }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(lands == nil)
                .accessibilityIdentifier("when.set")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(Tokens.Space.s4)
        .card(Tokens.Radius.sheet, fill: palette.paper3)
        .accessibilityAddTraits(.isModal)
    }

    /// The month over the days: of the one he chose while it is on show, else of the first week's end.
    private var titled: CalendarDay {
        if let chosen = CalendarDay(day), day >= from.key, day <= from.adding(13).key { return chosen }
        return from.adding(6)
    }

    private func days(_ palette: Tokens.Palette) -> some View {
        let last = DayKey.key(planner.day, addingDays: ReplanPlanner.farthest)
        return VStack(spacing: Tokens.Space.s1) {
            HStack(spacing: Tokens.Space.s2) {
                Text(MonthGrid.title(titled))
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                Spacer(minLength: 0)
                RoundButton(symbol: "chevron.left", label: "Two Weeks Back", id: "when.before") { turn(-14) }
                    .disabled(from.key <= planner.day)
                    .opacity(from.key <= planner.day ? Tokens.Alpha.disabled : 1)
                RoundButton(symbol: "chevron.right", label: "Next Two Weeks", id: "when.next") { turn(14) }
                    .disabled(from.adding(14).key > last)
                    .opacity(from.adding(14).key > last ? Tokens.Alpha.disabled : 1)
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
            ForEach(0..<2, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { place in
                        cell(from.adding(week * 7 + place), palette)
                    }
                }
            }
        }
    }

    private func cell(_ date: CalendarDay, _ palette: Tokens.Palette) -> some View {
        let key = date.key
        let isChosen = key == day, isToday = key == planner.day
        let open = planner.canPick(item, on: key)
        return Button {
            Haptics.play(.drop)
            withAnimation(Motion.state(reduceMotion)) { choose(key) }
        } label: {
            Text("\(date.day)")
                .scaledFont(Tokens.Text.md, weight: isChosen || isToday ? .semibold : .regular, digits: true)
                .foregroundStyle(isChosen ? palette.buttonInk : palette.ink.opacity(open ? 1 : 0.3))
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    if isChosen {
                        shape.fill(palette.button)
                    } else if isToday {
                        shape.strokeBorder(palette.muted, lineWidth: 1.5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!open)
        .accessibilityLabel(PlannerWords.near(key, today: planner.day))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("when.day.\(key)")
    }

    /// The same clock time on another day, or the nearest it allows.
    private func choose(_ key: String) {
        let wanted = QuickWhen.clockTime(of: picked, on: key)
        day = key
        picked = planner.hours(for: item, on: key).map { min(max(wanted, $0.start), $0.end.addingTimeInterval(-item.length)) } ?? wanted
    }

    private func turn(_ by: Int) {
        Haptics.play(.drop)
        withAnimation(Motion.state(reduceMotion)) { from = from.adding(by) }
    }

    @ViewBuilder
    private func time(_ palette: Tokens.Palette, lands: Date?) -> some View {
        VStack(spacing: Tokens.Space.s2) {
            Text(TimelineLayout.clock(picked))
                .font(.system(size: 44, weight: .semibold).monospacedDigit())
                .tracking(-1.4)
                .foregroundStyle(palette.ink)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(Motion.press(reduceMotion), value: picked)
                .accessibilityHidden(true)
            if let hours = planner.hours(for: item, on: day) {
                TimeRuler(start: hours.start, end: hours.end.addingTimeInterval(-item.length), picked: $picked)
                    .id(day)
                    .accessibilityIdentifier("when.ruler")
            }
            Text(note(lands))
                .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                .foregroundStyle(palette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Tokens.Space.s3)
                .accessibilityIdentifier("when.note")
        }
        .padding(.vertical, Tokens.Space.s3)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper))
    }

    private func note(_ lands: Date?) -> String {
        guard let lands else { return "No room is left that day." }
        let span = QuickWhen.span(lands, minutes: item.minutes, today: planner.day)
        if abs(lands.timeIntervalSince(picked)) < DayMoves.step { return "\(span) is free." }
        return "Something is already there. The nearest free time is \(span)."
    }
}
