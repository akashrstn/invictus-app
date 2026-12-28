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
                    // Over the open wheels: under them, the message after a spin covered Close.
                    if isOpen { foot(book, palette: palette) }
                    HStack(spacing: Tokens.Space.s2) {
                        wheel(.wake, book: book, palette: palette)
                        wheel(.sleep, book: book, palette: palette)
                    }
                    if !isOpen { foot(book, palette: palette) }
                }
                .modifier(EditsDayTime(day: day, now: AppClock.now(), book: book, editing: $editing))
                // Other times now (the finer picker, a sync): what was said was about the old ones.
                .onChange(of: book) { problem = nil }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("times.card")
            }
        }
    }

    /// How long he is awake, or what is wrong with the times; and Close, while the wheels are out.
    private func foot(_ book: DayTimes, palette: Tokens.Palette) -> some View {
        HStack(spacing: Tokens.Space.s2) {
            if let line = problem ?? NightTimes.awake(book, day: day) {
                Text(line)
                    .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                    .foregroundStyle(problem == nil ? palette.muted : Tokens.warningText(scheme))
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                    .animation(Motion.state(reduceMotion), value: line)
                    .accessibilityIdentifier("times.line")
            }
            if isOpen {
                Spacer(minLength: 0)
                Button("Close") { toggle(false) }
                    .scaledFont(Tokens.Text.sm, weight: .semibold, relativeTo: .subheadline)
                    .foregroundStyle(palette.ink)
                    .buttonStyle(TextButtonStyle())
                    .accessibilityLabel("Close the wheels")
                    .accessibilityIdentifier("times.close")
            }
        }
        .padding(.horizontal, Tokens.Space.s2)
        .frame(maxWidth: .infinity)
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
                            .contentTransition(reduceMotion ? .opacity : .numericText())
                            .transition(.opacity)
                    }
                }
                .padding(.vertical, isOpen ? 0 : Tokens.Space.s3)
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .modifier(TimeControlLabels(field: field, time: time, date: field == .sleep ? book.earlyName(day) : nil))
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
        let awake = "\(DayTimes.lengthText(Int(bed.timeIntervalSince(up) / 60))) Awake"
        return book.earlyName(day).map { "\(awake), Asleep \($0)" } ?? awake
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
        let early = field == .sleep ? DayTimes.earlyName(day: day, sleep: sleep, wake: wake) : nil
        model.setDayTimes([field: time], day: day, line: "\(field.title) Set to \(time)" + (early.map { ", \($0)" } ?? ""))
        return true
    }
}

/// What is left over from today, one card at a time on a small pile: fling it right to take it to the
/// planned day, left when it is not needed. Two buttons under it do the same.
struct LeftOverDeck: View {
    let items: [NightPlan.Past]
    /// "Thursday": where a card goes on the right.
    let nextDay: String
    /// The same as he would say it: "Tomorrow" when it is.
    let nextWord: String
    let onCarry: (NightPlan.Past) -> Void
    let onDrop: (NightPlan.Past) -> Void

    @State private var moved: CGSize = .zero
    @State private var leaving = false
    /// Letting go here would send the top card off.
    @State private var armed = false
    /// With Reduce Motion a card fades where it is.
    @State private var faded = false
    /// Off the pile before the day has caught up, so it is never drawn back in place for a moment.
    @State private var goneId: String?
    @State private var width: CGFloat = 360
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let items = self.items.filter { $0.id != goneId }
        if let top = items.first {
            let palette = Tokens.Palette.for(scheme)
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                HStack(alignment: .firstTextBaseline) {
                    NightHeading(text: "Left from Today", id: "night.left")
                    Spacer(minLength: Tokens.Space.s2)
                    Text("\(items.count) to Go Through")
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(palette.muted)
                        .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                }
                pile(items, palette: palette)
                let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2))
                    : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
                row {
                    Button { fling(top, right: false) } label: { Label("Not Needed", systemImage: "xmark") }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityLabel("Not needed: \(top.title)")
                        .accessibilityIdentifier("night.left.drop")
                    Button { fling(top, right: true) } label: {
                        HStack(spacing: Tokens.Space.s2) {
                            Text(nextWord)
                            Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                        }
                    }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .accessibilityLabel("Take to \(nextDay): \(top.title)")
                        .accessibilityInputLabels([nextWord, nextDay])
                        .accessibilityIdentifier("night.left.carry")
                }
                .labelStyle(TightLabelStyle())
            }
        }
    }

    /// The top card and two behind it as edges. They are one list, so the next card is the same view as
    /// it comes up to the top.
    private func pile(_ items: [NightPlan.Past], palette: Tokens.Palette) -> some View {
        let share = faded ? 1 : min(abs(moved.width) / SwipeRule.distance, 1)
        return ZStack {
            ForEach(Array(items.prefix(3).enumerated().reversed()), id: \.element.id) { item in
                let isTop = item.offset == 0
                let depth = isTop ? 0 : CGFloat(item.offset) - share
                face(item.element, palette: palette)
                    .overlay(alignment: moved.width > 0 ? .leading : .trailing) {
                        if isTop { stamp(moved.width > 0 ? nextWord : "Not Needed", palette: palette).opacity(faded && moved.width == 0 ? 0 : Double(share)) }
                    }
                    .scaleEffect(1 - 0.045 * depth)
                    .offset(x: isTop ? moved.width : 0, y: 9 * depth)
                    .opacity(isTop && faded ? 0 : 1 - 0.25 * Double(depth))
                    .rotationEffect(.degrees(isTop && !reduceMotion ? Double(moved.width) / 26 : 0), anchor: .bottom)
                    .gesture(SidewaysPan(onChange: { if isTop { dragged($0) } }, onEnd: { ended(item.element, $0, $1) }))
                    .allowsHitTesting(isTop)
                    .accessibilityElement(children: .combine)
                    .accessibilityHidden(!isTop)
                    .accessibilityIdentifier(isTop ? "night.left.top" : "night.left.under")
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .padding(.bottom, items.count > 1 ? 14 : 0)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // A sync can take the card from under his finger: the next one starts in the middle.
        .onChange(of: items.first?.id) {
            guard !leaving else { return }
            moved = .zero
            armed = false
        }
    }

    private func stamp(_ word: String, palette: Tokens.Palette) -> some View {
        Text(word)
            .scaledFont(Tokens.Text.sm, weight: .semibold)
            .foregroundStyle(palette.buttonInk)
            .padding(.horizontal, Tokens.Space.s3)
            .padding(.vertical, 6)
            .background(Capsule().fill(palette.button))
            .padding(Tokens.Space.s3)
            .accessibilityHidden(true)
    }

    private func face(_ item: NightPlan.Past, palette: Tokens.Palette) -> some View {
        let area = Block.areaFor(kind: item.kind, linkType: nil, board: item.board)
        return HStack(spacing: Tokens.Space.s3) {
            AreaTile(symbol: Block.symbol(title: item.title, kind: item.kind, linkType: nil), area: area,
                     onFill: area != .neutral)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .scaledFont(Tokens.Text.md, weight: .medium)
                    .foregroundStyle(area.ink(palette))
                    .lineLimit(3)
                if item.minutes > 0 {
                    Text("\(item.place ?? BlockCard.kindWord(item.kind)) · \(TimelineLayout.durationText(minutes: item.minutes))")
                        .scaledFont(Tokens.Text.sm, relativeTo: .subheadline, digits: true)
                        .foregroundStyle(area == .neutral ? palette.muted : area.ink(palette))
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: RowCorners.outer, style: .continuous).fill(area.fill(palette)))
    }

    private func dragged(_ distance: CGFloat) {
        guard !leaving else { return }
        moved = CGSize(width: distance, height: 0)
        let counts = abs(distance) >= SwipeRule.distance
        if counts != armed {
            armed = counts
            if counts { Haptics.play(.drop) }
        }
    }

    private func ended(_ item: NightPlan.Past, _ distance: CGFloat, _ speed: CGFloat) {
        guard !leaving else { return }
        switch SwipeRule.outcome(distance: distance, speed: speed, right: true, left: true) {
        case .right: fling(item, right: true, speed: speed)
        case .left: fling(item, right: false, speed: -speed)
        case .none:
            armed = false
            withAnimation(Motion.settle(reduceMotion)) { moved = .zero }
        }
    }

    /// `speed` is the finger's, the way the card goes: it carries on at that.
    private func fling(_ item: NightPlan.Past, right: Bool, speed: CGFloat = 0) {
        guard !leaving else { return }
        leaving = true
        let end = width + 80
        let flight: Animation = reduceMotion ? Motion.fade
            : .interpolatingSpring(duration: 0.3, bounce: 0, initialVelocity: Motion.relativeSpeed(speed, distance: end - abs(moved.width)))
        withAnimation(flight) {
            if reduceMotion { faded = true } else { moved = CGSize(width: right ? end : -end, height: 0) }
        } completion: {
            withAnimation(Motion.settle(reduceMotion)) { goneId = item.id }
            moved = .zero
            faded = false
            armed = false
            leaving = false
            // A sync can take it off the pile while it flies.
            if items.contains(where: { $0.id == item.id }) {
                if right { onCarry(item) } else { onDrop(item) }
            }
            // Still there (it was turned down, or he undid it): back on the pile.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                if goneId == item.id { withAnimation(Motion.state(reduceMotion)) { goneId = nil } }
            }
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
            NightHeading(text: "From Your Boards", id: "night.chunks")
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
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(area.fill(palette)))
    }
}
