import SwiftUI
import SwiftData

/// What he can do to blocks in the agenda by touch. Without it the agenda only shows.
struct AgendaMoves {
    /// Planned and not fixed: it can go to another time.
    var canMove: (Block) -> Bool
    /// Not finished: it can come off the day.
    var canRemove: (Block) -> Bool
    /// Where a block lands when he lets go near a moment; nil when it fits nowhere.
    var landing: (Block, Date) -> Date?
    var move: (Block, Date) -> Void
    var reschedule: (Block) -> Void
    var remove: (Block) -> Void
    /// A free slot was tapped: its start and end.
    var fill: (Date, Date) -> Void
    /// He let a block go where there is no room for it anywhere.
    var noRoom: (Block) -> Void = { _ in }
}

/// How far the held card is from its place. Read only by the modifier that moves it, so a frame of a
/// drag redraws that and not the whole list.
@MainActor
@Observable
final class DragOffset {
    var distance: CGFloat = 0
}

private struct HeldOffset: ViewModifier {
    let finger: DragOffset
    let held: Bool

    func body(content: Content) -> some View {
        content.offset(y: held ? finger.distance : 0)
    }
}

/// The day as an agenda: each block's start and end in a column on the left, its card on the
/// right, a dashed slot where 45 minutes or more are free, and a Now line (the time in a pill)
/// just before the first block that starts after now. Cards hug their content, so a long title
/// wraps instead of being cut, and an opened card simply pushes the rest down. A card swipes
/// right to reschedule and left for not needed; held, it can be dragged to another time, with
/// the time it will land on beside it.
struct AgendaList<Card: View>: View {
    let blocks: [Block]
    let now: Date
    /// The block the Now card shows: left out of the list, but its time is not free.
    let hiddenId: String?
    /// Free time before the first block counts from here; nil: from now.
    let freeFrom: Date?
    /// Free time after the last block counts to here; nil: none is offered.
    let freeUntil: Date?
    let moves: AgendaMoves?
    let card: (Block) -> Card

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 52

    /// A block being dragged, and where it would land.
    private struct Drag: Equatable {
        let id: String
        let top: CGFloat
        let knots: [DayMoves.Knot]
        var landing: Date?
    }

    /// Kept outside the view's state: a scroll, a resize or a frame of a drag must not redraw the list.
    private final class Frames {
        var byId: [String: CGRect] = [:]
        /// The blocks as last shown: one that a sync took away must not be read after that.
        var blockIds: Set<String> = []
        /// The 5 minute mark the finger is at, so the landing is worked out once a mark.
        var mark: Date?
    }

    // Read off the main actor, where a row's frame is measured.
    nonisolated private static var space: String { "agenda" }

    @State private var drag: Drag?
    @State private var finger = DragOffset()
    @State private var frames = Frames()

    init(blocks: [Block], now: Date, hiddenId: String? = nil, freeFrom: Date? = nil,
         freeUntil: Date? = nil, moves: AgendaMoves? = nil,
         @ViewBuilder card: @escaping (Block) -> Card) {
        self.blocks = blocks
        self.now = now
        self.hiddenId = hiddenId
        self.freeFrom = freeFrom
        self.freeUntil = freeUntil
        self.moves = moves
        self.card = card
    }

    enum Row: Identifiable {
        case now
        case gap(id: String, start: Date, end: Date)
        case block(Block)

        var id: String {
            switch self {
            case .now: return "now"
            case .gap(let id, _, _): return "gap-\(id)"
            case .block(let block): return block.id
            }
        }
    }

    /// The rows in order: a Now line before the first block that starts after now, a slot where
    /// 45 minutes or more are still free (time already gone is never offered), each block but
    /// the hidden one. A day still ahead (its free time starts after now) has no Now line.
    static func rows(_ blocks: [Block], now: Date, hiddenId: String? = nil, freeFrom: Date? = nil,
                     freeUntil: Date? = nil) -> [Row] {
        var out: [Row] = []
        var busyUntil: Date? = freeFrom
        var placedNow = freeFrom.map { $0 > now } ?? false
        for block in blocks {
            if let start = block.start {
                if !placedNow, start > now {
                    out.append(.now)
                    placedNow = true
                }
                let from = DayMoves.roundedUp(max(busyUntil ?? now, now))
                // What he took off the day leaves its time free.
                if block.state != Block.stateNotNeeded, start.timeIntervalSince(from) >= TimeInterval(DayMoves.slotMinutes * 60) {
                    out.append(.gap(id: block.id, start: from, end: start))
                }
            }
            if block.id != hiddenId { out.append(.block(block)) }
            if block.state != Block.stateNotNeeded, let end = block.end { busyUntil = max(busyUntil ?? end, end) }
        }
        if let freeUntil, let busyUntil {
            let from = DayMoves.roundedUp(max(busyUntil, now))
            if freeUntil.timeIntervalSince(from) >= TimeInterval(DayMoves.slotMinutes * 60) {
                if !placedNow {
                    out.append(.now)
                }
                out.append(.gap(id: "last", start: from, end: freeUntil))
            }
        }
        return out
    }

    private var rows: [Row] {
        AgendaList.rows(blocks, now: now, hiddenId: hiddenId, freeFrom: freeFrom, freeUntil: freeUntil)
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let stacked = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            ForEach(rows) { row in
                rowView(row, palette: palette, stacked: stacked)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(AgendaList.space)) } action: { frame in
                        frames.byId[row.id] = frame
                    }
                    .modifier(HeldOffset(finger: finger, held: drag?.id == row.id))
                    .zIndex(drag?.id == row.id ? 1 : 0)
            }
        }
        .coordinateSpace(.named(AgendaList.space))
        .onChange(of: blocks.map(\.id), initial: true) { _, ids in frames.blockIds = Set(ids) }
        .onChange(of: heldIsGone) { _, gone in
            if gone { letGo() }
        }
    }

    /// The held block left the list or may no longer move (a sync, a tick on the laptop): no end of
    /// the drag may ever come.
    private var heldIsGone: Bool {
        guard let drag else { return false }
        guard let block = blocks.first(where: { $0.id == drag.id }), block.id != hiddenId, let moves else { return true }
        return !moves.canMove(block)
    }

    private func letGo() {
        drag = nil
        finger.distance = 0
        CardTouch.ended()
    }

    @ViewBuilder
    private func rowView(_ row: Row, palette: Tokens.Palette, stacked: Bool) -> some View {
        switch row {
        case .now:
            AgendaNowRow(time: TimelineLayout.clock(now), timeWidth: stacked ? nil : timeWidth)
        case .gap(_, let start, let end):
            FreeSlot(start: start, end: end) { moves?.fill(start, end) }
                .padding(.leading, stacked ? 0 : timeWidth + Tokens.Space.s3)
        case .block(let block):
            // Each row keeps its full height: a card is never squeezed to fit a tight proposal
            // (a snapshot frame, a sheet), it pushes the rest down.
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                        times(block, palette: palette, inline: true)
                        touchable(block)
                    }
                } else {
                    HStack(alignment: .top, spacing: Tokens.Space.s3) {
                        times(block, palette: palette, inline: false)
                            .frame(width: timeWidth, alignment: .trailing)
                            .padding(.top, 15)
                        touchable(block)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Touch

    @ViewBuilder
    private func touchable(_ block: Block) -> some View {
        if let moves, !isSnapshot {
            let canMove = moves.canMove(block), canRemove = moves.canRemove(block)
            let held = drag?.id == block.id
            let id = block.id
            SwipeCard(onRight: canMove ? { moves.reschedule(block) } : nil,
                      onLeft: canRemove ? { if frames.blockIds.contains(id) { moves.remove(block) } } : nil) {
                card(block)
            }
            .scaleEffect(held && !reduceMotion ? 1.02 : 1)
            .shadow(color: Color.black.opacity(held ? 0.18 : 0), radius: 14, x: 0, y: 8)
            .modifier(HoldToMove(enabled: canMove, onBegin: { begin(block) },
                                 onMove: { moved(block, by: $0) }, onEnd: { ended(block, dropped: $0) }))
        } else {
            card(block)
        }
    }

    private struct HoldToMove: ViewModifier {
        let enabled: Bool
        let onBegin: () -> Void
        let onMove: (CGFloat) -> Void
        let onEnd: (Bool) -> Void

        func body(content: Content) -> some View {
            if enabled {
                content.gesture(HoldAndDrag(onBegin: onBegin, onMove: onMove, onEnd: onEnd))
            } else {
                content
            }
        }
    }

    private func begin(_ block: Block) {
        // The other rows' edges as they are now: the held card leaves its own place free.
        var knots: [DayMoves.Knot] = []
        for row in rows {
            guard row.id != block.id, let frame = frames.byId[row.id] else { continue }
            switch row {
            case .now:
                knots.append(DayMoves.Knot(y: frame.midY, time: now))
            case .gap(_, let start, let end):
                knots.append(DayMoves.Knot(y: frame.minY, time: start))
                knots.append(DayMoves.Knot(y: frame.maxY, time: end))
            case .block(let other):
                if other.state == Block.stateNotNeeded { continue }
                if let start = other.start { knots.append(DayMoves.Knot(y: frame.minY, time: start)) }
                if let end = other.end { knots.append(DayMoves.Knot(y: frame.maxY, time: end)) }
            }
        }
        let top = frames.byId[block.id]?.minY ?? 0
        if let start = block.start { knots.append(DayMoves.Knot(y: top, time: start)) }
        finger.distance = 0
        frames.mark = nil
        withAnimation(Motion.press(reduceMotion)) {
            drag = Drag(id: block.id, top: top, knots: knots, landing: block.start)
        }
        Haptics.play(.start)
    }

    private func moved(_ block: Block, by distance: CGFloat) {
        guard let held = drag, held.id == block.id else { return }
        finger.distance = distance
        let landing: Date?
        // Within a few points of where it was held it stays where it is.
        if abs(distance) < 8 {
            frames.mark = nil
            landing = block.start
        } else {
            guard let raw = DayMoves.time(at: held.top + distance, knots: held.knots) else { return }
            let mark = DayMoves.nearestStep(raw)
            if mark == frames.mark { return }
            frames.mark = mark
            landing = moves?.landing(block, raw)
        }
        // Only a new landing redraws the list; the card itself follows `finger`.
        if landing != held.landing {
            drag?.landing = landing
            Haptics.play(.drop)
        }
    }

    private func ended(_ block: Block, dropped: Bool) {
        guard let held = drag, held.id == block.id else { return }
        withAnimation(Motion.settle(reduceMotion)) {
            drag = nil
            finger.distance = 0
            if dropped, let landing = held.landing, landing != block.start { moves?.move(block, landing) }
        }
        if dropped, held.landing == nil { moves?.noRoom(block) }
    }

    // MARK: - Times

    /// "09:50" over "11:20", or "09:50 to 11:20" on one line at accessibility sizes. While the
    /// block is dragged these are the times it would land on.
    @ViewBuilder
    private func times(_ block: Block, palette: Tokens.Palette, inline: Bool) -> some View {
        if let planned = block.start, let end = block.end {
            let held = drag?.id == block.id
            let start = held ? drag?.landing ?? planned : planned
            let stop = start.addingTimeInterval(end.timeIntervalSince(planned))
            let ink = block.isFinished ? palette.muted : palette.ink
            if inline {
                Text("\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(stop))")
                    .scaledFont(Tokens.Text.sm, weight: .bold, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(TimelineLayout.clock(start))
                        .scaledFont(16, weight: .bold, relativeTo: .callout, digits: true)
                        .foregroundStyle(held ? palette.buttonInk : ink)
                        .padding(.horizontal, held ? 6 : 0)
                        .background { if held { Capsule().fill(palette.button).padding(.vertical, -3) } }
                    Text(TimelineLayout.clock(stop))
                        .scaledFont(13, relativeTo: .footnote, digits: true)
                        .foregroundStyle(palette.muted)
                }
                .fixedSize()
                .accessibilityHidden(true)
            }
        }
    }
}

/// Compact / Detailed as one capsule in the tab bar's style: the warm card paper as the track,
/// the cream button colour under the chosen side, which slides across when it changes.
struct DetailSwitch: View {
    let detailed: Bool
    let choose: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumb

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s1) {
            side("Compact", symbol: "list.bullet", on: !detailed, palette: palette) { choose(false) }
            side("Detailed", symbol: "list.bullet.below.rectangle", on: detailed, palette: palette) { choose(true) }
        }
        .padding(4)
        .background(Capsule().fill(palette.paper2))
        .overlay(Capsule().stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How much each block shows")
        .accessibilityIdentifier("today.detail")
    }

    private func side(_ title: String, symbol: String, on: Bool, palette: Tokens.Palette,
                      action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: Tokens.Space.s2) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .lineLimit(1)
            }
            .foregroundStyle(on ? palette.buttonInk : palette.ink)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
            .background {
                if on {
                    Capsule().fill(palette.button)
                        .matchedGeometryEffect(id: "thumb", in: thumb)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.detail.\(title.lowercased())")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Free time worth using: a dashed slot with its times, taller the longer it is. Tapping it offers
/// something to put there.
struct FreeSlot: View {
    let start: Date
    let end: Date
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            HStack(spacing: Tokens.Space.s2) {
                Text("\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
                    .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline, digits: true)
                Text("\(TimelineLayout.durationText(minutes: minutes)) free")
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                Spacer(minLength: 0)
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(palette.muted)
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: FreeSlot.height(minutes: minutes))
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                .strokeBorder(palette.muted.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5])))
            .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Free from \(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
        .accessibilityHint("Adds something here")
        .accessibilityIdentifier("today.free.\(TimelineLayout.clock(start))")
    }

    /// 44 points at 45 minutes up to 88 at 3 hours, so a long gap reads as one without filling the page.
    static func height(minutes: Int) -> CGFloat {
        let part = CGFloat(min(max(minutes - 45, 0), 135)) / 135
        return Tokens.Size.target + part * 44
    }
}

/// Today is over and tomorrow is planned: opens it now.
struct NewDayCard: View {
    let dayTitle: String
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dayTitle)
                    .scaledDisplay(Tokens.Text.xl, digits: false)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("It's ready when you are.")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
            }
            Button("Start new day", action: action)
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("today.newDay")
        }
        .padding(Tokens.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(palette.paper3))
    }
}

/// Under "Your day": how many blocks are left and when the day is yours, as two quiet chips.
struct DaySummaryRow: View {
    let left: Int
    let freeFrom: Date?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Tokens.Space.s2) { chips(palette) }
            VStack(alignment: .leading, spacing: Tokens.Space.s2) { chips(palette) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.summary")
    }

    @ViewBuilder
    private func chips(_ palette: Tokens.Palette) -> some View {
        chip(symbol: "list.bullet", text: left == 1 ? "1 block left" : "\(left) blocks left", palette: palette)
        if let freeFrom {
            chip(symbol: "moon.stars", text: "Free from \(TimelineLayout.clock(freeFrom))", palette: palette)
        }
    }

    private func chip(symbol: String, text: String, palette: Tokens.Palette) -> some View {
        HStack(spacing: Tokens.Space.s1 + 2) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            Text(text)
                .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline, digits: true)
                .lineLimit(1)
        }
        .foregroundStyle(palette.ink)
        .padding(.horizontal, Tokens.Space.s3)
        .padding(.vertical, 6)
        .background(Capsule().fill(palette.ink.opacity(Tokens.Alpha.wash)))
    }
}

/// The now marker in the agenda: the time in a pill where the times sit, a line across, "Now".
struct AgendaNowRow: View {
    let time: String
    let timeWidth: CGFloat?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s2) {
            Text(time)
                .scaledFont(13, weight: .bold, relativeTo: .footnote, digits: true)
                .foregroundStyle(palette.paper)
                .fixedSize()
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .frame(minWidth: timeWidth)
                .background(Capsule().fill(palette.ink))
            Rectangle()
                .fill(palette.ink)
                .frame(height: 2)
            Text("Now")
                .scaledFont(13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(palette.ink)
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel("Now, \(time)")
        .accessibilityIdentifier("today.now")
    }
}

/// The line for a special date, above the timeline.
struct BannerCard: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
            Image(systemName: "sparkles")
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .scaledFont(Tokens.Text.md, weight: .semibold)
        .foregroundStyle(palette.ink)
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.banner")
    }
}

/// "Plan tomorrow": opens the night screen.
struct NightEntryRow: View {
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: "moon.stars")
                    .scaledFont(18, weight: .semibold)
                    .accessibilityHidden(true)
                Text("Plan tomorrow")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .scaledFont(14, weight: .semibold)
                    .foregroundStyle(palette.muted)
            }
            .foregroundStyle(palette.ink)
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2))
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.night")
    }
}

/// No blocks for today.
struct PlanningStub: View {
    let onPlan: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("No plan for today yet")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
            Text("Put the first thing on it, from your boards or your to-dos.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Plan today", action: onPlan)
                .buttonStyle(PillButtonStyle())
                .padding(.top, Tokens.Space.s2)
                .accessibilityIdentifier("today.plan")
        }
        .padding(Tokens.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(palette.paper2))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous)
            .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.planning")
    }
}

/// Captures the server could not sort on its own wait here at any hour.
struct ReviewRow: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        ChoiceRow(title: count == 1 ? "1 thing to sort" : "\(count) things to sort", value: "", symbol: "tray",
                  id: "today.review", action: action)
    }
}

/// "Due": deadlines in the next 3 days, each with a round tick.
struct DueSection: View {
    let deadlines: [Deadline]
    let today: String
    var onTick: (Deadline) -> Void = { _ in }

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            Text("Due")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("today.due")
            ForEach(deadlines, id: \.key) { deadline in
                Button { onTick(deadline) } label: {
                    HStack(spacing: Tokens.Space.s3) {
                        ZStack {
                            Circle()
                                .stroke(palette.ink, lineWidth: 2)
                            if deadline.ticked {
                                Circle()
                                    .fill(palette.ink)
                                Image(systemName: "checkmark")
                                    .scaledFont(11, weight: .bold)
                                    .foregroundStyle(palette.paper)
                            }
                        }
                        .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(deadline.title)
                                .scaledFont(Tokens.Text.md, weight: .semibold)
                                .foregroundStyle(palette.ink)
                            if deadline.due < today && !deadline.ticked {
                                WarningChip(text: TimelineLayout.dueLabel(deadline.due, today: today))
                            } else {
                                Text(TimelineLayout.dueLabel(deadline.due, today: today))
                                    .scaledFont(Tokens.Text.sm)
                                    .foregroundStyle(palette.muted)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("deadline.\(deadline.key)")
                .accessibilityValue(deadline.ticked ? "ticked" : "not ticked")
            }
        }
    }
}

/// A plain card with a heading and a line: the day done, and other quiet states.
struct QuietCard: View {
    let title: String
    let detail: String
    let identifier: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(title)
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
            Text(detail)
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Tokens.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(palette.paper3))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
