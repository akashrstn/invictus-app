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
    /// Blocks whose start has passed too, behind one he started: they wait until he ends it, and nothing
    /// calls them missed.
    var waiting: [String] = []
    /// The block on now is one he started, or his timer runs on it.
    var isHis = false

    /// A started block still counts as on now for this long past its end; after that he has most
    /// likely forgotten to end it.
    static let longestOverrun: TimeInterval = WidgetSnapshot.longestOverrun

    /// A block is on now.
    var isCurrentLead: Bool {
        if case .current = lead { return true }
        return false
    }

    static func make(_ blocks: [Block], now: Date, timer: FocusTimerState? = nil) -> NowSummary {
        let day = blocks.compactMap { block -> (Block, Date, Date)? in
            guard let start = block.start, let end = block.end else { return nil }
            return (block, start, end)
        }.sorted { $0.1 == $1.1 ? $0.0.id < $1.0.id : $0.1 < $1.1 }
        if day.isEmpty { return NowSummary(lead: .noPlan, missed: []) }
        // The block his timer runs on is on now, whatever its planned time.
        let timed = timer.flatMap { timer in
            day.first { b, _, _ in
                b.id == timer.blockId && !b.isFinished && b.kind != "fixed" && (!timer.isOver(at: now)
                    || (b.state == Block.stateStarted && now < timer.endsAt.addingTimeInterval(longestOverrun)))
            }
        }
        // A block he started stays the one on now while it runs over; nothing asks for anything
        // until he ends it (his rule, 23 Dec 2026). A shift or a lecture ends when it ends.
        let started = timed ?? day.last { b, start, end in
            b.state == Block.stateStarted && b.kind != "fixed" && start <= now && now < end.addingTimeInterval(longestOverrun)
        }
        let current = started ?? day.first { !$0.0.isFinished && $0.1 <= now && now < $0.2 }
        let missed = day.filter { b, start, end in
            guard b.state == Block.statePlanned, b.kind != "fixed", start < now, b.id != current?.0.id else { return false }
            // Two at the same time: the other one still has time left.
            if current != nil, now < end { return false }
            // Blocks waiting behind the one that runs over, or that he started early, are not missed yet.
            if let started { return start < (span(started.0, timer: timer)?.start ?? started.1) }
            return true
        }.map { $0.0.id }
        if let current {
            let waiting = started == nil ? [] : day.filter { b, start, _ in
                b.state == Block.statePlanned && b.kind != "fixed" && start < now && b.id != current.0.id && !missed.contains(b.id)
            }.map { $0.0.id }
            return NowSummary(lead: .current(id: current.0.id), missed: missed, waiting: waiting, isHis: started != nil)
        }
        if let next = day.first(where: { !$0.0.isFinished && $0.1 > now }) {
            return NowSummary(lead: .next(id: next.0.id), missed: missed)
        }
        return NowSummary(lead: .dayDone, missed: missed)
    }

    /// When the block on now runs: its planned time, or its timer's once one runs on it, which can
    /// have begun before or after that. A fixed block keeps its own time.
    static func span(_ block: Block, timer: FocusTimerState?) -> (start: Date, end: Date)? {
        guard let start = block.start, let end = block.end else { return nil }
        guard let timer, timer.blockId == block.id, block.kind != "fixed" else { return (start, end) }
        return (timer.startedAt < end ? min(start, timer.startedAt) : timer.startedAt, timer.endsAt)
    }

    /// The block the card shows, if any.
    var featuredId: String? {
        switch lead {
        case .current(let id), .next(let id): return id
        default: return nil
        }
    }
}

/// The Now card: the one loud thing on Today. The block on now (or next) on a card lit from below
/// in its area colour, with the time left as the one big number, its first step and Start and Done.
/// A fixed block (a shift, a lecture) has no timer: it shows when it ends, and Done once it has begun.
/// Done floods the card with its light, closes it to a circle with a tick, and only then is the block done.
struct NowCard: View {
    let block: Block
    let isCurrent: Bool
    let now: Date
    /// The timer on this block: the number is then its clock, by the second, and the times are its own.
    var timer: FocusTimerState? = nil
    var onPrimary: () -> Void = {}
    var onDone: () -> Void = {}
    /// Opens the block's steps; nil when it has none.
    var onSteps: (() -> Void)? = nil
    /// True when missed blocks wait and nothing is on: Replan is then the screen's one primary
    /// button, so Start early steps back.
    var quiet = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @ScaledMetric(relativeTo: .largeTitle) private var number: CGFloat = 64
    @ScaledMetric(relativeTo: .subheadline) private var tile: CGFloat = 34
    @State private var finish = Finish()

    /// How far the Done animation is.
    private struct Finish: Equatable {
        var running = false
        var words: Double = 1
        var flood: Double = 0
        var closed: CGFloat = 0
        var tick: CGFloat = 0
        var gone = false
    }

    static let radius: CGFloat = 34

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }
    private var isFixed: Bool { block.kind == "fixed" }
    private var isRunning: Bool { block.state == Block.stateStarted || timer != nil }
    /// The times the card counts by.
    private var span: (start: Date, end: Date)? { NowSummary.span(block, timer: isCurrent ? timer : nil) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            top
            words
            count
            if let progress {
                TimeWave(progress: Double(progress), ink: palette.ink)
                    .animation(Motion.state(reduceMotion), value: progress)
            }
            // A shift that has not begun has nothing to press: one slip would mark it all done.
            if block.canBeDone(at: now) {
                buttons
                    .padding(.top, Tokens.Space.s1)
            }
        }
        .opacity(finish.words)
        .foregroundStyle(palette.ink)
        .padding(Tokens.Space.s4 + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { surface }
        .overlay {
            TickShape()
                .trim(from: 0, to: finish.tick)
                .stroke(LightHue.Tone(0x08090B).color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 34, height: 34)
                .opacity(finish.tick > 0 ? 1 : 0)
                .accessibilityHidden(true)
        }
        .scaleEffect(finish.gone ? 0.7 : 1)
        .opacity(finish.gone ? 0 : 1)
        .allowsHitTesting(!finish.running)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("now.card")
    }

    private var surface: some View {
        let shape = ClosingShape(radius: NowCard.radius, closed: finish.closed)
        return AreaLight(area: block.area, level: level, flood: finish.flood, moving: isCurrent)
            .animation(Motion.screen(reduceMotion), value: level)
            .clipShape(shape)
            .overlay {
                shape.stroke(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.04), lineWidth: 1)
                    .opacity(finish.words)
            }
            // The shadow of a still shape: under the moving light it was blurred again 24 times a second.
            .background {
                if scheme == .light { shape.fill(.white).shadow(color: .black.opacity(0.08), radius: 18, x: 0, y: 8) }
            }
    }

    /// The light stands higher as the block goes on, and a little more while its timer runs.
    private var level: Double {
        guard isCurrent else { return 0.2 }
        return 0.27 + 0.14 * Double(progress ?? 0) + (isRunning ? 0.05 : 0)
    }

    // MARK: - Words

    private var top: some View {
        HStack(alignment: .center, spacing: Tokens.Space.s3) {
            AreaTile(symbol: block.symbol, area: block.area, size: min(tile, 48))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Tokens.Space.s2) { whenWords }
                VStack(alignment: .leading, spacing: 0) { whenWords }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .scaledFont(15, relativeTo: .subheadline, digits: true)
            // The title and the number carry the card at the largest sizes: these stay on their lines.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(kicker.left.isEmpty ? kicker.when : "\(kicker.when), \(kicker.left)")
            .accessibilityIdentifier("now.when")
            Spacer(minLength: 0)
            if let onSteps {
                corner("checklist", label: "Steps: \(block.title)", id: "now.steps", action: onSteps)
            } else if isRunning, !isFixed {
                corner("arrow.up.left.and.arrow.down.right", label: "Open Timer Full Screen", id: "now.expand", action: onPrimary)
            }
        }
        .frame(minHeight: Tokens.Size.target)
    }

    @ViewBuilder
    private var whenWords: some View {
        Text(isCurrent ? "Now" : "Next").fontWeight(.semibold)
        if let span {
            Text("\(TimelineLayout.clock(span.start)) to \(TimelineLayout.clock(span.end))").foregroundStyle(palette.muted)
        }
    }

    private func corner(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(palette.ink)
                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .padding(.trailing, -Tokens.Space.s2)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            Text(block.title)
                .scaledDisplay(Tokens.Text.xl, relativeTo: .title2, digits: false)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("now.title")
                .modifier(SwipesAsActions())
            if let place = block.lane {
                Text(place)
                    .scaledFont(16, weight: .medium, relativeTo: .callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("now.place")
            }
            if let step = block.firstStep, !step.isEmpty {
                Text(step)
                    .scaledFont(16, relativeTo: .callout)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("First step: " + step)
                    .accessibilityIdentifier("now.step")
            }
        }
    }

    // MARK: - The number

    /// The one big number and the words beside it.
    struct Count: Equatable {
        let number: String
        let unit: String
    }

    @ViewBuilder
    private var count: some View {
        if let timer, isRunning, !timer.isOver(at: now), !isSnapshot {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                countRow(Count(number: timer.clockLeft(at: AppClock.shifted(context.date)), unit: "Left"))
            }
        } else if let count = countNow {
            countRow(count)
        }
    }

    private func countRow(_ count: Count) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
            Text(count.number)
                .font(.system(size: min(number, 104), weight: .semibold).monospacedDigit())
                .tracking(-2)
                .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                .animation(Motion.state(reduceMotion), value: count.number)
            Text(count.unit)
                .scaledFont(16, weight: .medium, relativeTo: .callout)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.vertical, -6)
        .accessibilityHidden(true)
    }

    var countNow: Count? {
        guard let (start, end) = span else { return nil }
        if !isCurrent {
            let wait = max(0, Int((start.timeIntervalSince(now) / 60).rounded(.up)))
            return NowCard.length(wait, unit: "to Go") // in a sentence
        }
        if isFixed { return Count(number: TimelineLayout.clock(end), unit: "Ends") }
        if now >= end {
            let over = Int(now.timeIntervalSince(end) / 60)
            return over < 1 ? Count(number: "0", unit: "Min Left") : NowCard.length(over, unit: "Over")
        }
        return NowCard.length(TimelineLayout.minutesLeft(.init(id: block.id, start: start, end: end), now: now), unit: "Left")
    }

    /// 35 is "35" and "min left"; 95 is "1:35" and "h left".
    static func length(_ minutes: Int, unit: String) -> Count {
        minutes < 60 ? Count(number: "\(minutes)", unit: "Min \(unit)")
            : Count(number: String(format: "%d:%02d", minutes / 60, minutes % 60), unit: "Hr \(unit)")
    }

    /// ("Now, until 09:30", "24 min left") / ("Next, at 10:00", "in 40 min") / ("Now, until 15:00", "").
    var kicker: (when: String, left: String) {
        guard let (start, end) = span else { return (isCurrent ? "Now" : "Next", "") }
        if isCurrent {
            let item = TimelineLayout.Item(id: block.id, start: start, end: end)
            if isFixed { return ("Now, Until \(TimelineLayout.clock(end))", "") }
            if now >= end {
                let over = Int(now.timeIntervalSince(end) / 60)
                return ("Now, Planned Until \(TimelineLayout.clock(end))", over < 1 ? "Time's Up" : "\(ReplanPlanner.lengthText(minutes: over)) Over")
            }
            return ("Now, Until \(TimelineLayout.clock(end))", "\(ReplanPlanner.lengthText(minutes: TimelineLayout.minutesLeft(item, now: now))) Left")
        }
        let minutes = max(0, Int((start.timeIntervalSince(now) / 60).rounded(.up)))
        return ("Next, at \(TimelineLayout.clock(start))", "In \(ReplanPlanner.lengthText(minutes: minutes))")
    }

    /// How far through its time the block on now is.
    private var progress: CGFloat? {
        guard isCurrent, let (start, end) = span, end > start else { return nil }
        return min(max(CGFloat(now.timeIntervalSince(start) / end.timeIntervalSince(start)), 0), 1)
    }

    // MARK: - Buttons

    private var primaryTitle: String {
        if isRunning { return "Open Timer" }
        return isCurrent ? "Start" : "Start Now"
    }

    private var buttons: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        // On now, Done is what ends it; for the next one, starting it is the main thing.
        let doneLeads = isCurrent && !quiet
        return layout {
            if !isFixed {
                Button(action: onPrimary) {
                    Label(primaryTitle, systemImage: isRunning ? "timer" : "play.fill")
                }
                .buttonStyle(GlowButtonStyle(primary: !doneLeads && !quiet))
                .accessibilityLabel(primaryTitle)
                .accessibilityIdentifier(isRunning ? "block.\(block.id).timer" : "block.\(block.id).start")
                .accessibilityHint("Opens the focus timer for \(block.title)")
            }
            // N12: a meal block's Done reads "Ate it".
            let doneTitle = block.linkType == "recipe" ? "Ate It" : "Done"
            Button(action: end) {
                Label(doneTitle, systemImage: "checkmark")
            }
            .buttonStyle(GlowButtonStyle(primary: doneLeads))
            .accessibilityIdentifier("block.\(block.id).done")
            .accessibilityLabel("\(doneTitle): \(block.title)")
        }
    }

    // MARK: - Done

    /// Words go, the light fills the card, the card closes to a circle, the tick draws. The block is
    /// ticked as the circle leaves; if the card goes away before that, nothing is lost: the task runs on.
    private func end() {
        guard !finish.running else { return }
        if reduceMotion || isSnapshot {
            Haptics.play(.done)
            onDone()
            return
        }
        finish.running = true
        withAnimation(.easeOut(duration: 0.11)) { finish.words = 0 }
        withAnimation(.easeOut(duration: 0.26)) { finish.flood = 1 }
        withAnimation(.timingCurve(0.3, 0, 0.1, 1, duration: 0.38).delay(0.12)) { finish.closed = 1 }
        withAnimation(.timingCurve(0.3, 0, 0.1, 1, duration: 0.24).delay(0.4)) { finish.tick = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(640))
            Haptics.play(.done)
            try? await Task.sleep(for: .milliseconds(140))
            withAnimation(.easeIn(duration: 0.18)) { finish.gone = true }
            onDone()
            // The block stayed (the change was turned down): the card comes back.
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(Motion.state(false)) { finish = Finish() }
        }
    }
}

/// A pill on a card with light in it. Primary: white on the dark paper, black on the light.
/// Secondary: a dark or light pane the light shows through, so its words read anywhere on it.
struct GlowButtonStyle: ButtonStyle {
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        GlowButtonBody(configuration: configuration, primary: primary)
    }
}

private struct GlowButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let pane = scheme == .dark ? Color(.sRGB, red: 8 / 255, green: 9 / 255, blue: 11 / 255, opacity: 0.62) : Color.white.opacity(0.74)
        configuration.label
            .labelStyle(TightLabelStyle())
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(primary ? palette.buttonInk : palette.ink)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Tokens.Space.s3)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(primary ? palette.button : pane))
            .overlay {
                if !primary { Capsule().strokeBorder(palette.ink.opacity(0.09), lineWidth: 1) }
            }
            .contentShape(Capsule())
            .modifier(PressScale(pressed: configuration.isPressed))
    }
}

/// The icon close to its words.
struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Tokens.Space.s2) {
            configuration.icon.imageScale(.small).accessibilityHidden(true)
            configuration.title
        }
    }
}

/// A pill on a row's card, for a block opened in the list or its steps. Primary: the button colour.
/// Secondary: a wash of ink, or on a coloured card a pane of white, which keeps the words over 8:1.
struct OnFillButtonStyle: ButtonStyle {
    let area: BlockArea
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        PillButtonStyle(primary: primary, pane: area == .neutral ? nil : .white.opacity(0.34)).makeBody(configuration: configuration)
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
        let count = titles.count == 1 ? "1 Block Missed" : "\(titles.count) Blocks Missed"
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
        .background(RoundedRectangle(cornerRadius: RowCorners.outer, style: .continuous).fill(palette.paper3))
        // Missed is an outline, never a fill.
        .overlay(RoundedRectangle(cornerRadius: RowCorners.outer, style: .continuous)
            .strokeBorder(Tokens.missedLine(scheme), lineWidth: 1.5))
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
        .background(RoundedRectangle(cornerRadius: Tokens.Size.target / 2, style: .continuous).fill(palette.paper3))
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
        let text = titles.count == 1 && skipped == 0 ? "Earlier: \(titles[0]), done" : "Earlier: \(count)" // spoken
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: "checkmark")
                    .font(.system(size: badge * 0.5, weight: .semibold))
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
            .card(RowCorners.outer, fill: palette.paper3)
            .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(open ? "Hide earlier blocks" : text)
        .accessibilityHint(open ? "" : "Shows finished blocks")
        .accessibilityIdentifier("today.earlier")
    }

    /// "3 done", "3 done, 1 not needed", "1 not needed".
    static func count(done: Int, skipped: Int) -> String {
        var parts: [String] = []
        if done > 0 { parts.append("\(done) Done") }
        if skipped > 0 { parts.append("\(skipped) Not Needed") }
        return parts.joined(separator: ", ")
    }
}
