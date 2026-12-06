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

/// One block on the timeline: an area-coloured rounded rectangle, at least as tall as its slot.
/// Collapsed it shows one title line (and the first step when 45 minutes or longer); tapping
/// the title opens it in place. The current block shows the time left and Open timer;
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
    /// Text on the card: the area's ink, or the page ink once the fill has faded (finished).
    private var ink: Color { block.isFinished ? palette.ink : block.area.ink(palette) }
    private var isDone: Bool { block.state == Block.stateDone }
    private var undoTitle: String { isDone ? "Not done" : "Needed after all" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                header
                    .padding(.horizontal, Tokens.Space.s3)
                    .padding(.vertical, Tokens.Space.s2 + 3)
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
                    .padding(.horizontal, Tokens.Space.s3)
                    .padding(.bottom, Tokens.Space.s3)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        // A finished block fades its fill, not its text, so the title still reads (7:1 or more).
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
            .fill(block.isFinished ? AnyShapeStyle(block.area.fill(palette).opacity(Tokens.Alpha.disabled))
                                   : AnyShapeStyle(block.area.fill(palette))))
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
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                Text(block.title)
                    .strikethrough(isDone)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .lineLimit(expanded ? nil : 1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if role == .current, let item = item {
                    Text("\(TimelineLayout.minutesLeft(item, now: now)) min left")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .monospacedDigit()
                }
            }
            if !expanded, TimelineLayout.showsStep(minutes: block.minutes), let step = block.firstStep, !step.isEmpty {
                Text(step)
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .foregroundStyle(ink)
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
            } else if let start = block.start, let end = block.end {
                Text("\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(ink)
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
