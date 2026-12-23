import SwiftUI

/// What Today leads with, worked out from the day's blocks at a moment. Pure, so it is tested
/// without views: the block on now, else the next one, plus the blocks missed earlier.
struct NowSummary: Equatable {
    enum Lead: Equatable {
        /// A block is on now (started or not).
        case current(id: String)
        /// Nothing on now; this one is next.
        case next(id: String)
        /// Nothing on and nothing left to start today.
        case dayDone
        /// No blocks today.
        case noPlan
    }

    var lead: Lead
    /// Planned, not fixed blocks whose start has passed, other than the one on now: the ones
    /// Replan asks about.
    var missed: [String]

    /// A started block still counts as on now for this long past its end; after that he has most
    /// likely forgotten to end it.
    static let longestOverrun: TimeInterval = 3 * 3600

    /// A block is on now.
    var isCurrentLead: Bool {
        if case .current = lead { return true }
        return false
    }

    static func make(_ blocks: [Block], now: Date) -> NowSummary {
        let day = blocks.compactMap { block -> (Block, Date, Date)? in
            guard let start = block.start, let end = block.end else { return nil }
            return (block, start, end)
        }.sorted { $0.1 == $1.1 ? $0.0.id < $1.0.id : $0.1 < $1.1 }
        if day.isEmpty { return NowSummary(lead: .noPlan, missed: []) }
        // A block he started stays the one on now while it runs over; nothing asks for anything
        // until he ends it (his rule, 23 Dec 2026).
        let started = day.last { b, start, end in
            b.state == Block.stateStarted && start <= now && now < end.addingTimeInterval(longestOverrun)
        }
        let current = started ?? day.first { !$0.0.isFinished && $0.1 <= now && now < $0.2 }
        let missed = day.filter { b, start, end in
            guard b.state == Block.statePlanned, b.kind != "fixed", start < now, b.id != current?.0.id else { return false }
            // Two at the same time: the other one still has time left.
            if current != nil, now < end { return false }
            // Blocks waiting behind the one that runs over are not missed yet.
            if let started { return start < started.1 }
            return true
        }.map { $0.0.id }
        if let current { return NowSummary(lead: .current(id: current.0.id), missed: missed) }
        if let next = day.first(where: { !$0.0.isFinished && $0.1 > now }) {
            return NowSummary(lead: .next(id: next.0.id), missed: missed)
        }
        return NowSummary(lead: .dayDone, missed: missed)
    }

    /// The block the card shows, if any.
    var featuredId: String? {
        switch lead {
        case .current(let id), .next(let id): return id
        default: return nil
        }
    }
}

/// The Now card: the one loud thing on Today. The block on now (or next) in its area colour,
/// with the time left, its first step and the one action that starts it. A fixed block (a
/// shift, a lecture) has no timer: it shows when it ends, and Done.
struct NowCard: View {
    let block: Block
    let isCurrent: Bool
    let now: Date
    var onPrimary: () -> Void = {}
    var onDone: () -> Void = {}
    /// Opens the block's steps; nil when it has none.
    var onSteps: (() -> Void)? = nil
    /// True when missed blocks wait and nothing is on: Replan is then the screen's one primary
    /// button, so Start early steps back to an outline.
    var quiet = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var ink: Color { block.area.ink(palette) }
    private var fill: Color { block.area.fill(palette) }
    private var isFixed: Bool { block.kind == "fixed" }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            // "Now, until 09:30" on the left, "50 min left" on the right; two lines when the
            // text is large.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                    Text(kicker.when).fixedSize()
                    Spacer(minLength: Tokens.Space.s2)
                    Text(kicker.left).fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(kicker.when)
                    Text(kicker.left)
                }
            }
            .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline, digits: true)
            .contentTransition(.opacity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("now.when")
            Text(block.title)
                .scaledDisplay(Tokens.Text.xl, relativeTo: .title2, digits: false)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("now.title")
                .modifier(SwipesAsActions())
            if let step = block.firstStep, !step.isEmpty {
                Text("First step: " + step)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("now.step")
            }
            if let onSteps {
                Button("Steps", action: onSteps)
                    .buttonStyle(OnFillButtonStyle(area: block.area, primary: false))
                    .accessibilityIdentifier("now.steps")
                    .accessibilityLabel("Steps: \(block.title)")
            }
            if let progress {
                Capsule().fill(ink.opacity(0.25))
                    .frame(height: 6)
                    .overlay(alignment: .leading) {
                        GeometryReader { space in
                            Capsule().fill(ink).frame(width: max(6, space.size.width * progress))
                        }
                    }
                    .accessibilityHidden(true)
            }
            buttons
                .padding(.top, Tokens.Space.s1)
        }
        .foregroundStyle(ink)
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(fill))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("now.card")
    }

    /// ("Now, until 09:30", "24 min left") / ("Next, at 10:00", "in 40 min") / ("Now, until 15:00", "").
    var kicker: (when: String, left: String) {
        guard let start = block.start, let end = block.end else { return (isCurrent ? "Now" : "Next", "") }
        if isCurrent {
            let item = TimelineLayout.Item(id: block.id, start: start, end: end)
            if isFixed { return ("Now, until \(TimelineLayout.clock(end))", "") }
            if now >= end {
                let over = Int(now.timeIntervalSince(end) / 60)
                return ("Now, planned until \(TimelineLayout.clock(end))", over < 1 ? "Time's up" : "\(over) min over")
            }
            return ("Now, until \(TimelineLayout.clock(end))", "\(TimelineLayout.minutesLeft(item, now: now)) min left")
        }
        let minutes = max(0, Int((start.timeIntervalSince(now) / 60).rounded(.up)))
        let wait = minutes < 60 ? "in \(minutes) min" : "in \(ReplanPlanner.lengthText(minutes: minutes))"
        return ("Next, at \(TimelineLayout.clock(start))", wait)
    }

    /// How far through its time the block on now is.
    private var progress: CGFloat? {
        guard isCurrent, let start = block.start, let end = block.end, end > start else { return nil }
        return min(max(CGFloat(now.timeIntervalSince(start) / end.timeIntervalSince(start)), 0), 1)
    }

    private var primaryTitle: String {
        if block.state == Block.stateStarted { return "Open timer" }
        return isCurrent ? "Start" : "Start now"
    }

    private var buttons: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        return layout {
            if !isFixed {
                Button(primaryTitle, action: onPrimary)
                    .buttonStyle(OnFillButtonStyle(area: block.area, primary: !quiet))
                    .accessibilityIdentifier(block.state == Block.stateStarted ? "block.\(block.id).timer" : "block.\(block.id).start")
                    .accessibilityHint("Opens the focus timer for \(block.title)")
            }
            // N12: a meal block's Done reads "Ate it".
            let doneTitle = block.linkType == "recipe" ? "Ate it" : "Done"
            Button(doneTitle, action: onDone)
                .buttonStyle(OnFillButtonStyle(area: block.area, primary: false))
                .accessibilityIdentifier("block.\(block.id).done")
                .accessibilityLabel("\(doneTitle): \(block.title)")
        }
    }
}

/// A pill on an area-coloured card. Primary: the card's ink as the fill and the area colour
/// as the label (white or near-black on the card, so it reads on every area). Secondary: an
/// outline in the card's ink. Pressed: a slight scale, never a dimmed label or fill, so the
/// label keeps its contrast.
struct OnFillButtonStyle: ButtonStyle {
    let area: BlockArea
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        OnFillButtonBody(configuration: configuration, area: area, primary: primary)
    }
}

private struct OnFillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let area: BlockArea
    let primary: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let ink = area.ink(palette)
        let fill = area.fill(palette)
        configuration.label
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(primary ? fill : ink)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control)
            .background {
                if primary {
                    Capsule().fill(ink)
                } else {
                    Capsule().strokeBorder(ink, lineWidth: 1.5)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(Motion.press(reduceMotion), value: configuration.isPressed)
    }
}

/// "2 blocks missed: Module A, Rice and beans" with Replan: the way back after a missed block.
struct MissedRow: View {
    let titles: [String]
    /// True when no block is on: Replan is the main action on the screen.
    var urgent = false
    var onReplan: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let count = titles.count == 1 ? "1 block missed" : "\(titles.count) blocks missed"
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Space.s3))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Tokens.Space.s3))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Label(count, systemImage: "exclamationmark.circle")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(Tokens.warningText(scheme))
                Text(titles.joined(separator: ", "))
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                    .foregroundStyle(palette.muted)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Replan", action: onReplan)
                .buttonStyle(PillButtonStyle(primary: urgent))
                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 132)
                .accessibilityIdentifier("today.replan")
                .accessibilityHint("Choose Now, Later or Keep for each missed block")
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.missed")
    }
}

/// One quiet line above the day: a dropped change (tap to dismiss), the replan just made, or
/// that the phone is offline with changes waiting. Nothing when all is well.
struct StatusLine: View {
    let text: String
    let symbol: String
    let identifier: String
    var warning = false
    var onTap: (() -> Void)? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let onTap {
            Button(action: onTap) { line }
                .buttonStyle(.plain)
                .accessibilityIdentifier(identifier)
                .accessibilityHint("Dismisses this line")
        } else {
            line
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(identifier)
        }
    }

    private var line: some View {
        let palette = Tokens.Palette.for(scheme)
        return Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        } icon: {
            Image(systemName: symbol)
                .accessibilityHidden(true)
        }
        .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline)
        .foregroundStyle(warning ? Tokens.warningText(scheme) : palette.ink)
        .padding(.horizontal, Tokens.Space.s3)
        .padding(.vertical, Tokens.Space.s2)
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(palette.paper3))
        .contentShape(Rectangle())
    }
}

/// "Earlier · 2 done": the finished part of the day as one card that opens it in place, so the
/// screen starts with what is next.
struct EarlierRow: View {
    let titles: [String]
    var skipped = 0
    let open: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var badge: CGFloat = 28

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let count = EarlierRow.count(done: titles.count, skipped: skipped)
        let text = titles.count == 1 && skipped == 0 ? "Earlier: \(titles[0]), done" : "Earlier: \(count)"
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: "checkmark")
                    .font(.system(size: badge * 0.5, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .frame(width: badge, height: badge)
                    .background(Circle().fill(palette.neutral))
                    .accessibilityHidden(true)
                Text("Earlier")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                Spacer(minLength: Tokens.Space.s2)
                Text(open ? "Hide" : count)
                    .scaledFont(15, weight: .semibold, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(palette.muted)
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.muted)
                    .rotationEffect(.degrees(open ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
            .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(open ? "Hide earlier blocks" : text)
        .accessibilityHint(open ? "" : "Shows finished blocks")
        .accessibilityIdentifier("today.earlier")
    }

    /// "3 done", "3 done, 1 not needed", "1 not needed".
    static func count(done: Int, skipped: Int) -> String {
        var parts: [String] = []
        if done > 0 { parts.append("\(done) done") }
        if skipped > 0 { parts.append("\(skipped) not needed") }
        return parts.joined(separator: ", ")
    }
}
