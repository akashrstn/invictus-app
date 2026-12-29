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

/// The day as an agenda: blocks as rows that sit together in groups, a dashed slot where 45 minutes or more are free, and a Now line (the time in a pill)
/// just before the first block that starts after now. Cards hug their content, so a long title
/// wraps instead of being cut, and an opened card simply pushes the rest down. A card swipes
/// right to reschedule and left for not needed; held, it can be dragged to another time, with
/// the time it will land on in it.
struct AgendaList<Card: View>: View {
    let blocks: [Block]
    let now: Date
    /// The block the Now card shows: left out of the list, but its time is not free.
    let hiddenId: String?
    /// Free time before the first block counts from here; nil: from now.
    let freeFrom: Date?
    /// Free time after the last block counts to here; nil: none is offered.
    let freeUntil: Date?
    /// When the timer that runs now ends: the time up to then is not free, wherever its block was planned.
    let timerEnd: Date?
    let moves: AgendaMoves?
    let card: (Block) -> Card

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot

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
    /// Just let go: it stays above its neighbours until it has landed.
    @State private var landingId: String?
    @State private var finger = DragOffset()
    @State private var frames = Frames()

    init(blocks: [Block], now: Date, hiddenId: String? = nil, freeFrom: Date? = nil,
         freeUntil: Date? = nil, timerEnd: Date? = nil, moves: AgendaMoves? = nil,
         @ViewBuilder card: @escaping (Block) -> Card) {
        self.blocks = blocks
        self.now = now
        self.hiddenId = hiddenId
        self.freeFrom = freeFrom
        self.freeUntil = freeUntil
        self.timerEnd = timerEnd
        self.moves = moves
        self.card = card
    }

    enum Row: Identifiable {
        case now
        case gap(id: String, start: Date, end: Date)
        case block(Block)

        var isBlock: Bool {
            if case .block = self { return true }
            return false
        }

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
                     freeUntil: Date? = nil, timerEnd: Date? = nil) -> [Row] {
        var out: [Row] = []
        var busyUntil: Date? = freeFrom
        if let timerEnd, timerEnd > now { busyUntil = max(freeFrom ?? timerEnd, timerEnd) }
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
        AgendaList.rows(blocks, now: now, hiddenId: hiddenId, freeFrom: freeFrom, freeUntil: freeUntil,
                        timerEnd: timerEnd)
    }

    var body: some View {
        let rows = self.rows
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { item in
                let row = item.element
                // Two blocks with nothing between them belong together: one outline, a sliver apart.
                let joinsAbove = item.offset > 0 && row.isBlock && rows[item.offset - 1].isBlock
                let joinsBelow = item.offset + 1 < rows.count && row.isBlock && rows[item.offset + 1].isBlock
                rowView(row)
                    .environment(\.rowCorners, RowCorners(top: joinsAbove ? RowCorners.inner : RowCorners.outer,
                                                         bottom: joinsBelow ? RowCorners.inner : RowCorners.outer))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(AgendaList.space)) } action: { frame in
                        frames.byId[row.id] = frame
                    }
                    .modifier(HeldOffset(finger: finger, held: drag?.id == row.id))
                    .zIndex(drag?.id == row.id || landingId == row.id ? 1 : 0)
                    .padding(.top, item.offset == 0 ? 0 : (joinsAbove ? 2 : Tokens.Space.s2))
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
    private func rowView(_ row: Row) -> some View {
        switch row {
        case .now:
            AgendaNowRow(time: TimelineLayout.clock(now))
        case .gap(_, let start, let end):
            FreeSlot(start: start, end: end) { moves?.fill(start, end) }
        case .block(let block):
            // Each row keeps its full height: a card is never squeezed to fit a tight proposal
            // (a snapshot frame, a sheet), it pushes the rest down.
            touchable(block)
                .environment(\.landingStart, drag?.id == block.id ? drag?.landing : nil)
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
            .scaleEffect(held && !reduceMotion ? 1.03 : 1)
            .shadow(color: Color.black.opacity(held ? 0.35 : 0), radius: held ? 18 : 0, x: 0, y: held ? 10 : 0)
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
        landingId = held.id
        withAnimation(Motion.settle(reduceMotion)) {
            drag = nil
            finger.distance = 0
            if dropped, let landing = held.landing, landing != block.start { moves?.move(block, landing) }
        } completion: {
            if landingId == held.id { landingId = nil }
        }
        if dropped, held.landing == nil { moves?.noRoom(block) }
    }
}

/// Compact / Detailed as two small icons in one capsule beside the heading, the chosen one on a
/// thumb that glides across when it changes.
struct DetailSwitch: View {
    let detailed: Bool
    let choose: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumb

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: 0) {
            side("Compact", symbol: "list.bullet", on: !detailed, palette: palette) { choose(false) }
            side("Detailed", symbol: "list.bullet.below.rectangle", on: detailed, palette: palette) { choose(true) }
        }
        .padding(3)
        .card(Tokens.Radius.pill, fill: palette.paper3)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(Motion.settle(reduceMotion), value: detailed)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How much each block shows")
        .accessibilityIdentifier("today.detail")
    }

    private func side(_ title: String, symbol: String, on: Bool, palette: Tokens.Palette,
                      action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(on ? palette.ink : palette.muted)
                .frame(width: 44, height: 34)
                .background {
                    if on {
                        Capsule().fill(palette.neutral)
                            .modifier(Glides(id: "thumb", in: thumb))
                    }
                }
                // The touch area is taller than the capsule.
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .padding(.vertical, -5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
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
                Text("\(TimelineLayout.durationText(minutes: minutes)) Free")
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                Spacer(minLength: 0)
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(palette.muted)
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: FreeSlot.height(minutes: minutes))
            .overlay(RoundedRectangle(cornerRadius: RowCorners.outer, style: .continuous)
                .strokeBorder(palette.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 5])))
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
            Button("Start New Day", action: action)
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("today.newDay")
        }
        .padding(Tokens.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(Tokens.Radius.sheet, fill: palette.paper3)
    }
}

/// The now marker in the agenda: the time in a pill, a line across, "Now".
struct AgendaNowRow: View {
    let time: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s2) {
            Text(time)
                .scaledFont(13, weight: .semibold, relativeTo: .footnote, digits: true)
                .foregroundStyle(palette.paper)
                .fixedSize()
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Capsule().fill(palette.ink))
            Rectangle()
                .fill(palette.ink.opacity(0.35))
                .frame(height: 1)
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
        // Context, not the task: larger than this it pushed the Now card off the first screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(palette.ink)
        .padding(Tokens.Space.s4)
        .card(fill: palette.paper3)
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
                AreaTile(symbol: "moon.stars", area: .faith)
                Text("Plan Tomorrow")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .scaledFont(14, weight: .semibold)
                    .foregroundStyle(palette.muted)
            }
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, Tokens.Space.s2)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .card(RowCorners.outer, fill: palette.paper3)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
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
            Text("No Plan for Today Yet")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
            Text("Put the first thing on it, from your boards or your to-dos.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Plan Today", action: onPlan)
                .buttonStyle(PillButtonStyle())
                .padding(.top, Tokens.Space.s2)
                .accessibilityIdentifier("today.plan")
        }
        .padding(Tokens.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(Tokens.Radius.sheet, fill: palette.paper3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.planning")
    }
}

/// Captures the server could not sort on its own wait here at any hour.
struct ReviewRow: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        ChoiceRow(title: count == 1 ? "1 Idea to Sort" : "\(count) Ideas to Sort", value: "", symbol: "tray",
                  id: "today.review", action: action)
    }
}

/// "Due": deadlines in the next 3 days, each with a round tick.
struct DueSection<Row: DueRow>: View {
    let deadlines: [Row]
    let today: String
    /// With the planner's own deadlines each row can also be changed or deleted.
    var onChange: ((Row) -> Void)?
    var onDelete: ((Row) -> Void)?
    var onTick: (Row) -> Void = { _ in }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            Text("Due")
                .scaledFont(Tokens.Text.md, weight: .medium)
                .foregroundStyle(palette.muted)
                .padding(.leading, Tokens.Space.s1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("today.due")
            VStack(spacing: 0) {
                ForEach(deadlines, id: \.key) { deadline in
                    if deadline.key != deadlines.first?.key {
                        RowDivider(leading: Tokens.Space.s4 + 22 + Tokens.Space.s3)
                    }
                    HStack(spacing: 0) {
                        row(deadline, palette)
                        if !isSnapshot, onChange != nil || onDelete != nil { menu(deadline, palette) }
                    }
                }
            }
            .card(RowCorners.outer, fill: palette.paper3)
        }
    }

    private func row(_ deadline: Row, _ palette: Tokens.Palette) -> some View {
        Button { onTick(deadline) } label: {
            HStack(spacing: Tokens.Space.s3) {
                RoundTick(done: deadline.ticked)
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
            .multilineTextAlignment(.leading)
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s3)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("deadline.\(deadline.key)")
        .accessibilityValue(deadline.ticked ? "ticked" : "not ticked")
    }

    private func menu(_ deadline: Row, _ palette: Tokens.Palette) -> some View {
        Menu {
            if let onChange { Button("Change") { onChange(deadline) } }
            if let onDelete { Button("Delete", role: .destructive) { onDelete(deadline) } }
        } label: {
            Image(systemName: "ellipsis")
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.muted)
                .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                .contentShape(Rectangle())
        }
        .padding(.trailing, Tokens.Space.s2)
        .accessibilityLabel("More for \(deadline.title)")
        .accessibilityIdentifier("deadline.\(deadline.key).menu")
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
        .card(Tokens.Radius.sheet, fill: palette.paper3)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
