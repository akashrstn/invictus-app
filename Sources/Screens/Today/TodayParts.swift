import SwiftUI
import SwiftData

/// The day as an agenda: each block's start and end in a column on the left, its card on the
/// right, a quiet "1 h 5 free" line where 15 minutes or more are free, and a Now line (the time
/// in a pill) just before the first block that starts after now. Cards hug their content, so a
/// long title wraps instead of being cut, and an opened card simply pushes the rest down.
struct AgendaList<Card: View>: View {
    let blocks: [Block]
    let now: Date
    let card: (Block) -> Card

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var timeWidth: CGFloat = 52

    init(blocks: [Block], now: Date, @ViewBuilder card: @escaping (Block) -> Card) {
        self.blocks = blocks
        self.now = now
        self.card = card
    }

    enum Row: Identifiable {
        case now
        case gap(id: String, minutes: Int)
        case block(Block)

        var id: String {
            switch self {
            case .now: return "now"
            case .gap(let id, _): return "gap-\(id)"
            case .block(let block): return block.id
            }
        }
    }

    /// The rows in order: a Now line before the first block that starts after now, a free-time
    /// line where 15 minutes or more are free (gaps under that are not worth a line), each block.
    static func rows(_ blocks: [Block], now: Date) -> [Row] {
        var out: [Row] = []
        var previousEnd: Date?
        var placedNow = false
        for block in blocks {
            if !placedNow, let start = block.start, start > now {
                out.append(.now)
                placedNow = true
            } else if let previousEnd, let start = block.start {
                let free = Int((start.timeIntervalSince(previousEnd) / 60).rounded())
                if free >= 15 { out.append(.gap(id: block.id, minutes: free)) }
            }
            out.append(.block(block))
            previousEnd = block.end ?? previousEnd
        }
        return out
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let stacked = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            ForEach(AgendaList.rows(blocks, now: now)) { row in
                switch row {
                case .now:
                    AgendaNowRow(time: TimelineLayout.clock(now), timeWidth: stacked ? nil : timeWidth)
                case .gap(_, let minutes):
                    FreeTimePill(minutes: minutes)
                        .padding(.leading, stacked ? 0 : timeWidth + Tokens.Space.s3)
                case .block(let block):
                    // Each row keeps its full height: a card is never squeezed to fit a
                    // tight proposal (a snapshot frame, a sheet), it pushes the rest down.
                    Group {
                        if stacked {
                            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                                times(block, palette: palette, inline: true)
                                card(block)
                            }
                        } else {
                            HStack(alignment: .top, spacing: Tokens.Space.s3) {
                                times(block, palette: palette, inline: false)
                                    .frame(width: timeWidth, alignment: .trailing)
                                    .padding(.top, 15)
                                card(block)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// "09:50" over "11:20", or "09:50 to 11:20" on one line at accessibility sizes.
    @ViewBuilder
    private func times(_ block: Block, palette: Tokens.Palette, inline: Bool) -> some View {
        if let start = block.start, let end = block.end {
            let ink = block.isFinished ? palette.muted : palette.ink
            if inline {
                Text("\(TimelineLayout.clock(start)) to \(TimelineLayout.clock(end))")
                    .scaledFont(Tokens.Text.sm, weight: .bold, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(TimelineLayout.clock(start))
                        .scaledFont(16, weight: .bold, relativeTo: .callout, digits: true)
                        .foregroundStyle(ink)
                    Text(TimelineLayout.clock(end))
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
            withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) { action() }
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

/// Free time between blocks: a soft capsule with a cup, "1 h 10 free", so a break reads as
/// something to look forward to rather than a hole in the list.
struct FreeTimePill: View {
    let minutes: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s1 + 2) {
            Image(systemName: "cup.and.saucer")
                .font(.system(size: 13, weight: .semibold))
                .accessibilityHidden(true)
            Text("\(TimelineLayout.durationText(minutes: minutes)) free")
                .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline, digits: true)
        }
        .foregroundStyle(Tokens.Area.interests.mix(with: palette.ink, by: 0.35))
        .padding(.horizontal, Tokens.Space.s3)
        .padding(.vertical, 6)
        .background(Capsule().fill(Tokens.Area.interests.opacity(Tokens.Alpha.tag)))
        .accessibilityElement(children: .combine)
    }
}

/// Under "Your day": how many blocks are left and when the day is yours, as two quiet chips.
struct DaySummaryRow: View {
    let left: Int
    let freeFrom: Date?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s2) {
            chip(symbol: "list.bullet", text: left == 1 ? "1 block left" : "\(left) blocks left", palette: palette)
            if let freeFrom {
                chip(symbol: "moon.stars", text: "Free from \(TimelineLayout.clock(freeFrom))", palette: palette)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.summary")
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

/// No blocks for today: the planning sheet, a stub until planning comes to the phone.
struct PlanningStub: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("No plan for today yet")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
            Text("Plan in a chat")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
        }
        .padding(Tokens.Space.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(palette.paper2))
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous)
            .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.planning")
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
                            Text(TimelineLayout.dueLabel(deadline.due, today: today))
                                .scaledFont(Tokens.Text.sm)
                                .foregroundStyle(palette.muted)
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
