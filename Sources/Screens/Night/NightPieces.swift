import SwiftData
import SwiftUI

/// When he gets up and goes to bed on the planned day: two tiles that a tap opens into wheels. Shut,
/// they scroll with the page; wheels that were always open took a scroll for a spin and changed his
/// bedtime. Open, a tap on a wheel's name gives the finer picker, with its 5 minute steps.
struct NightTimes: View {
    let day: String
    @Environment(AppModel.self) private var model
    @Query private var rows: [DaySetting]
    @Query private var settings: [Setting]
    @State private var editing: ActionDraft.DayTimeField?
    @State private var isOpen = false
    /// A pair that cannot be (asleep before he is up): said, and the wheel goes back.
    @State private var problem: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let book = DayTimes(rows: rows, settings: settings)
        let palette = Tokens.Palette.for(scheme)
        if book.isSupported {
            // The wheels' figures stay one size, so at the largest text he gets the big tiles instead.
            if typeSize.isAccessibilitySize {
                DayTimesCard(day: day)
            } else {
                VStack(spacing: Tokens.Space.s2) {
                    HStack(spacing: Tokens.Space.s2) {
                        wheel(.wake, book: book, palette: palette)
                        wheel(.sleep, book: book, palette: palette)
                    }
                    HStack(spacing: Tokens.Space.s2) {
                        if let line = problem ?? NightTimes.awake(book, day: day) {
                            Text(line)
                                .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                                .foregroundStyle(problem == nil ? palette.muted : Tokens.warningText(scheme))
                                .contentTransition(.numericText())
                                .accessibilityIdentifier("times.line")
                        }
                        if isOpen {
                            Spacer(minLength: 0)
                            Button("Close") { toggle(false) }
                                .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline)
                                .foregroundStyle(palette.ink)
                                .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                                .contentShape(Rectangle())
                                .buttonStyle(PressableStyle())
                                .accessibilityLabel("Close the wheels")
                                .accessibilityIdentifier("times.close")
                        }
                    }
                    .padding(.horizontal, Tokens.Space.s2)
                    .frame(maxWidth: .infinity)
                }
                .modifier(EditsDayTime(day: day, now: AppClock.now(), book: book, editing: $editing))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("times.card")
            }
        }
    }

    private func wheel(_ field: ActionDraft.DayTimeField, book: DayTimes, palette: Tokens.Palette) -> some View {
        let time = field == .wake ? book.wake(day) : book.sleep(day)
        let values = NightTimes.values(field, including: time)
        let index = values.firstIndex(of: time ?? (field == .wake ? NightPlan.defaultWake : NightPlan.defaultSleep)) ?? 0
        return VStack(spacing: 0) {
            Button { if isOpen { editing = field } else { toggle(true) } } label: {
                VStack(spacing: 2) {
                    Label(field.title, systemImage: field == .wake ? "sun.max" : "moon")
                        .labelStyle(TightLabelStyle())
                        .scaledFont(15, relativeTo: .subheadline)
                        .foregroundStyle(palette.muted)
                    if !isOpen {
                        Text(time ?? "Set")
                            .font(.system(size: 30, weight: .semibold).monospacedDigit())
                            .tracking(-0.8)
                            .foregroundStyle(palette.ink)
                            .contentTransition(.numericText())
                            .transition(.opacity)
                    }
                }
                .padding(.vertical, isOpen ? 0 : Tokens.Space.s3)
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .modifier(TimeControlLabels(field: field, time: time))
            if isOpen {
                StepWheel(title: field.title, values: values, index: index, id: "times.\(field.key).wheel") { set(field, to: values[$0], book: book) }
                    .padding(.bottom, Tokens.Space.s2)
                    .transition(.opacity)
            }
        }
        .card(RowCorners.outer, fill: palette.paper3)
    }

    private func toggle(_ open: Bool) {
        Haptics.play(.drop)
        withAnimation(Motion.settle(reduceMotion)) {
            isOpen = open
            problem = nil
        }
    }

    /// Every quarter of an hour in the order a day runs, and the time it has now if that is between two.
    static func values(_ field: ActionDraft.DayTimeField, including time: String?) -> [String] {
        // A day starts at 04:00. Bedtimes run through midnight, so 23:45 and 00:00 sit side by side.
        let first = field == .wake ? 4 * 60 : 18 * 60
        let count = field == .wake ? 20 * 4 : 10 * 4
        var minutes = (0..<count).map { first + $0 * 15 }
        if let own = DayTimes.minutes(time) {
            let along = own < first ? own + 24 * 60 : own
            if !minutes.contains(along) { minutes.append(along) }
        }
        return minutes.sorted().map { DayTimes.text($0 % (24 * 60)) }
    }

    static func awake(_ book: DayTimes, day: String) -> String? {
        guard let up = book.wakeDate(day), let bed = book.sleepDate(day), bed > up else { return nil }
        return "\(DayTimes.lengthText(Int(bed.timeIntervalSince(up) / 60))) awake"
    }

    private func set(_ field: ActionDraft.DayTimeField, to time: String, book: DayTimes) -> Bool {
        let wake = field == .wake ? time : book.wake(day), sleep = field == .sleep ? time : book.sleep(day)
        if let wrong = DayTimes.problem(wake: wake, sleep: sleep) {
            problem = wrong
            Haptics.play(.error)
            return false
        }
        problem = nil
        // Back on the time it already has: nothing to save.
        if time == (field == .wake ? book.wake(day) : book.sleep(day)) { return true }
        model.setDayTimes([field: time], day: day, line: "\(field.title) set to \(time)")
        return true
    }
}

/// What is left over from today, one card at a time on a small pile: fling it right to take it to the
/// planned day, left when it is not needed. Two buttons under it do the same.
struct LeftOverDeck: View {
    let items: [NightPlan.Past]
    /// "Thursday": where a card goes on the right.
    let nextDay: String
    let onCarry: (NightPlan.Past) -> Void
    let onDrop: (NightPlan.Past) -> Void

    @State private var moved: CGSize = .zero
    @State private var leaving = false
    @State private var width: CGFloat = 360
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let far: CGFloat = 96

    var body: some View {
        if let top = items.first {
            let palette = Tokens.Palette.for(scheme)
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                HStack(alignment: .firstTextBaseline) {
                    NightHeading(text: "Left from today", id: "night.left")
                    Spacer(minLength: Tokens.Space.s2)
                    Text("\(items.count) to go through")
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(palette.muted)
                        .contentTransition(.numericText(countsDown: true))
                }
                pile(top, palette: palette)
                let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2))
                    : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
                row {
                    Button { fling(top, right: false) } label: { Label("Not needed", systemImage: "xmark") }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityLabel("Not needed: \(top.title)")
                        .accessibilityIdentifier("night.left.drop")
                    Button { fling(top, right: true) } label: { Label(nextDay, systemImage: "arrow.right") }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityLabel("Take to \(nextDay): \(top.title)")
                        .accessibilityIdentifier("night.left.carry")
                }
                .labelStyle(TightLabelStyle())
            }
        }
    }

    private func pile(_ top: NightPlan.Past, palette: Tokens.Palette) -> some View {
        let share = min(abs(moved.width) / LeftOverDeck.far, 1)
        return ZStack {
            // The next ones show as edges under it, and come up as it goes.
            ForEach(Array(items.dropFirst().prefix(2).enumerated().reversed()), id: \.element.id) { item in
                let depth = CGFloat(item.offset + 1) - (item.offset == 0 ? share : 0)
                face(item.element, palette: palette)
                    .scaleEffect(1 - 0.045 * depth)
                    .offset(y: 9 * depth)
                    .opacity(1 - 0.25 * Double(depth))
                    .accessibilityHidden(true)
            }
            face(top, palette: palette)
                .overlay(alignment: moved.width > 0 ? .leading : .trailing) {
                    Text(moved.width > 0 ? nextDay : "Not needed")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(palette.buttonInk)
                        .padding(.horizontal, Tokens.Space.s3)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(palette.button))
                        .padding(Tokens.Space.s3)
                        .opacity(Double(share))
                        .accessibilityHidden(true)
                }
                .offset(moved)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(moved.width) / 26), anchor: .bottom)
                .gesture(SidewaysPan(onChange: { if !leaving { moved = CGSize(width: $0, height: 0) } }, onEnd: { ended(top, $0, $1) }))
                .id(top.id)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("night.left.top")
        }
        .padding(.bottom, items.count > 1 ? 14 : 0)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func face(_ item: NightPlan.Past, palette: Tokens.Palette) -> some View {
        let area = Block.areaFor(kind: item.kind, linkType: nil)
        return HStack(spacing: Tokens.Space.s3) {
            AreaTile(symbol: Block.symbol(title: item.title, kind: item.kind, linkType: nil), area: area,
                     onFill: area != .neutral)
            Text(item.title)
                .scaledFont(Tokens.Text.md, weight: .medium)
                .foregroundStyle(area.ink(palette))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: RowCorners.outer, style: .continuous).fill(area.fill(palette)))
    }

    private func ended(_ item: NightPlan.Past, _ distance: CGFloat, _ speed: CGFloat) {
        guard !leaving else { return }
        switch SwipeRule.outcome(distance: distance, speed: speed, right: true, left: true) {
        case .right: fling(item, right: true)
        case .left: fling(item, right: false)
        case .none: withAnimation(Motion.settle(reduceMotion)) { moved = .zero }
        }
    }

    private func fling(_ item: NightPlan.Past, right: Bool) {
        guard !leaving else { return }
        leaving = true
        withAnimation(reduceMotion ? Motion.fade : .easeOut(duration: 0.24)) {
            moved = CGSize(width: (right ? 1 : -1) * (width + 80), height: 0)
        } completion: {
            // A sync can take it off the pile while it flies.
            if items.contains(where: { $0.id == item.id }) {
                if right { onCarry(item) } else { onDrop(item) }
            }
            moved = .zero
            leaving = false
        }
    }
}

/// What waits on the boards, along the foot of the screen: a tap puts one in the first free time, its
/// clock picks another.
struct NightTray: View {
    let rows: [NightRow]
    let onPlace: (NightRow) -> Void
    let onTime: (NightRow) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            NightHeading(text: "From your boards", id: "night.chunks")
                .padding(.horizontal, Tokens.Space.s4)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Tokens.Space.s2) {
                    ForEach(rows) { row in
                        card(row, palette: palette)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, Tokens.Space.s4)
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("night.tray")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func card(_ row: NightRow, palette: Tokens.Palette) -> some View {
        let area = row.area
        return HStack(alignment: .top, spacing: 0) {
            Button { onPlace(row) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .scaledFont(16, weight: .medium, relativeTo: .callout)
                        .foregroundStyle(area.ink(palette))
                        .lineLimit(2, reservesSpace: true)
                    Text(row.line)
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(area == .neutral ? palette.muted : area.ink(palette))
                        .lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .padding(.leading, 14)
                .padding(.vertical, Tokens.Space.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(row.title)
            .accessibilityValue(row.line)
            .accessibilityHint("Puts it in the first free time")
            .accessibilityIdentifier("night.\(row.id)")
            Button { onTime(row) } label: {
                Image(systemName: "clock")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(area.ink(palette))
                    .frame(width: Tokens.Size.target, height: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Pick a time for \(row.title)")
            .accessibilityIdentifier("night.\(row.id).time")
        }
        .frame(width: 236)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(area.fill(palette)))
    }
}
