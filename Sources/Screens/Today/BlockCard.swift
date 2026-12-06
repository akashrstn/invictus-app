import SwiftUI

extension BlockArea {
    /// The block's fill: its area colour, or the neutral paper for fixed blocks and meals.
    func fill(_ palette: Tokens.Palette) -> Color {
        switch self {
        case .education: return Tokens.Area.education
        case .faith: return Tokens.Area.faith
        case .interests: return Tokens.Area.interests
        case .free: return Tokens.Area.free
        case .neutral: return palette.neutral
        }
    }

    /// Text on the fill.
    func ink(_ palette: Tokens.Palette) -> Color {
        switch self {
        case .education: return Tokens.Area.onEducation
        case .faith: return Tokens.Area.onFaith
        case .interests: return Tokens.Area.onInterests
        case .free: return Tokens.Area.onFree
        case .neutral: return palette.ink
        }
    }
}

/// What the buttons on an opened block do. Each closure is given the block's id.
struct BlockCardActions {
    var start: (String) -> Void = { _ in }
    var done: (String) -> Void = { _ in }
    var undo: (String) -> Void = { _ in }
    var notNeeded: (String) -> Void = { _ in }
    var replan: () -> Void = {}
    var openTimer: (String) -> Void = { _ in }
    /// A block with steps (a routine, a task, a meal's recipe, a study card) opens to them.
    var openRoutine: (String) -> Void = { _ in }
}

/// One block in the agenda: a rounded card that hugs its content. The block that is on or next,
/// and any opened block, is filled with its full area colour; the rest sit on the card paper
/// with a chip in the area colour. The chip carries the module code (or what kind of block it
/// is) and the length sits opposite it; the whole title wraps, never cut. Tapping opens it in
/// place. The current block shows the time left and Open timer;
/// any other opened block shows Start; both also offer Done, Not needed and Replan from now.
struct BlockCard: View {
    enum Role {
        case plain, firstOpen, current
    }

    let block: Block
    let height: CGFloat
    let role: Role
    let expanded: Bool
    let now: Date
    /// Start is the screen's primary button only when no block is current.
    var startIsPrimary = true
    /// The block has steps to tick (RoutinesPayload.hasSteps): it shows Steps.
    var hasSteps = false
    var actions = BlockCardActions()
    var onToggle: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    /// Full area colour: the block that is on or next, and any opened block still to do.
    private var isSolid: Bool { !block.isFinished && (expanded || role != .plain) }
    /// Text on the card: the area's ink on a full fill, else the page ink.
    private var ink: Color { isSolid ? block.area.ink(palette) : palette.ink }
    /// Smaller text: on a fill it takes the fill's own ink (never grey); on paper, muted.
    private var subInk: Color { isSolid ? block.area.ink(palette) : palette.muted }
    private var fill: Color { isSolid ? block.area.fill(palette) : palette.paper3 }
    /// The chip: the area colour on paper; on a fill, the fill's ink with the area colour as text.
    private var chipFill: Color {
        if block.isFinished { return palette.neutral }
        return isSolid ? block.area.ink(palette) : block.area.fill(palette)
    }
    private var chipInk: Color {
        if block.isFinished { return palette.ink }
        return isSolid ? block.area.fill(palette) : block.area.ink(palette)
    }

    /// The chip's word: the module code, else what kind of block it is.
    private var chipText: String {
        if let code = TimelineLayout.splitModuleCode(block.title).code { return code }
        switch block.linkType {
        case "recipe": return "Meal"
        case "routine": return "Routine"
        case "split": return "Gym"
        default: break
        }
        switch block.kind {
        case "study": return "Study"
        case "health": return "Health"
        case "free": return "Free"
        case "fixed": return "Fixed"
        default: return "Life"
        }
    }

    private var titleWords: String { TimelineLayout.splitModuleCode(block.title).rest }
    private var isDone: Bool { block.state == Block.stateDone }
    private var undoTitle: String { isDone ? "Not done" : "Needed after all" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                header
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, minHeight: expanded ? Tokens.Size.target : height, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("block.\(block.id)")
            .accessibilityLabel(block.title)
            .accessibilityValue(BlockCard.stateText(block.state))
            .accessibilityHint(timeText.map { "\($0). " } ?? "")

            if expanded {
                details
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.bottom, Tokens.Space.s4)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        // A finished block fades its fill, not its text, so the title still reads (7:1 or more).
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(fill))
        .opacity(block.isFinished ? 0.75 : 1)
        .animation(Motion.state(reduceMotion), value: expanded)
    }

    /// "08:00 to 09:30", read by VoiceOver with the block.
    private var timeText: String? {
        guard let start = block.start, let end = block.end else { return nil }
        return "\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))" + (expanded ? ", tap to close" : ", tap to open")
    }

    /// "done", "not needed", "started" or "planned": what VoiceOver and the UI tests read.
    static func stateText(_ state: String) -> String {
        switch state {
        case Block.stateDone: return "done"
        case Block.stateNotNeeded: return "not needed"
        case Block.stateStarted: return "started"
        default: return "planned"
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            HStack(alignment: .center, spacing: Tokens.Space.s2) {
                Text(chipText)
                    .scaledFont(Tokens.Text.xs, weight: .bold, relativeTo: .caption)
                    .tracking(0.4)
                    .foregroundStyle(chipInk)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(chipFill))
                Spacer(minLength: 0)
                if role == .current, let item = item {
                    Text("\(TimelineLayout.minutesLeft(item, now: now)) min left")
                        .scaledFont(Tokens.Text.sm, weight: .semibold, digits: true)
                        .foregroundStyle(ink)
                } else if block.start != nil {
                    Text(TimelineLayout.durationText(minutes: block.minutes))
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(subInk)
                        .accessibilityHidden(true)
                }
            }
            Text(titleWords)
                .strikethrough(isDone)
                .scaledFont(18, weight: .semibold)
                .foregroundStyle(ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            // Closed, only the block on or next shows its first step; opened blocks show it below.
            if !expanded, role != .plain, let step = block.firstStep, !step.isEmpty {
                Text(step)
                    .scaledFont(15, relativeTo: .subheadline)
                    .foregroundStyle(subInk)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var item: TimelineLayout.Item? {
        guard let start = block.start, let end = block.end else { return nil }
        return TimelineLayout.Item(id: block.id, start: start, end: end, finished: block.isFinished)
    }

    @ViewBuilder
    private var details: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            if role == .current, let item = item {
                Text("\(TimelineLayout.minutesLeft(item, now: now)) min left, until \(TimelineLayout.clock(item.end))")
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .accessibilityIdentifier("block.\(block.id).left")
            }
            if let step = block.firstStep, !step.isEmpty {
                Text(step)
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if hasSteps || block.linkType == "routine" {
                Button("Steps") { actions.openRoutine(block.id) }
                    .buttonStyle(OnFillButtonStyle(area: block.isFinished ? .neutral : block.area, primary: false))
                    .accessibilityIdentifier("block.\(block.id).steps")
                    .accessibilityLabel("Steps: \(block.title)")
            }
            buttons
        }
    }

    /// Current: Open timer and Done, then Not needed and Replan. Another open block: Start and
    /// Done, then Not needed and Replan. A finished block: the way back. Two per row with labels
    /// that never shrink; one per row at the largest text sizes. Pills use the card's own ink.
    @ViewBuilder
    private var buttons: some View {
        let area = block.isFinished ? BlockArea.neutral : block.area
        if block.isFinished {
            Button(undoTitle) { actions.undo(block.id) }
                .buttonStyle(OnFillButtonStyle(area: .neutral, primary: false))
                .accessibilityIdentifier("block.\(block.id).undo")
                .accessibilityLabel("\(undoTitle): \(block.title)")
        } else {
            let stacked = typeSize.isAccessibilitySize
            let row = stacked ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
            VStack(spacing: Tokens.Space.s2) {
                row {
                    if role == .current {
                        Button(block.state == Block.stateStarted ? "Open timer" : "Start") { actions.openTimer(block.id) }
                            .buttonStyle(OnFillButtonStyle(area: area, primary: true))
                            .accessibilityIdentifier("block.\(block.id).timer")
                    } else {
                        Button("Start") { actions.start(block.id) }
                            .buttonStyle(OnFillButtonStyle(area: area, primary: startIsPrimary))
                            .accessibilityIdentifier("block.\(block.id).start")
                    }
                    // N12: a meal block's Done reads "Ate it" (it also marks the meal plan).
                    let doneTitle = block.linkType == "recipe" ? "Ate it" : "Done"
                    Button(doneTitle) { actions.done(block.id) }
                        .buttonStyle(OnFillButtonStyle(area: area, primary: false))
                        .accessibilityIdentifier("block.\(block.id).done")
                        .accessibilityLabel("\(doneTitle): \(block.title)")
                }
                row {
                    Button("Not needed") { actions.notNeeded(block.id) }
                        .buttonStyle(OnFillButtonStyle(area: area, primary: false))
                        .accessibilityIdentifier("block.\(block.id).notneeded")
                        .accessibilityLabel("Not needed: \(block.title)")
                    Button("Replan") { actions.replan() }
                        .buttonStyle(OnFillButtonStyle(area: area, primary: false))
                        .accessibilityIdentifier("block.\(block.id).replan")
                        .accessibilityHint("Choose Now, Later or Keep for each missed block")
                }
            }
        }
    }
}
