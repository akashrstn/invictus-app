import SwiftUI

extension BlockArea {
    /// The block's fill: its area colour, or the neutral paper for fixed blocks.
    func fill(_ palette: Tokens.Palette) -> Color {
        switch self {
        case .education: return Tokens.Area.education
        case .faith: return Tokens.Area.faith
        case .interests: return Tokens.Area.interests
        case .free: return Tokens.Area.free
        case .adventures: return Tokens.Area.adventures
        case .applications: return Tokens.Area.applications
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
        case .adventures: return Tokens.Area.onAdventures
        case .applications: return Tokens.Area.onApplications
        case .neutral: return palette.ink
        }
    }
}

extension Block {
    /// What kind of block it is, or the module it is for.
    var kindText: String {
        if let code = TimelineLayout.splitModuleCode(title).code { return code }
        if let place { return place }
        switch linkType {
        case "recipe": return "Meal"
        case "routine": return "Routine"
        case "split": return "Gym"
        default:
            // These boards have a colour of their own, so the word says which it is.
            if area == .adventures || area == .applications { return area.title }
            return BlockCard.kindWord(kind)
        }
    }

    /// The title beside `kindText`, which has said the module or the kind.
    var titleWords: String { TimelineLayout.splitModuleCode(titleWithoutKind).rest }
}

/// What the buttons on an opened block do. Each closure is given the block's id.
struct BlockCardActions {
    var start: (String) -> Void = { _ in }
    var done: (String) -> Void = { _ in }
    var undo: (String) -> Void = { _ in }
    var openTimer: (String) -> Void = { _ in }
    /// A block with steps (a routine, a task, a meal's recipe, a study card) opens to them.
    var openRoutine: (String) -> Void = { _ in }
}

/// One block in the agenda: a row with its icon on a tile in the area colour, the whole title (it
/// wraps, never cut), what it is and how long, and its start and end on the right. Tapping opens it
/// in place, with its first step, Steps, Start and Done. What is still to come is one solid area
/// colour, edge to edge, with near-black words (Akash, 23 Dec: like the planner's boards). A done
/// block goes quiet, and so does one whose time has gone. Nothing is red (Akash, 29 Dec).
struct BlockCard: View {
    enum Role {
        case plain, firstOpen, current
    }

    let block: Block
    let height: CGFloat
    let role: Role
    let expanded: Bool
    let now: Date
    /// On paper, Start is the primary button only when no block is current; on a colour it always is.
    var startIsPrimary = true
    /// The block has steps to tick (RoutinesPayload.hasSteps): it shows Steps.
    var hasSteps = false
    /// Today's own word on which blocks are missed and which wait; nil: by the clock alone.
    var summary: NowSummary? = nil
    /// Set: the block shows at a time offered to it, and this is when it was. Its edge is dashed until he agrees.
    var was: Date? = nil
    /// What a tap does, for VoiceOver; nil: it opens and closes.
    var tapHint: String? = nil
    var actions = BlockCardActions()
    var onToggle: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.rowCorners) private var corners
    @Environment(\.landingStart) private var landing
    @ScaledMetric(relativeTo: .body) private var tile: CGFloat = 38

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    /// What kind of block it is, or the module it is for.
    private var kindText: String { block.kindText }

    nonisolated static func kindWord(_ kind: String) -> String {
        switch kind {
        case "study": return "Study"
        case "health": return "Health"
        case "free": return "Free"
        case "fixed": return "Fixed"
        default: return "Life"
        }
    }

    private var titleWords: String { block.titleWords }
    private var isDone: Bool { block.state == Block.stateDone }
    private var undoTitle: String { isDone ? "Not Done" : "Put It Back" }
    /// Its time has gone and he never started it.
    var isMissed: Bool {
        if was != nil { return false }
        if let summary { return summary.missed.contains(block.id) }
        return BlockCard.isMissed(block, now: now)
    }

    static func isMissed(_ block: Block, now: Date) -> Bool {
        guard block.state == Block.statePlanned, block.kind != "fixed", let end = block.end else { return false }
        return end <= now
    }

    /// Its time has come, behind the block he is still on.
    var isWaiting: Bool { was == nil && (summary?.waiting.contains(block.id) ?? false) }

    /// What VoiceOver and the UI tests read after the title.
    var spokenState: String {
        if was != nil { return "missed, with a new time" } // spoken
        if isMissed { return "missed" }
        return isWaiting ? "waiting" : BlockCard.stateText(block.state)
    }

    /// One solid colour; a fixed block has no area, so it stays paper.
    private var isSolid: Bool { was == nil && !block.isFinished && !isMissed && block.area != .neutral }
    private var ink: Color { isSolid ? block.area.ink(palette) : palette.ink }
    /// The smaller words. On a colour they are as dark as the rest: grey would not read.
    private var softInk: Color { isSolid ? block.area.ink(palette) : palette.muted }

    var body: some View {
        let shape = expanded ? RowCorners().shape : corners.shape
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if !CardTouch.ignoresTaps { onToggle() }
            } label: {
                header
                    .padding(.horizontal, 14)
                    .padding(.vertical, Tokens.Space.s3)
                    .frame(maxWidth: .infinity, minHeight: max(68, height), alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("block.\(block.id)")
            .accessibilityLabel(block.title)
            .accessibilityValue(spokenState)
            .accessibilityHint(tapHint ?? (expanded ? "Closes it" : "Opens it"))
            .modifier(SpokenFacts(time: timeText))
            .modifier(SwipesAsActions())

            if expanded {
                details
                    // Dark buttons on the colour, in both themes.
                    .environment(\.colorScheme, isSolid ? .light : scheme)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        .background(shape.fill(isSolid ? block.area.fill(palette) : palette.paper3))
        .overlay {
            if was != nil {
                shape.strokeBorder(block.area == .neutral ? palette.muted : block.area.fill(palette),
                                   style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .allowsHitTesting(false)
            } else {
                shape.strokeBorder(palette.ink.opacity(isSolid ? 0 : scheme == .dark ? 0.055 : 0.035), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .animation(Motion.state(reduceMotion), value: expanded)
    }

    /// "08:00 to 09:30", read by VoiceOver with the block.
    private var timeText: String? {
        guard let start = block.start, let end = block.end else { return nil }
        return "\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))" // spoken
    }

    /// Read out with hints off too: when it is.
    private struct SpokenFacts: ViewModifier {
        let time: String?

        func body(content: Content) -> some View {
            content
                .accessibilityCustomContent(AccessibilityCustomContentKey(Text("Time"), id: "time"), time.map { Text($0) },
                                            importance: .high)
        }
    }

    /// The word beside a block: "done", "not needed", "started" or "planned".
    static func stateText(_ state: String) -> String {
        switch state {
        case Block.stateDone: return "done"
        case Block.stateNotNeeded: return "for later" // spoken
        case Block.stateStarted: return "started"
        default: return "planned"
        }
    }

    private var header: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s2))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Tokens.Space.s3))
        return layout {
            AreaTile(symbol: isDone ? "checkmark" : block.symbol, area: block.area, quiet: block.isFinished, onFill: isSolid, size: min(tile, 60))
            VStack(alignment: .leading, spacing: 2) {
                Text(titleWords)
                    .strikethrough(isDone, color: palette.muted)
                    .scaledFont(Tokens.Text.md, weight: .medium)
                    .foregroundStyle(block.isFinished ? palette.muted : ink)
                Text(underTitle)
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(softInk)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            if !stacked { Spacer(minLength: 0) }
            times(stacked: stacked)
        }
    }

    private var underTitle: String {
        if let was { return "\(kindText) · Was \(TimelineLayout.clock(was))" }
        if role == .current, let item { return "\(kindText) · \(TimelineLayout.durationText(minutes: TimelineLayout.minutesLeft(item, now: now))) Left" }
        return block.start == nil ? kindText : "\(kindText) · \(TimelineLayout.durationText(minutes: block.minutes))"
    }

    /// The start over the end; while the row is dragged, the times it would land on.
    @ViewBuilder
    private func times(stacked: Bool) -> some View {
        if let planned = block.start, let end = block.end {
            let start = landing ?? planned
            let stop = start.addingTimeInterval(end.timeIntervalSince(planned))
            let first = Text(TimelineLayout.clock(start))
                .scaledFont(16, weight: .semibold, relativeTo: .callout, digits: true)
                .foregroundStyle(landing != nil ? palette.buttonInk : (block.isFinished ? palette.muted : ink))
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .padding(.horizontal, landing != nil ? Tokens.Space.s2 : 0)
                .background { if landing != nil { Capsule().fill(palette.button).padding(.vertical, -3) } }
            let word: String? = landing != nil ? nil : (isMissed ? "Missed" : (isWaiting ? "Waiting" : nil))
            let second = Text(word ?? TimelineLayout.clock(stop))
                .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                .foregroundStyle(softInk)
            let layout = stacked ? AnyLayout(HStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(VStackLayout(alignment: .trailing, spacing: 2))
            layout {
                first
                second
            }
            .fixedSize()
            .accessibilityHidden(true)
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
                Text("\(TimelineLayout.durationText(minutes: TimelineLayout.minutesLeft(item, now: now))) Left, Until \(TimelineLayout.clock(item.end))")
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .accessibilityIdentifier("block.\(block.id).left")
            }
            if let step = block.firstStep, !step.isEmpty {
                Text(step)
                    .scaledFont(16, relativeTo: .callout)
                    .foregroundStyle(softInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if hasSteps || block.linkType == "routine" {
                Button("Steps") { actions.openRoutine(block.id) }
                    .buttonStyle(OnFillButtonStyle(area: isSolid ? block.area : .neutral, primary: false))
                    .accessibilityIdentifier("block.\(block.id).steps")
                    .accessibilityLabel("Steps: \(block.title)")
            }
            if block.isFinished || block.canBeDone(at: now) { buttons }
        }
    }

    /// Start (or Open timer) and Done (a fixed block only Done); a finished block has the way back. Rescheduling and "not
    /// needed" are swipes on the card (SwipeCard). Two per row with labels that never shrink; one
    /// per row at the largest text sizes. A fixed block has no timer, so only Done, once it has begun.
    @ViewBuilder
    private var buttons: some View {
        let area = isSolid ? block.area : BlockArea.neutral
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
                    // A shift or a lecture has no timer, here as on the big card.
                    if block.kind == "fixed" {
                        EmptyView()
                    } else if role == .current {
                        Button(block.state == Block.stateStarted ? "Open Timer" : "Start") { actions.openTimer(block.id) }
                            .buttonStyle(OnFillButtonStyle(area: area, primary: true))
                            .accessibilityIdentifier("block.\(block.id).timer")
                    } else {
                        Button("Start") { actions.start(block.id) }
                            .buttonStyle(OnFillButtonStyle(area: area, primary: startIsPrimary || isSolid))
                            .accessibilityIdentifier("block.\(block.id).start")
                    }
                    // N12: a meal block's Done reads "Ate it" (it also marks the meal plan).
                    let doneTitle = block.linkType == "recipe" ? "Ate It" : "Done"
                    Button(doneTitle) {
                        Haptics.play(.done)
                        actions.done(block.id)
                    }
                        .buttonStyle(OnFillButtonStyle(area: area, primary: false))
                        .accessibilityIdentifier("block.\(block.id).done")
                        .accessibilityLabel("\(doneTitle): \(block.title)")
                }
            }
        }
    }
}
