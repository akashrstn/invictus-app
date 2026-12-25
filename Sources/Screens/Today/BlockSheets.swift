import SwiftUI

/// The sheets Today opens for one block: another time for it, and what to do with the rest of the
/// day after one ran over. Same head, same buttons, each action one tap.

private struct SheetHead: View {
    let title: String
    let detail: String
    let id: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            Text(title)
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id)
            Text(detail)
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One choice in a sheet: what it does, and what comes of it on the right.
struct ChoiceRow: View {
    let title: String
    let value: String
    let symbol: String
    let id: String
    var enabled = true
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(palette.muted)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Tokens.Space.s2)
                Text(value)
                    .scaledFont(Tokens.Text.md, digits: true)
                    .foregroundStyle(palette.muted)
            }
            .foregroundStyle(palette.ink)
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.vertical, Tokens.Space.s2)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.tabbar, alignment: .leading)
            .card(fill: palette.paper3)
            .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : Tokens.Alpha.disabled)
        .accessibilityIdentifier(id)
    }
}

/// Another time for a block: the next free time, the day after, or a time he picks (which lands on the
/// nearest free time if something is there).
struct RescheduleSheet: View {
    let title: String
    let minutes: Int
    let nextFree: Date?
    /// The day after the block's own: "Tomorrow" from Today, the weekday from Plan tomorrow.
    let nextDay: String
    /// Where a picked time really lands.
    let landing: (Date) -> Date?
    let onMove: (Date) -> Void
    /// Nil: not offered (a daily routine is there tomorrow anyway).
    let onTomorrow: (() -> Void)?
    /// What the ruler runs over: the block's own day, from now on.
    private let ruler: DayMoves.Span
    /// When it is now.
    private let start: Date

    @State private var picked: Date
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(title: String, minutes: Int, start: Date, nextFree: Date?, nextDay: String = "Tomorrow",
         landing: @escaping (Date) -> Date?, onMove: @escaping (Date) -> Void, onTomorrow: (() -> Void)?) {
        self.title = title
        self.minutes = minutes
        self.start = start
        self.nextFree = nextFree
        self.nextDay = nextDay
        self.landing = landing
        self.onMove = onMove
        self.onTomorrow = onTomorrow
        let day = DayKey.key(for: start), now = AppClock.now()
        let from = DayMoves.roundedUp(QuickWhen.earliest(on: day, now: now))
        let to = max(QuickWhen.end(of: day, after: now), from.addingTimeInterval(3600))
        ruler = (from, to)
        _picked = State(initialValue: min(max(nextFree ?? start, from), to))
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let wanted = picked
        let lands = landing(wanted)
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                SheetHead(title: title, detail: "Reschedule, \(TimelineLayout.durationText(minutes: minutes))", id: "screen.reschedule")
                    .padding(.bottom, Tokens.Space.s1)
                // Side by side, or one under the other when the words are too long for that.
                (typeSize > .large ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))) { choices }
                VStack(spacing: Tokens.Space.s2) {
                    Text("Move To")
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline)
                        .foregroundStyle(palette.muted)
                    Text(TimelineLayout.clock(wanted))
                        .font(.system(size: 48, weight: .semibold).monospacedDigit())
                        .tracking(-1.4)
                        .foregroundStyle(palette.ink)
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                        .animation(Motion.press(reduceMotion), value: wanted)
                    TimeRuler(start: ruler.start, end: ruler.end, picked: $picked)
                        .accessibilityIdentifier("reschedule.picker")
                    Text(note(wanted: wanted, lands: lands))
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(palette.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Tokens.Space.s4)
                        .accessibilityIdentifier("reschedule.note")
                }
                .padding(.vertical, Tokens.Space.s4)
                .frame(maxWidth: .infinity)
                .card(RowCorners.outer, fill: palette.paper3)
                Button(lands.map { "Move to \(TimelineLayout.clock($0))" } ?? "Move") {
                    if let lands { onMove(lands) }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(lands == nil || lands == start)
                .accessibilityIdentifier("reschedule.move")
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(palette.paper.ignoresSafeArea())
    }

    /// The times one tap away.
    @ViewBuilder
    private var choices: some View {
        Button(nextFree.map { "Next Free, \(TimelineLayout.clock($0))" } ?? "No Free Time Left") {
            if let nextFree { onMove(nextFree) }
        }
        .buttonStyle(PillButtonStyle(primary: false))
        .disabled(nextFree == nil)
        .accessibilityIdentifier("reschedule.next")
        if let onTomorrow {
            Button(nextDay, action: onTomorrow)
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityHint("The first free time that day")
                .accessibilityIdentifier("reschedule.tomorrow")
        }
    }

    /// What comes of the time on the ruler, said before he presses Move.
    private func note(wanted: Date, lands: Date?) -> String {
        guard let lands else { return "No room left that day." }
        if lands == start { return "That's when it is now." }
        if let moved = QuickWhen.pick.moved(from: wanted, to: lands, now: AppClock.now()) { return moved }
        let end = lands.addingTimeInterval(TimeInterval(minutes * 60))
        return "\(TimelineLayout.clock(lands)) to \(TimelineLayout.clock(end)) is free."
    }
}

/// After a block he ended late: push everything later, move only what is in the way, or choose.
struct RanOverSheet: View {
    let title: String
    let everything: DayPush
    let overlaps: DayPush
    /// Which push; Today works it out again at the tap, as minutes may have gone by.
    let onPush: (DayPush.Reach) -> Void
    let onChoose: () -> Void
    let onLeave: () -> Void
    /// "Essay done" and its Undo: the message at the foot of Today is under this sheet.
    var endedLine: String? = nil
    var onUndo: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                SheetHead(title: "That Ran Over", detail: RanOverSheet.detail(title: title, push: everything), id: "screen.ranOver")
                    .padding(.bottom, Tokens.Space.s1)
                ChoiceRow(title: "Push Everything Back", value: TimelineLayout.durationText(minutes: everything.minutes), symbol: "arrow.down.to.line",
                          id: "ranOver.everything", enabled: !everything.moves.isEmpty && everything.unplaced.isEmpty) {
                    onPush(.everything)
                }
                if overlaps.moves != everything.moves {
                    ChoiceRow(title: "Only Move What's in the Way",
                              value: overlaps.moves.count == 1 ? "1 Block" : "\(overlaps.moves.count) Blocks",
                              symbol: "arrow.turn.down.right", id: "ranOver.overlaps",
                              enabled: !overlaps.moves.isEmpty && overlaps.unplaced.isEmpty) { onPush(.overlapsOnly) }
                }
                ChoiceRow(title: "Let Me Choose", value: "", symbol: "slider.horizontal.3", id: "ranOver.choose", action: onChoose)
                if let last = everything.unplaced.first {
                    Text("\(last) would no longer fit today, so choose what goes.")
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Leave It", action: onLeave)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("ranOver.leave")
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let endedLine {
                ToastLine(text: endedLine, id: "ranOver.toast", actionTitle: "Undo", action: onUndo)
                    .padding(Tokens.Space.s4)
            }
        }
        .background(palette.paper.ignoresSafeArea())
    }

    /// "Dam case study went into Lunch, which is now 20 min late."
    static func detail(title: String, push: DayPush) -> String {
        guard let next = push.moves.first?.title ?? push.unplaced.first else { return title }
        return "\(title) went into \(next), which is now \(TimelineLayout.durationText(minutes: push.minutes).lowercased()) late."
    }
}
