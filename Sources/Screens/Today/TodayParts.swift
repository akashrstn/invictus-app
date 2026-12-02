import SwiftUI
import SwiftData

/// Width of the rail column on the left of the timeline: hour labels and the line.
private let railWidth: CGFloat = 44

/// The day as a column of segments (the gap before each block, the block, the tail), with the
/// rail beside them: hour labels at true scale, a thin line, and the now marker across the row
/// that "now" falls in. An opened block grows its row and pushes the rest down.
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
        let palette = Tokens.Palette.for(scheme)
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
        .background(alignment: .topLeading) {
            Rectangle()
                .fill(palette.ink.opacity(Tokens.Alpha.tag))
                .frame(width: 1)
                .padding(.leading, railWidth - 3)
                .accessibilityHidden(true)
        }
    }

    private func row<Content: View>(_ segment: TimelineLayout.Segment, height: CGFloat,
                                    hours: [TimelineLayout.HourMark], nowMark: TimelineLayout.Mark?,
                                    @ViewBuilder content: () -> Content) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let labels = hours.filter { $0.mark.segment == segment }
        return HStack(alignment: .top, spacing: Tokens.Space.s2) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: railWidth, height: height)
                ForEach(labels, id: \.label) { hour in
                    Text(hour.label)
                        .font(.system(size: Tokens.Text.xs, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.muted)
                        .fixedSize()
                        .offset(y: max(0, hour.mark.offset - 7))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: railWidth, height: height, alignment: .topLeading)
            content()
        }
        .overlay(alignment: .topLeading) {
            if let nowMark, nowMark.segment == segment {
                NowLine(time: TimelineLayout.clock(now))
                    .padding(.leading, railWidth - 7)
                    .offset(y: nowMark.offset - 4)
            }
        }
    }
}

/// The now marker: a dot on the rail and a line across.
struct NowLine: View {
    let time: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: 0) {
            Circle()
                .fill(palette.ink)
                .frame(width: 8, height: 8)
            Rectangle()
                .fill(palette.ink)
                .frame(height: 2)
        }
        .frame(height: 8)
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
        .font(.system(size: Tokens.Text.md, weight: .semibold))
        .foregroundStyle(palette.ink)
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.banner")
    }
}

/// No blocks for today: the planning sheet, a stub until planning comes to the phone.
struct PlanningStub: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("No plan for today yet")
                .font(.display(Tokens.Text.xl))
                .foregroundStyle(palette.ink)
            Text("Plan in a chat")
                .font(.system(size: Tokens.Text.md))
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
                .font(.display(Tokens.Text.xl))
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
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(palette.paper)
                            }
                        }
                        .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(deadline.title)
                                .font(.system(size: Tokens.Text.md, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            Text(TimelineLayout.dueLabel(deadline.due, today: today))
                                .font(.system(size: Tokens.Text.sm))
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

/// Opened from the foot line. A plain list until the Small tasks screen arrives (task 10).
struct SmallTasksSheet: View {
    let tasks: [SmallTask]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Small tasks")
                .font(.display(Tokens.Text.xl))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.smalltasks")
            if tasks.isEmpty {
                Text("Nothing waiting")
                    .font(.system(size: Tokens.Text.md))
                    .foregroundStyle(palette.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(tasks, id: \.id) { task in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.title)
                                .font(.system(size: Tokens.Text.md, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            Text(task.area)
                                .font(.system(size: Tokens.Text.sm))
                                .foregroundStyle(palette.muted)
                        }
                        .padding(.horizontal, Tokens.Space.s4)
                        .frame(maxWidth: .infinity, minHeight: Tokens.Size.control, alignment: .leading)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
            }
            Spacer(minLength: 0)
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }
}
