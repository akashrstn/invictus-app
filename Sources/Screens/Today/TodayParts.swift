import SwiftUI
import SwiftData

/// Width of the rail column on the left of the timeline: the hour labels and the now pill.
let timelineRailWidth: CGFloat = 48
private let railWidth = timelineRailWidth

/// The day as a column of segments (the gap before each block, the block, the tail), with the
/// rail beside them: hour labels at true scale, a hairline across the day at each hour, and the
/// now marker (the time in a pill, with a line across) in the row that "now" falls in. An opened block grows its row and pushes the rest down.
struct TimelineColumn<Card: View>: View {
    let layout: TimelineLayout
    let now: Date
    let block: (Int) -> Card

    @Environment(\.colorScheme) private var scheme

    init(layout: TimelineLayout, now: Date, @ViewBuilder block: @escaping (Int) -> Card) {
        self.layout = layout
        self.now = now
        self.block = block
    }

    var body: some View {
        let hours = layout.hourMarks()
        let nowMark = layout.position(of: now)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(layout.slots.indices), id: \.self) { index in
                row(.gap(before: index), height: layout.gapHeight(before: index), hours: hours, nowMark: nowMark) {
                    Color.clear.frame(height: layout.gapHeight(before: index))
                }
                row(.block(index), height: layout.slots[index].height, hours: hours, nowMark: nowMark) {
                    block(index)
                }
            }
            row(.tail, height: layout.tailHeight, hours: hours, nowMark: nowMark) {
                Color.clear.frame(height: layout.tailHeight)
            }
        }
    }

    private func row<Content: View>(_ segment: TimelineLayout.Segment, height: CGFloat,
                                    hours: [TimelineLayout.HourMark], nowMark: TimelineLayout.Mark?,
                                    @ViewBuilder content: () -> Content) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let lines = hours.filter { $0.mark.segment == segment }
        let nowOffset: CGFloat? = nowMark.flatMap { $0.segment == segment ? $0.offset : nil }
        // An hour label under the now pill would clash with it, so it steps aside.
        let labels = lines.filter { hour in nowOffset.map { abs(hour.mark.offset - $0) >= 18 } ?? true }
        return HStack(alignment: .top, spacing: Tokens.Space.s2) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: railWidth, height: height)
                ForEach(labels, id: \.label) { hour in
                    Text(hour.label)
                        .scaledFont(13, weight: .semibold, relativeTo: .footnote, digits: true)
                        .foregroundStyle(palette.muted)
                        .fixedSize()
                        .frame(width: railWidth, alignment: .trailing)
                        .offset(y: max(0, hour.mark.offset - 8))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: railWidth, height: height, alignment: .topLeading)
            content()
        }
        // The hour's hairline runs behind the blocks, across the whole day.
        .background(alignment: .topLeading) {
            ForEach(lines, id: \.label) { hour in
                Rectangle()
                    .fill(palette.ink.opacity(Tokens.Alpha.rule))
                    .frame(height: 1)
                    .padding(.leading, railWidth + Tokens.Space.s2)
                    .offset(y: hour.mark.offset)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            if let nowOffset {
                // Over a block card only the pill shows, so no title is struck through.
                NowLine(time: TimelineLayout.clock(now), across: !isBlock(segment))
                    .offset(y: nowOffset - 10)
            }
        }
    }
}

private func isBlock(_ segment: TimelineLayout.Segment) -> Bool {
    if case .block = segment { return true }
    return false
}

/// The now marker: the time in a pill on the rail, and a line across the day (no line over a card).
struct NowLine: View {
    let time: String
    var across = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: 0) {
            Text(time)
                .scaledFont(Tokens.Text.xs, weight: .bold, relativeTo: .caption, digits: true)
                .foregroundStyle(palette.paper)
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(minWidth: railWidth, minHeight: 20)
                .background(Capsule().fill(palette.ink))
                // The pill lives in the rail column, so it stops growing before it covers a card.
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            if across {
                Rectangle()
                    .fill(palette.ink)
                    .frame(height: 2)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(height: 20)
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
