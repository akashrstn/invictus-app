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
    var actions = BlockCardActions()
    var onToggle: () -> Void = {}

    @Environment(\.colorScheme) private var scheme

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var ink: Color { block.area.ink(palette) }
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
            .accessibilityHint(expanded ? "Closes the block" : "Opens the block")

            if expanded {
                details
                    .padding(.horizontal, Tokens.Space.s3)
                    .padding(.bottom, Tokens.Space.s3)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(block.area.fill(palette)))
        .opacity(block.isFinished ? Tokens.Alpha.disabled : 1)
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
                    .font(.system(size: Tokens.Text.md, weight: .semibold))
                    .lineLimit(expanded ? nil : 1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if role == .current, let item = item {
                    Text("\(TimelineLayout.minutesLeft(item, now: now)) min left")
                        .font(.system(size: Tokens.Text.sm, weight: .semibold))
                        .monospacedDigit()
                }
            }
            if !expanded, TimelineLayout.showsStep(minutes: block.minutes), let step = block.firstStep, !step.isEmpty {
                Text(step)
                    .font(.system(size: Tokens.Text.sm, weight: .semibold))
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
                    .font(.system(size: Tokens.Text.sm, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .accessibilityIdentifier("block.\(block.id).left")
            } else if let start = block.start, let end = block.end {
                Text("\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
                    .font(.system(size: Tokens.Text.sm, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
            }
            if let step = block.firstStep, !step.isEmpty {
                Text(step)
                    .font(.system(size: Tokens.Text.sm, weight: .semibold))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
    }

    /// Current: Open timer and Done, then Not needed and Replan from now. Another open block:
    /// Start and Done, then Not needed and Replan from now. A finished block: the way back.
    @ViewBuilder
    private var buttons: some View {
        if block.isFinished {
            Button(undoTitle) { actions.undo(block.id) }
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityIdentifier("block.\(block.id).undo")
        } else {
            VStack(spacing: Tokens.Space.s2) {
                HStack(spacing: Tokens.Space.s2) {
                    if role == .current {
                        Button("Open timer") { actions.openTimer(block.id) }
                            .buttonStyle(PillButtonStyle(primary: true))
                            .accessibilityIdentifier("block.\(block.id).timer")
                    } else {
                        Button("Start") { actions.start(block.id) }
                            .buttonStyle(PillButtonStyle(primary: startIsPrimary))
                            .accessibilityIdentifier("block.\(block.id).start")
                    }
                    Button("Done") { actions.done(block.id) }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("block.\(block.id).done")
                }
                HStack(spacing: Tokens.Space.s2) {
                    Button("Not needed") { actions.notNeeded(block.id) }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("block.\(block.id).notneeded")
                    Button("Replan from now") { actions.replan() }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityIdentifier("block.\(block.id).replan")
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
    }
}
