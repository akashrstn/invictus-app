import SwiftUI

/// The review inbox on the night screen (N6 task 7, N8 task 4; design pick 10C, needs you first).
/// What the server could not place comes first, each with its choices; what was sorted on its own
/// in the last day follows, quieter, with Undo. A choice is an action: the item leaves the list
/// at once (SyncEngine.toSort), and comes back only if the server turned the choice down (then the
/// one-line notice says why).
struct ReviewInboxSection: View {
    let needs: [ReviewEntry]
    let done: [SortedCapture]
    /// Inside Plan tomorrow, which names the section on its fold and shows the Undo line at its foot.
    var inPlan = false

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    @State private var choosing: ReviewEntry?
    @State private var areaFor: ReviewEntry?
    @State private var editing: ReviewEntry?
    @State private var editTitle = ""
    @State private var eventFor: ReviewEntry?
    /// The one whose Bin cannot be taken back, asked about first.
    @State private var binning: ReviewEntry?
    /// Something was filed from here, so the Undo line shows here: the app's own is behind this sheet.
    @State private var hasFiled = false

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            if !inPlan {
                Text("Ideas to sort")
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(palette.muted)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("night.review.inbox")
                if hasFiled, let toast = model.undo.toast {
                    ToastLine(text: toast.line, id: "review.toast", actionTitle: toast.canUndo ? "Undo" : nil, action: {
                        Haptics.play(.undo)
                        model.undo.undo()
                    })
                    .id(toast.id)
                }
            }
            Text(needs.isEmpty ? "Nothing needs you" : "Needs you (\(needs.count))")
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("night.review.needs")
            ForEach(needs) { item in
                card(item)
            }
            if !done.isEmpty {
                Text("Sorted on its own (\(done.count))")
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(palette.muted)
                    .padding(.top, Tokens.Space.s2)
                ForEach(done) { capture in
                    sortedRow(capture)
                }
            }
        }
        .confirmationDialog("File it as", isPresented: isPresented($choosing), titleVisibility: .visible,
                            presenting: choosing) { item in
            captureChoices(item)
        }
        .confirmationDialog("Which area?", isPresented: isPresented($areaFor), titleVisibility: .visible,
                            presenting: areaFor) { item in
            ForEach(SmallTaskRules.areas, id: \.self) { area in
                Button(area) { chooseTask(item, area: area) }
            }
        }
        .confirmationDialog("Bin this? It can't be undone.", isPresented: isPresented($binning), titleVisibility: .visible,
                            presenting: binning) { item in
            Button("Bin it", role: .destructive) { bin(item) }
            Button("Keep it", role: .cancel) {}
        }
        .alert("Change the name", isPresented: isPresented($editing), presenting: editing) { item in
            TextField("Title", text: $editTitle)
            Button("Approve") { approveEdited(item) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Everything else stays the same.")
        }
        .sheet(item: $eventFor) { item in
            ReviewEventSheet(item: item) { title, date, start in
                eventFor = nil
                // The capture's own end time goes with its own day and start, untouched.
                let end = item.event.flatMap { $0.date == date && $0.start == start ? $0.end : nil }
                settle(item, .reviewCapture(item.captureId ?? "", choice: "event", title: title, date: date, start: start,
                                            end: end))
            } onCancel: {
                eventFor = nil
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Needs you

    private func card(_ item: ReviewEntry) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack(alignment: .top, spacing: Tokens.Space.s3) {
                Image(systemName: symbol(item))
                    .scaledFont(18)
                    .foregroundStyle(palette.ink)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.line)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                    if let first = item.first, !first.isEmpty {
                        Text("First step: " + first)
                            .scaledFont(Tokens.Text.sm)
                            .foregroundStyle(palette.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("night.review.item.\(item.id)")
            if let summary = item.summary, !summary.isEmpty {
                SummaryPreview(itemId: item.id, summary: summary)
            }
            buttons(item)
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
            .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
    }

    @ViewBuilder
    private func buttons(_ item: ReviewEntry) -> some View {
        HStack(spacing: Tokens.Space.s2) {
            switch item.kind {
            case ReviewEntry.kindDraft:
                choiceButton("Approve", id: "\(item.id).approve", primary: true) {
                    settle(item, .approveDraft(item.id, choice: "approve"))
                }
                choiceButton("Edit", id: "\(item.id).edit") {
                    editTitle = item.title
                    editing = item
                }
                choiceButton("Bin", id: "\(item.id).bin") { binning = item }
            case ReviewEntry.kindCapture:
                let suggested = ReviewChoiceRule.suggested(item)
                if let suggested {
                    choiceButton(ReviewChoiceRule.label(suggested, summarised: item.summary != nil),
                                 id: "\(item.id).suggested", primary: true) {
                        choose(item, suggested)
                    }
                }
                choiceButton("Choose", id: "\(item.id).choose") { choosing = item }
                // One Bin, not two, when Bin is the suggestion.
                if suggested != "bin" {
                    choiceButton("Bin", id: "\(item.id).bin") { choose(item, "bin") }
                }
            default:
                choiceButton("Make it a task", id: "\(item.id).task", primary: true) { areaFor = item }
                choiceButton("Bin", id: "\(item.id).bin") { binning = item }
            }
        }
    }

    @ViewBuilder
    private func captureChoices(_ item: ReviewEntry) -> some View {
        ForEach(item.choices.filter { $0 != "bin" }, id: \.self) { choice in
            Button(ReviewChoiceRule.label(choice, summarised: item.summary != nil)) { choose(item, choice) }
        }
        Button("Bin", role: .destructive) { choose(item, "bin") }
        Button("Later", role: .cancel) {}
    }

    private func choose(_ item: ReviewEntry, _ choice: String) {
        guard let captureId = item.captureId else { return }
        switch choice {
        case "task": areaFor = item
        case "event": eventFor = item
        default: settle(item, .reviewCapture(captureId, choice: choice))
        }
    }

    private func chooseTask(_ item: ReviewEntry, area: String) {
        if item.kind == ReviewEntry.kindCapture, let captureId = item.captureId {
            settle(item, .reviewCapture(captureId, choice: "task", area: area))
        } else {
            settle(item, .resolveReview(item.id, choice: "task", area: area))
        }
    }

    private func approveEdited(_ item: ReviewEntry) {
        let title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        settle(item, .approveDraft(item.id, choice: title == item.title ? "approve" : "edit",
                                   title: title == item.title ? nil : title))
    }

    /// A draft or a carried to-do: the server cannot bring one back.
    private func bin(_ item: ReviewEntry) {
        settle(item, item.kind == ReviewEntry.kindDraft ? .approveDraft(item.id, choice: "bin") : .resolveReview(item.id, choice: "bin"))
    }

    /// A capture can be taken back whatever he chose: it waits here again.
    private func settle(_ item: ReviewEntry, _ draft: ActionDraft) {
        guard let engine = model.engine else { return }
        engine.perform(draft)
        guard item.kind == ReviewEntry.kindCapture, let captureId = item.captureId,
              let choice = draft.data["choice"] as? String else { return }
        hasFiled = true
        model.undo.show(ReviewChoiceRule.doneLine(choice, title: item.title), about: item.title) {
            engine.perform(.undoCapture(captureId))
        }
    }

    // MARK: - Sorted on its own

    private func sortedRow(_ capture: SortedCapture) -> some View {
        HStack(spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(capture.title)
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                Text(capture.line)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button {
                model.engine?.perform(.undoCapture(capture.id))
            } label: {
                Text("Undo")
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("night.review.sorted.\(capture.id).undo")
        }
        .opacity(0.85)
        .accessibilityIdentifier("night.review.sorted.\(capture.id)")
    }

    // MARK: - Pieces

    private func choiceButton(_ title: String, id: String, primary: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(primary ? palette.buttonInk : palette.ink)
                .padding(.horizontal, Tokens.Space.s3)
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                .background(Capsule().fill(primary ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("night.review.\(id)")
    }

    private func symbol(_ item: ReviewEntry) -> String {
        switch item.kind {
        case ReviewEntry.kindDraft: return "square.stack"
        case ReviewEntry.kindCapture: return item.summary == nil ? "tray" : "doc.text"
        case "quiet_application": return "envelope"
        default: return "checkmark.circle"
        }
    }

    private func isPresented(_ binding: Binding<ReviewEntry?>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } })
    }
}

/// Which button a review item leads with, and what the choices are called. A summary's line says
/// where it would go in the vault's words ("Sources", "Fleeting"), so its buttons use the same
/// words (testers, 5 Dec: the suggestion had no matching button).
enum ReviewChoiceRule {
    /// The choice the item's suggestion stands for, if it is one of its choices. The summariser's
    /// "source" is filed by the "quote" choice (a note in Sources).
    static func suggested(_ item: ReviewEntry) -> String? {
        guard let suggestion = item.suggestion, suggestion != "review" else { return nil }
        let choice = suggestion == "source" ? "quote" : suggestion
        return item.choices.contains(choice) ? choice : nil
    }

    static func label(_ choice: String, summarised: Bool) -> String {
        switch choice {
        case "event": return "Event"
        case "task": return "To-do"
        case "thought": return summarised ? "Fleeting" : "Thought"
        case "quote": return summarised ? "Sources" : "Quote"
        case "summary": return "Summarise"
        case "keep": return "Keep"
        case "bin": return "Bin"
        default: return choice.capitalized
        }
    }

    /// "Binned: Ring the dentist". What happened comes first: a long title is cut at its end.
    static func doneLine(_ choice: String, title: String) -> String {
        let what: String
        switch choice {
        case "bin": what = "Binned"
        case "keep": what = "Kept"
        default: what = SortedCapture.line(for: choice)
        }
        return title.isEmpty ? what : what + ": " + title
    }
}

/// "Event" from the review inbox: a title, a date and a start time, filled from the capture where
/// the server could read them.
struct ReviewEventSheet: View {
    let item: ReviewEntry
    let onSave: (_ title: String, _ date: String, _ start: String) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var when: Date
    @Environment(\.colorScheme) private var scheme

    init(item: ReviewEntry, onSave: @escaping (String, String, String) -> Void, onCancel: @escaping () -> Void) {
        self.item = item
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: item.summaryTitle ?? item.title)
        _when = State(initialValue: ReviewEventSheet.firstMoment(item, now: AppClock.now()))
    }

    /// Where the date picker opens: the day and time the capture names, else tomorrow at 09:00
    /// (testers, 5 Dec: it opened on 09:00 although the summary said "Wed 16 Dec, 13:00").
    static func firstMoment(_ item: ReviewEntry, now: Date) -> Date {
        if let named = item.event?.startDate { return named }
        let base = DayKey.calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return DayKey.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) ?? base
    }

    /// The day and time as they are sent: the London date and clock, wherever the phone is.
    static func parts(of moment: Date) -> (date: String, start: String) {
        let parts = DayKey.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: moment)
        return (String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0),
                String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0))
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Add to Events")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityIdentifier("review.event")
            TextField("Title", text: $title)
                .scaledFont(Tokens.Text.md)
                .padding(.horizontal, Tokens.Space.s3)
                .frame(minHeight: Tokens.Size.control)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).fill(palette.paper3))
                .accessibilityIdentifier("review.event.title")
            DatePicker("Starts", selection: $when, displayedComponents: [.date, .hourAndMinute])
                .environment(\.timeZone, DayKey.timeZone)
                .scaledFont(Tokens.Text.md)
                .accessibilityIdentifier("review.event.when")
            HStack(spacing: Tokens.Space.s2) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("review.event.cancel")
                Button("Add") {
                    let picked = ReviewEventSheet.parts(of: when)
                    let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(clean.isEmpty ? item.title : clean, picked.date, picked.start)
                }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("review.event.add")
            }
            Spacer(minLength: 0)
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .background(palette.paper.ignoresSafeArea())
    }
}
