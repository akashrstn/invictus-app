import SwiftUI
import SwiftData

/// The night screen's four steps, one open at a time (design pick 7C).
enum NightStep: Int, CaseIterable, Identifiable {
    case review, chunks, extras, inbox

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .review: return "Today in review"
        case .chunks: return "Next chunks"
        case .extras: return "Meals, gym and wishes"
        case .inbox: return "Review and send"
        }
    }

    var key: String {
        switch self {
        case .review: return "review"
        case .chunks: return "chunks"
        case .extras: return "extras"
        case .inbox: return "inbox"
        }
    }
}

/// Planning tomorrow, at night. Reads the `night` object of the last sync (cached in SyncState)
/// and the picks for its day, and sends picks as actions:
/// 1. today in review: done, not needed, carried;
/// 2. the next chunk of each board as blocks: picked ones in their area colour with a tick,
///    the rest neutral with a length chip; tapping one opens the place-a-chunk sheet;
/// 3. meals from the recipe names, the gym split for tomorrow, typed wishes;
/// 4. the review inbox and "Send to Claude".
/// An accepted plan for the day shows "Tomorrow is planned"; a refused one shows its reasons.
/// The lock gate shows it as `NightView()`; Today opens it with a close button.
struct NightView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @Query private var syncStates: [SyncState]
    @Query private var picks: [Pick]
    @Query private var blocks: [Block]

    @State private var open: NightStep
    @State private var placing: NightChunk?
    @State private var wish: String
    @State private var toast: String?
    @State private var toastToken = 0

    private let onClose: (() -> Void)?

    init(step: NightStep = .review, wish: String = "", onClose: (() -> Void)? = nil) {
        _open = State(initialValue: step)
        _wish = State(initialValue: wish)
        self.onClose = onClose
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    private var night: NightPayload { NightPayload.fromCache(syncStates.first?.nightJSON) }

    /// The day being planned: the server's, or tomorrow when it has sent none.
    private var day: String {
        let night = self.night
        return night.hasDay ? night.day : DayKey.key(DayKey.key(for: Date()), addingDays: 1)
    }

    private var dayPicks: [Pick] {
        let day = self.day
        return picks.filter { $0.day == day && $0.isActive }.sorted { $0.id < $1.id }
    }

    var body: some View {
        let night = self.night
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                header
                if night.plan.isAccepted && night.day == day {
                    PlannedCard(onClose: onClose)
                } else {
                    if night.plan.isRefused {
                        RefusedCard(reasons: night.plan.reasons)
                    }
                    ForEach(NightStep.allCases) { step in
                        stepCard(step, night: night)
                    }
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s3)
            .padding(.bottom, 120)
        }
        .background(palette.paper.ignoresSafeArea())
        // Paper over the status bar, so the page does not scroll under the clock (testers, 5 Dec).
        .overlay(alignment: .top) {
            palette.paper.ignoresSafeArea(edges: .top).frame(height: 0)
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastLine(text: toast, id: "night.toast")
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.bottom, Tokens.Space.s6)
                    .transition(.opacity)
            }
        }
        .sheet(item: $placing) { chunk in
            PlaceChunkSheet(chunk: chunk, day: day,
                            busy: NightSlots.busy(day: day, blocks: blocks, picks: dayPicks, chunks: night.chunks,
                                                 events: night.events),
                            onPlace: { slot in
                                place(chunk, slot: slot)
                                placing = nil
                            },
                            onCancel: { placing = nil })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Plan tomorrow")
                    .scaledDisplay(Tokens.Text.xxxl, digits: false)
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("screen.night")
                Text(TodayView.title(dayKey: day))
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("night.day")
            }
            Spacer(minLength: 0)
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .scaledFont(18, weight: .bold)
                        .foregroundStyle(palette.ink)
                        .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("night.close")
            }
        }
    }

    // MARK: - Steps

    private func stepCard(_ step: NightStep, night: NightPayload) -> some View {
        let isOpen = open == step
        return VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Button {
                withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
                    open = step
                }
            } label: {
                HStack(spacing: Tokens.Space.s3) {
                    Text("\(step.rawValue + 1)")
                        .scaledFont(Tokens.Text.sm, weight: .bold, digits: true)
                        .foregroundStyle(isOpen ? palette.buttonInk : palette.ink)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(isOpen ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .scaledDisplay(Tokens.Text.lg, weight: .bold, digits: false)
                            .foregroundStyle(palette.ink)
                        if !isOpen {
                            Text(summary(step, night: night))
                                .scaledFont(Tokens.Text.sm)
                                .foregroundStyle(palette.muted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .scaledFont(14, weight: .semibold)
                        .foregroundStyle(palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("night.step.\(step.key)")
            .accessibilityValue(isOpen ? "open" : "closed")

            if isOpen {
                switch step {
                case .review: reviewStep(night.review)
                case .chunks: chunksStep(night.chunks)
                case .extras: extrasStep(night)
                case .inbox: inboxStep(night)
                }
                if step != .inbox, let next = NightStep(rawValue: step.rawValue + 1) {
                    Button("Next") {
                        withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
                            open = next
                        }
                    }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("night.next.\(step.key)")
                }
            }
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
            .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
    }

    private func summary(_ step: NightStep, night: NightPayload) -> String {
        switch step {
        case .review:
            return "\(night.review.done.count) done, \(night.review.notNeeded.count) not needed, \(night.review.carried.count) carried"
        case .chunks:
            let count = dayPicks.filter { $0.type == Pick.typeChunk }.count
            return count == 1 ? "1 chunk picked" : "\(count) chunks picked"
        case .extras:
            let meals = dayPicks.filter { $0.type == Pick.typeMeal }.count
            let gym = dayPicks.contains { $0.type == Pick.typeGym } ? "gym picked" : "no gym"
            let wishes = dayPicks.filter { $0.type == Pick.typeWish }.count
            return "\(meals) \(meals == 1 ? "meal" : "meals"), \(gym), \(wishes) \(wishes == 1 ? "wish" : "wishes")"
        case .inbox:
            let picks = dayPicks.count == 1 ? "1 pick" : "\(dayPicks.count) picks"
            let waiting = night.reviewItems.count
            return waiting == 0 ? picks : "\(waiting) to review, " + picks
        }
    }

    // MARK: 1. Review

    private func reviewStep(_ review: NightReview) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            reviewGroup("Done", items: review.done, id: "done", symbol: "checkmark.circle.fill")
            reviewGroup("Not needed", items: review.notNeeded, id: "notneeded", symbol: "minus.circle")
            reviewGroup("Carried to tomorrow", items: review.carried, id: "carried", symbol: "arrow.turn.down.right")
        }
    }

    private func reviewGroup(_ title: String, items: [NightItem], id: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            Text(title)
                .scaledFont(Tokens.Text.sm, weight: .bold)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("night.review.\(id)")
            if items.isEmpty {
                Text("Nothing")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
            }
            ForEach(items) { item in
                HStack(spacing: Tokens.Space.s2) {
                    Image(systemName: symbol)
                        .foregroundStyle(palette.ink)
                        .accessibilityHidden(true)
                    Text(item.title)
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.ink)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 28)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("night.review.\(id).\(item.id)")
            }
        }
    }

    // MARK: 2. Chunks

    private func chunksStep(_ chunks: [NightChunk]) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            if chunks.isEmpty {
                Text("No chunks to do on any board")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
            }
            ForEach(chunks) { chunk in
                let pick = chunkPick(chunk)
                NightChunkBlock(chunk: chunk, pick: pick) {
                    if let pick {
                        model.engine?.perform(.removePick(pick.id))
                    } else {
                        placing = chunk
                    }
                }
            }
            Text("Tap a chunk to place it in tomorrow; tap a picked one to take it off.")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
        }
    }

    private func chunkPick(_ chunk: NightChunk) -> Pick? {
        dayPicks.first { $0.type == Pick.typeChunk && $0.ref == chunk.id }
    }

    private func place(_ chunk: NightChunk, slot: Int?) {
        let draft = ActionDraft.addPick(id: UUID().uuidString.lowercased(), day: day, type: Pick.typeChunk,
                                        ref: chunk.id, slotStart: slot.map { NightSlots.clock($0) },
                                        slotMin: slot == nil ? nil : chunk.min)
        model.engine?.perform(draft)
    }

    // MARK: 3. Meals, gym, wishes

    private func extrasStep(_ night: NightPayload) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                sectionLabel("Meals", id: "night.meals")
                // N12: with a meal plan for the day, its meals and Swap; else the recipe picks.
                if !model.meals.meals(on: night.day).isEmpty {
                    MealPlanSection(day: night.day, meals: model.meals)
                } else {
                if night.meals.isEmpty { emptyLine("No recipes") }
                ForEach(night.meals, id: \.self) { meal in
                    let pick = dayPicks.first { $0.type == Pick.typeMeal && $0.ref == meal }
                    choiceRow(meal, picked: pick != nil, round: false, id: "night.meal.\(meal)") {
                        if let pick {
                            model.engine?.perform(.removePick(pick.id))
                        } else {
                            add(type: Pick.typeMeal, ref: meal)
                        }
                    }
                }
                }
            }
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                sectionLabel("Gym tomorrow", id: "night.gym")
                if night.gymSplits.isEmpty { emptyLine("No splits") }
                ForEach(night.gymSplits) { split in
                    let current = dayPicks.filter { $0.type == Pick.typeGym }
                    let picked = current.contains { $0.ref == split.id }
                    choiceRow(split.name, picked: picked, round: true, id: "night.gym.\(split.id)") {
                        // One split a day: picking another takes the old one off.
                        for old in current { model.engine?.perform(.removePick(old.id)) }
                        if !picked { add(type: Pick.typeGym, ref: split.id) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                sectionLabel("Wishes", id: "night.wishes")
                ForEach(dayPicks.filter { $0.type == Pick.typeWish }) { pick in
                    HStack(spacing: Tokens.Space.s2) {
                        Text(pick.text ?? pick.title ?? "")
                            .scaledFont(Tokens.Text.md)
                            .foregroundStyle(palette.ink)
                            .accessibilityIdentifier("night.wish.\(pick.id)")
                        Spacer(minLength: 0)
                        Button {
                            model.engine?.perform(.removePick(pick.id))
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(palette.muted)
                                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove")
                        .accessibilityIdentifier("night.wish.\(pick.id).remove")
                    }
                }
                HStack(spacing: Tokens.Space.s2) {
                    Group {
                        if isSnapshot {
                            Text(wish.isEmpty ? "Something you'd like tomorrow" : wish)
                                .foregroundStyle(wish.isEmpty ? palette.muted : palette.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            TextField("Something you'd like tomorrow", text: $wish)
                                .submitLabel(.done)
                                .onSubmit(addWish)
                                .accessibilityIdentifier("night.wish.field")
                        }
                    }
                    .scaledFont(Tokens.Text.md)
                    .padding(.horizontal, Tokens.Space.s3)
                    .frame(minHeight: Tokens.Size.control)
                    .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).fill(palette.paper3))
                    // The whole 48-point box takes the tap, not only the word (testers, 4 Dec).
                    Button(action: addWish) {
                        Text("Add")
                            .scaledFont(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .frame(minWidth: Tokens.Size.control, minHeight: Tokens.Size.control)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(trimmedWish.isEmpty)
                    .opacity(trimmedWish.isEmpty ? Tokens.Alpha.disabled : 1)
                    .accessibilityIdentifier("night.wish.add")
                }
            }
        }
    }

    private var trimmedWish: String { wish.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func addWish() {
        let text = trimmedWish
        guard !text.isEmpty else { return }
        add(type: Pick.typeWish, text: text)
        wish = ""
    }

    private func add(type: String, ref: String? = nil, text: String? = nil) {
        model.engine?.perform(.addPick(id: UUID().uuidString.lowercased(), day: day, type: type, ref: ref, text: text))
    }

    private func sectionLabel(_ text: String, id: String) -> some View {
        Text(text)
            .scaledFont(Tokens.Text.sm, weight: .bold)
            .foregroundStyle(palette.muted)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .scaledFont(Tokens.Text.md)
            .foregroundStyle(palette.muted)
    }

    private func choiceRow(_ title: String, picked: Bool, round: Bool, id: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                ZStack {
                    if round {
                        Circle().stroke(palette.ink, lineWidth: 2)
                        if picked { Circle().fill(palette.ink).padding(5) }
                    } else {
                        RoundedRectangle(cornerRadius: 6).stroke(palette.ink, lineWidth: 2)
                        if picked {
                            RoundedRectangle(cornerRadius: 6).fill(palette.ink)
                            Image(systemName: "checkmark")
                                .scaledFont(11, weight: .bold)
                                .foregroundStyle(palette.paper)
                        }
                    }
                }
                .frame(width: 22, height: 22)
                Text(title)
                    .font(.system(size: Tokens.Text.md, weight: picked ? .semibold : .regular))
                    .foregroundStyle(palette.ink)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityValue(picked ? "picked" : "not picked")
    }

    // MARK: 4. Inbox and send

    /// One line per pick, in the order a plan reads: chunks by time, meals, gym, wishes.
    private func inboxLines(_ night: NightPayload) -> [NightItem] {
        func order(_ pick: Pick) -> (Int, String) {
            switch pick.type {
            case Pick.typeChunk: return (0, pick.slotStart ?? "99:99")
            case Pick.typeMeal: return (1, pick.ref ?? "")
            case Pick.typeGym: return (2, "")
            default: return (3, pick.text ?? "")
            }
        }
        return dayPicks.sorted { order($0) < order($1) }.map { pick in
            let title: String
            switch pick.type {
            case Pick.typeChunk:
                let name = night.chunks.first { $0.id == pick.ref }?.title ?? pick.ref ?? "Chunk"
                title = pick.slotStart.map { "\(name) at \($0)" } ?? "\(name), any time"
            case Pick.typeMeal:
                title = "Meal: " + (pick.ref ?? "")
            case Pick.typeGym:
                title = "Gym: " + (night.gymSplits.first { $0.id == pick.ref }?.name ?? pick.ref ?? "")
            default:
                title = "Wish: " + (pick.text ?? pick.title ?? "")
            }
            return NightItem(id: pick.id, title: title)
        }
    }

    private func inboxStep(_ night: NightPayload) -> some View {
        let lines = inboxLines(night)
        return VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            // N6 / N8 task 4: captures, chunk drafts and tasks waiting for a decision.
            ReviewInboxSection(items: night.reviewItems, sorted: night.sorted)
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                sectionLabel("The inbox Claude will read", id: "night.inbox")
                if lines.isEmpty { emptyLine("Nothing picked yet") }
                ForEach(lines) { line in
                    HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                        Text("·")
                            .foregroundStyle(palette.muted)
                        Text(line.title)
                            .scaledFont(Tokens.Text.md)
                            .foregroundStyle(palette.ink)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("night.inbox.\(line.id)")
                }
                Text(ClaudeHandoff.inboxPath(day: day)
                     + (night.plan.inboxVersion > 0 ? ", version \(night.plan.inboxVersion)" : ""))
                    .font(.system(size: Tokens.Text.xs).monospaced())
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("night.inbox.path")
            }
            Button("Send to Claude", action: send)
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("night.send")
        }
    }

    private func send() {
        let day = self.day
        model.engine?.perform(.sendInbox(day: day))
        ClaudeHandoff.send(day: day) { opened in
            show(ClaudeHandoff.toastText(opened: opened))
        }
    }

    private func show(_ text: String) {
        toastToken += 1
        let token = toastToken
        withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
            toast = text
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if toastToken == token {
                withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
                    toast = nil
                }
            }
        }
    }
}

// MARK: - Pieces

/// A chunk as a block. Picked: its area colour with a tick (and its slot). Not picked: neutral,
/// with a length chip. 45 minutes or longer shows the first step.
struct NightChunkBlock: View {
    let chunk: NightChunk
    let pick: Pick?
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let picked = pick != nil
        let fill = picked ? chunk.area.fill(palette) : palette.neutral
        let ink = picked ? chunk.area.ink(palette) : palette.ink
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                    if picked {
                        Image(systemName: "checkmark.circle.fill")
                            .accessibilityHidden(true)
                    }
                    Text(chunk.title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let slot = pick?.slotStart {
                        Text(slot)
                            .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                    } else if !picked {
                        Text("\(chunk.min) min")
                            .scaledFont(Tokens.Text.xs, weight: .bold, digits: true)
                            .padding(.horizontal, Tokens.Space.s2)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(palette.paper2))
                    }
                }
                if TimelineLayout.showsStep(minutes: chunk.min), !chunk.first.isEmpty {
                    Text(chunk.first)
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .lineLimit(1)
                        .opacity(0.85)
                }
                Text(chunk.board)
                    .scaledFont(Tokens.Text.xs, weight: .medium)
                    .opacity(0.7)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, Tokens.Space.s3)
            .padding(.vertical, Tokens.Space.s2 + 3)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chunk.title)
        .accessibilityValue(picked ? "picked" : "not picked")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("night.chunk.\(chunk.id)")
    }
}

/// An accepted plan: the night screen lifts.
struct PlannedCard: View {
    var onClose: (() -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Image(systemName: "moon.stars.fill")
                .scaledFont(28)
                .foregroundStyle(palette.ink)
                .accessibilityHidden(true)
            Text("Tomorrow is planned")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityIdentifier("night.planned")
            Text("Claude's plan was accepted. It shows on Today in the morning.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
            if let onClose {
                Button("Done", action: onClose)
                    .buttonStyle(PillButtonStyle())
                    .accessibilityIdentifier("night.planned.done")
            }
        }
        .padding(Tokens.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(palette.paper2))
    }
}

/// A refused plan: the reasons, outlined in the warning colour (never filled).
struct RefusedCard: View {
    let reasons: [String]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            WarningChip(text: "The plan came back refused")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("night.refused")
            ForEach(Array(reasons.enumerated()), id: \.offset) { item in
                Text(item.element)
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("night.refused.\(item.offset)")
            }
            Text("Change the picks if needed and send again.")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
        }
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
            .stroke(Tokens.warning, lineWidth: 1.5))
    }
}

/// A short line over the bottom of the screen.
struct ToastLine: View {
    let text: String
    var id = "toast"
    var actionTitle: String? = nil
    var action: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s3) {
            Text(text)
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.buttonInk)
                .accessibilityIdentifier(id)
            Spacer(minLength: 0)
            if let actionTitle {
                Button(actionTitle, action: action)
                    .scaledFont(Tokens.Text.md, weight: .bold)
                    .foregroundStyle(palette.buttonInk)
                    .frame(minHeight: Tokens.Size.target)
                    .accessibilityIdentifier(id + ".action")
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.control)
        .background(Capsule().fill(palette.button))
        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
    }
}
