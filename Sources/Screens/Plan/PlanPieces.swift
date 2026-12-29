import SwiftUI

// The parts the calendar, deadline and board pages and their forms are made of.

/// A page under You: its heading, a button beside it, and what is on it.
struct PlanPage<Trailing: View, Content: View>: View {
    let title: String
    let id: String
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(spacing: Tokens.Space.s2) {
                    Text(title)
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(id)
                    Spacer(minLength: 0)
                    trailing()
                }
                content()
            }
            .padding(Tokens.Space.s4)
            .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.paper.ignoresSafeArea())
    }
}

/// A round button with a picture: add, last month, next month.
struct RoundButton: View {
    let symbol: String
    let label: String
    let id: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(palette.ink)
                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                .background(Circle().fill(palette.neutral))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// The small heading over a group of rows.
struct GroupHeading: View {
    let text: String
    var detail = ""
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .scaledFont(Tokens.Text.md, weight: .medium)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Tokens.Space.s2)
            Text(detail)
                .scaledFont(Tokens.Text.sm, digits: true)
        }
        .foregroundStyle(palette.muted)
        .padding(.horizontal, Tokens.Space.s1)
    }
}

/// Rows in one card with a hairline between them.
struct RowGroup<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var divider: CGFloat = Tokens.Space.s4
    @ViewBuilder var row: (Item) -> Row
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { pair in
                if pair.offset > 0 { RowDivider(leading: divider) }
                row(pair.element)
            }
        }
        .card(RowCorners.outer, fill: Tokens.Palette.for(scheme).paper3)
    }
}

/// A page with nothing on it yet.
struct EmptyLine: View {
    let text: String
    let id: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .scaledFont(Tokens.Text.md)
            .foregroundStyle(Tokens.Palette.for(scheme).muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Tokens.Space.s1)
            .accessibilityIdentifier(id)
    }
}

// MARK: - Forms

/// A form in a sheet: its heading, its fields, Save, and Delete for something that is there already.
struct PlanForm<Fields: View>: View {
    let title: String
    let id: String
    /// Why it can't be saved yet, in words.
    let problem: String?
    let onSave: () -> Void
    var onDelete: (() -> Void)? = nil
    @ViewBuilder var fields: () -> Fields
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(id)
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .buttonStyle(TextButtonStyle())
                        .accessibilityIdentifier("form.cancel")
                }
                fields()
                if let onDelete {
                    Button("Delete", role: .destructive, action: onDelete)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(Tokens.warningText(scheme))
                        .buttonStyle(TextButtonStyle())
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("form.delete")
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
        }
        .scrollDismissesKeyboard(.interactively)
        // Always in reach, above the keyboard too.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Tokens.Space.s2) {
                // Nothing typed yet needs no telling off; the button says it by being quiet.
                if let problem, !problem.hasPrefix("It needs") {
                    Text(problem)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("form.problem")
                }
                Button("Save", action: onSave)
                    .buttonStyle(PillButtonStyle())
                    .disabled(problem != nil)
                    .accessibilityIdentifier("form.save")
            }
            .padding(Tokens.Space.s4)
            .background(palette.paper)
        }
        .background(palette.paper.ignoresSafeArea())
    }
}

/// A line of text in a form.
struct FormText: View {
    let prompt: String
    @Binding var text: String
    let id: String
    /// Notes grow downwards.
    var isLong = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Group {
            if isSnapshot {
                Text(text.isEmpty ? prompt : text)
                    .foregroundStyle(text.isEmpty ? palette.muted : palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField(prompt, text: $text, axis: isLong ? .vertical : .horizontal)
                    .lineLimit(isLong ? 1...6 : 1...1)
                    .foregroundStyle(palette.ink)
                    .submitLabel(isLong ? .return : .done)
                    .accessibilityIdentifier(id)
                    .onChange(of: text) { _, typed in
                        let kept = isLong ? String(typed.prefix(4000)) : SmallTaskRules.limited(typed)
                        if kept != typed { text = kept }
                    }
            }
        }
        .scaledFont(Tokens.Text.md)
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
        .frame(minHeight: Tokens.Size.control)
        .card(fill: palette.paper3)
    }
}

/// A heading over one field of a form.
struct FormPart<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(title)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(Tokens.Palette.for(scheme).muted)
                .padding(.horizontal, Tokens.Space.s1)
            content()
        }
    }
}

/// One line of a form's card: what it is on the left, its control on the right.
struct FormRow<Control: View>: View {
    let title: String
    @ViewBuilder var control: () -> Control
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Tokens.Space.s3) {
            Text(title)
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(Tokens.Palette.for(scheme).ink)
                .accessibilityHidden(true)
            Spacer(minLength: Tokens.Space.s2)
            control()
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s2)
        .frame(minHeight: Tokens.Size.control)
    }
}

/// A day, picked on the system's calendar.
struct DayField: View {
    let title: String
    @Binding var day: String
    let id: String
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        FormRow(title: title) {
            if isSnapshot {
                Text(PlannerWords.day(day))
            } else {
                DatePicker(title, selection: Binding(
                    get: { DayKey.date(day: day, hour: 12, minute: 0) ?? AppClock.now() },
                    set: { day = DayKey.key(for: $0) }), displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.timeZone, DayKey.timeZone)
                    .environment(\.locale, Locale(identifier: "en_GB"))
                    .accessibilityIdentifier(id)
            }
        }
    }
}

/// A clock time, "HH:MM".
struct TimeField: View {
    let title: String
    @Binding var time: String
    let id: String
    @Environment(\.isSnapshot) private var isSnapshot

    /// Any day will do; one with no change of the clocks.
    private static let day = "2027-01-15"

    var body: some View {
        FormRow(title: title) {
            if isSnapshot {
                Text(time)
            } else {
                DatePicker(title, selection: Binding(
                    get: {
                        let minutes = ClockText.minutes(time) ?? 540
                        return DayKey.date(day: TimeField.day, hour: minutes / 60, minute: minutes % 60) ?? AppClock.now()
                    },
                    set: { time = TimelineLayout.clock($0) }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .environment(\.timeZone, DayKey.timeZone)
                    .environment(\.locale, Locale(identifier: "en_GB"))
                    .accessibilityIdentifier(id)
            }
        }
    }
}

/// A switch in a form.
struct FormSwitch: View {
    let title: String
    @Binding var isOn: Bool
    let id: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        FormRow(title: title) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(Tokens.Area.free)
                .accessibilityIdentifier(id)
        }
    }
}

/// The reminders of an event or a deadline: tap to add one, tap again to take it off.
struct ReminderPicker: View {
    let timed: Bool
    @Binding var chosen: [String]
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let picked = Reminder.fitting(chosen, timed: timed)
        FormPart(title: "Remind Me") {
            WrapLayout(spacing: Tokens.Space.s2) {
                ForEach(Reminder.choices(timed: timed, chosen: picked), id: \.self) { value in
                    let on = picked.contains(value)
                    Button {
                        Haptics.play(.drop)
                        withAnimation(Motion.press(reduceMotion)) {
                            if on { chosen.removeAll { $0 == value } } else { chosen = picked + [value] }
                        }
                    } label: {
                        Text(Reminder.title(value))
                            .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                            .foregroundStyle(on ? palette.buttonInk : palette.ink)
                            .padding(.horizontal, Tokens.Space.s3)
                            .frame(minHeight: Tokens.Size.target)
                            .background(Capsule().fill(on ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!on && picked.count >= Reminder.most)
                    .opacity(!on && picked.count >= Reminder.most ? Tokens.Alpha.disabled : 1)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("remind.\(value)")
                }
            }
        }
    }
}

/// Chips in rows, as many on each as fit.
struct WrapLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for (view, spot) in zip(subviews, rows.spots) {
            view.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), anchor: .topLeading,
                       proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (spots: [CGPoint], width: CGFloat, height: CGFloat) {
        var spots: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            spots.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return (spots, widest, y + row)
    }
}
