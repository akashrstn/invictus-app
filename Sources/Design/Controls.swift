import SwiftUI

// The controls he moves with a finger: a wheel that spins and settles, a ruler he drags a time or a
// number along, and a slide that confirms. All of them follow the finger, tick once a step and land on a step.

/// A drag along a row of steps: the position under the finger, and where it lands when let go.
enum StepDrag {
    /// Past either end it gives a little and comes back.
    static func position(_ raw: Double, last: Int) -> Double {
        if raw < 0 { return raw * 0.25 }
        let end = Double(last)
        return raw > end ? end + (raw - end) * 0.25 : raw
    }

    static func landing(_ raw: Double, last: Int) -> Int { min(max(Int(raw.rounded()), 0), max(last, 0)) }

    /// How long it coasts to a step this many steps away: a short spin stops soon, a long one runs on.
    static func coast(steps: Double) -> Double { min(max(abs(steps).squareRoot() * 0.3 + 0.24, 0.28), 1.7) }
}

/// Where a wheel or ruler is on the screen right now. While it coasts, its state already holds the end.
private final class Shown { var position: Double? }

/// A wheel of times. It spins with the finger, keeps its speed and settles on a row.
struct StepWheel: View {
    let title: String
    let values: [String]
    let index: Int
    let id: String
    /// Where it came to rest after a spin. False: that cannot be, and the wheel goes back.
    let onSettle: (Int) -> Bool

    @State private var position: Double
    @State private var from: Double?
    /// Let go and still turning: it ticks on by itself. Numbered, so an old spin's end leaves a new one alone.
    @State private var coasting: Int?
    @State private var spins = 0
    @State private var shown = Shown()
    @GestureState private var isHeld = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let row: CGFloat = 36

    init(title: String, values: [String], index: Int, id: String, onSettle: @escaping (Int) -> Bool) {
        self.title = title
        self.values = values
        self.index = index
        self.id = id
        self.onSettle = onSettle
        _position = State(initialValue: Double(index))
    }

    var body: some View {
        WheelFace(values: values, position: position, shown: shown, ticks: coasting != nil && from == nil && !reduceMotion)
            .frame(maxWidth: .infinity)
            .frame(height: StepWheel.row * 4.6)
            .clipped()
            .contentShape(Rectangle())
            .highPriorityGesture(drag)
            .onChange(of: index) { _, new in
                guard from == nil, Int(position.rounded()) != new else { return }
                withAnimation(Motion.settle(reduceMotion)) { position = Double(new) }
            }
            // A row came or went (a time between two quarters): the same time has another place.
            .onChange(of: values) {
                guard from == nil else { return }
                // Saved while it still turns: it settles on there rather than jumping.
                if coasting == nil { position = Double(index) } else { withAnimation(Motion.settle(reduceMotion)) { position = Double(index) } }
            }
            .onChange(of: isHeld) { _, held in
                // The drag was taken away (a scroll, a call): no end was reported, so nothing is set.
                if !held, from != nil {
                    from = nil
                    withAnimation(Motion.settle(reduceMotion)) { position = Double(index) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(values.indices.contains(index) ? values[index] : "")
            .accessibilityIdentifier(id)
            .accessibilityAdjustableAction { direction in
                let next = StepDrag.landing(Double(index) + (direction == .increment ? 1 : -1), last: values.count - 1)
                if next != index { _ = onSettle(next) }
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { touch in
                let start = from ?? caught()
                from = start
                move(to: start - Double(touch.translation.height / StepWheel.row))
            }
            .onEnded { touch in
                let start = from ?? position
                from = nil
                let target = StepDrag.landing(start - Double(touch.predictedEndTranslation.height / StepWheel.row), last: values.count - 1)
                spins += 1
                let spin = spins
                coasting = spin
                let fits = onSettle(target)
                withAnimation(reduceMotion ? Motion.fade : .spring(duration: StepDrag.coast(steps: Double(target) - position), bounce: 0.1)) {
                    position = Double(target)
                } completion: {
                    // Caught again on its way.
                    guard from == nil, coasting == spin else { return }
                    coasting = nil
                    if !fits { withAnimation(Motion.settle(reduceMotion)) { position = Double(index) } }
                }
            }
    }

    /// Stopped by his finger: it stays where it was on the screen, not where it was going.
    private func caught() -> Double {
        let at = coasting == nil ? position : shown.position ?? position
        coasting = nil
        return at
    }

    private func move(to raw: Double) {
        let next = StepDrag.position(raw, last: values.count - 1)
        if next.rounded() != position.rounded() { Haptics.play(.drop) }
        position = next
    }
}

private struct WheelFace: View, Animatable {
    let values: [String]
    var position: Double
    let shown: Shown
    let ticks: Bool
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let _ = { shown.position = position }()
        let palette = Tokens.Palette.for(scheme)
        let middle = Int(position.rounded())
        let first = max(0, middle - 3)
        let rows = Array(first..<max(first, min(values.count, middle + 4)))
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.neutral)
                .frame(height: StepWheel.row)
                .padding(.horizontal, Tokens.Space.s2)
            // Every sum with its type written out: Xcode 26.6 gave up on them in one expression.
            ForEach(rows, id: \.self) { index in
                let away: Double = Double(index) - position
                let isPicked: Bool = abs(away) < 0.5
                let strength: Double = isPicked ? 1 : max(0, 0.62 - (abs(away) - 0.5) * 0.2)
                let drop: Double = 96 * sin(away * 21 * Double.pi / 180)
                Text(values[index])
                    .font(.system(size: 20, weight: isPicked ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(palette.ink)
                    .opacity(strength)
                    // Rows lie on a drum: they tip away and close up towards its edge.
                    .rotation3DEffect(.degrees(-away * 21), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
                    .offset(y: drop)
            }
        }
        .onChange(of: middle) { if ticks { Haptics.play(.drop) } }
    }
}

/// A row of minute marks under a fixed needle. Drag it to a time; it lands on a 5 minute mark.
struct TimeRuler: View {
    let start: Date
    /// How many 5 minute steps after `start` it reaches.
    let steps: Int
    @Binding var picked: Date

    @State private var position: Double
    @State private var from: Double?
    /// Let go and still turning: it ticks on by itself. Numbered, so an old spin's end leaves a new one alone.
    @State private var coasting: Int?
    @State private var spins = 0
    @State private var shown = Shown()
    @GestureState private var isHeld = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let gap: CGFloat = 11
    static let step: TimeInterval = 300

    init(start: Date, end: Date, picked: Binding<Date>) {
        self.start = start
        steps = max(Int(end.timeIntervalSince(start) / TimeRuler.step), 1)
        _picked = picked
        _position = State(initialValue: picked.wrappedValue.timeIntervalSince(start) / TimeRuler.step)
    }

    var body: some View {
        RulerFace(start: start, steps: steps, position: position, shown: shown, gap: TimeRuler.gap, ticks: coasting != nil && from == nil && !reduceMotion)
            .frame(height: 64)
            .contentShape(Rectangle())
            .highPriorityGesture(drag)
            .onChange(of: picked) { _, new in
                let at = new.timeIntervalSince(start) / TimeRuler.step
                guard from == nil, at.rounded() != position.rounded() else { return }
                withAnimation(Motion.settle(reduceMotion)) { position = at }
            }
            // Its first mark moves on with the clock; the needle stays on his time.
            .onChange(of: start) { if from == nil { position = picked.timeIntervalSince(start) / TimeRuler.step } }
            .onChange(of: isHeld) { _, held in
                if !held, from != nil {
                    from = nil
                    withAnimation(Motion.settle(reduceMotion)) { position = picked.timeIntervalSince(start) / TimeRuler.step }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Time")
            .accessibilityValue(TimelineLayout.clock(picked))
            .accessibilityAdjustableAction { direction in
                set(StepDrag.landing(position + (direction == .increment ? 1 : -1), last: steps))
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { touch in
                let begun = from ?? caught()
                from = begun
                let next = StepDrag.position(begun - Double(touch.translation.width / TimeRuler.gap), last: steps)
                if next.rounded() != position.rounded() { Haptics.play(.drop) }
                position = next
                set(StepDrag.landing(next, last: steps))
            }
            .onEnded { touch in
                let begun = from ?? position
                let target = StepDrag.landing(begun - Double(touch.predictedEndTranslation.width / TimeRuler.gap), last: steps)
                from = nil
                spins += 1
                let spin = spins
                coasting = spin
                withAnimation(reduceMotion ? Motion.fade : .spring(duration: StepDrag.coast(steps: Double(target) - position), bounce: 0.1)) {
                    position = Double(target)
                } completion: {
                    if coasting == spin { coasting = nil }
                }
                set(target)
            }
    }

    /// Stopped by his finger: it stays where it was on the screen, not where it was going.
    private func caught() -> Double {
        let at = coasting == nil ? position : shown.position ?? position
        coasting = nil
        return at
    }

    private func set(_ index: Int) {
        let time = start.addingTimeInterval(TimeRuler.step * Double(index))
        if time != picked { picked = time }
    }
}

private struct RulerFace: View, Animatable {
    let start: Date
    let steps: Int
    var position: Double
    let shown: Shown
    let gap: CGFloat
    let ticks: Bool
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let _ = { shown.position = position }()
        let palette = Tokens.Palette.for(scheme)
        Canvas { context, size in
            let middle = size.width / 2
            let reach = Int(middle / gap) + 6
            let near = Int(position.rounded())
            for index in max(0, near - reach)...max(max(0, near - reach), min(steps, near + reach)) {
                let x = middle + CGFloat(Double(index) - position) * gap
                let time = start.addingTimeInterval(TimeRuler.step * Double(index))
                let minute = DayKey.calendar.component(.minute, from: time)
                let away = Double(index) - position
                // Marks stand up as they pass the needle, and fade towards the edges.
                let lift = 1 + 0.7 * exp(-away * away / 3.2)
                let height = CGFloat((minute == 0 ? 20 : minute == 30 ? 15 : 10) * lift)
                let edge = 1 - min(Double(abs(x - middle) / middle), 1)
                let mark = CGRect(x: x - 1, y: 22 - height / 2, width: 2, height: height)
                context.fill(Path(roundedRect: mark, cornerRadius: 1),
                             with: .color(palette.ink.opacity((minute == 0 ? 0.85 : 0.4) * min(1, edge * 2.5))))
                if minute == 0 {
                    context.draw(Text(TimelineLayout.clock(time)).font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(palette.muted.opacity(min(1, edge * 2.5))), at: CGPoint(x: x, y: 55))
                }
            }
            let needle = CGRect(x: middle - 1.5, y: 0, width: 3, height: 44)
            context.fill(Path(needle.insetBy(dx: -2, dy: 0)), with: .color(palette.paper3))
            context.fill(Path(roundedRect: needle, cornerRadius: 1.5), with: .color(palette.ink))
        }
        .onChange(of: Int(position.rounded())) { if ticks { Haptics.play(.drop) } }
    }
}

/// A row of marks under a fixed needle, for a number: reps or a weight. Drag it, or throw it and it
/// coasts, ticking once a step. A number between two marks (typed in) is shown where it is; the next
/// drag lands on a mark again.
struct NumberRuler: View {
    let title: String
    @Binding var value: Double
    /// What one mark is worth.
    var step: Double = 1
    /// The last mark, counted in steps from zero.
    let last: Int
    var gap: CGFloat = 11
    /// Every so many marks: a taller one, and the tallest with its number.
    var middle: Int = 5
    var big: Int = 10
    /// The part he is aiming for, in the accent.
    var lit: ClosedRange<Double>? = nil
    var accent: Color = .clear
    let id: String

    @State private var position: Double
    @State private var from: Double?
    @State private var coasting: Int?
    @State private var spins = 0
    @State private var shown = Shown()
    @GestureState private var isHeld = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String, value: Binding<Double>, step: Double = 1, last: Int, gap: CGFloat = 11, middle: Int = 5, big: Int = 10,
         lit: ClosedRange<Double>? = nil, accent: Color = .clear, id: String) {
        self.title = title
        _value = value
        self.step = step
        self.last = last
        self.gap = gap
        self.middle = middle
        self.big = big
        self.lit = lit
        self.accent = accent
        self.id = id
        _position = State(initialValue: value.wrappedValue / step)
    }

    var body: some View {
        NumberRulerFace(position: position, step: step, last: last, gap: gap, middle: middle, big: big, lit: lit, accent: accent,
                        shown: shown, ticks: coasting != nil && from == nil && !reduceMotion)
            .frame(height: 50)
            .contentShape(Rectangle())
            .highPriorityGesture(drag)
            .onChange(of: value) { _, new in
                guard from == nil, abs(new / step - position) > 0.001 else { return }
                coasting = nil
                withAnimation(Motion.settle(reduceMotion)) { position = new / step }
            }
            .onChange(of: isHeld) { _, held in
                // The drag was taken away (a call, Control Centre): it settles on what is set.
                if !held, from != nil {
                    from = nil
                    withAnimation(Motion.settle(reduceMotion)) { position = value / step }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(GymFormat.number(value))
            .accessibilityIdentifier(id)
            .accessibilityAdjustableAction { direction in
                set(StepDrag.landing(position + (direction == .increment ? 1 : -1), last: last))
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { touch in
                let begun = from ?? caught()
                from = begun
                let next = StepDrag.position(begun - Double(touch.translation.width / gap), last: last)
                if next.rounded() != position.rounded() { Haptics.play(.drop) }
                position = next
                set(StepDrag.landing(next, last: last))
            }
            .onEnded { touch in
                let begun = from ?? position
                let target = StepDrag.landing(begun - Double(touch.predictedEndTranslation.width / gap), last: last)
                from = nil
                spins += 1
                let spin = spins
                coasting = spin
                withAnimation(reduceMotion ? Motion.fade : .spring(duration: StepDrag.coast(steps: Double(target) - position), bounce: 0.1)) {
                    position = Double(target)
                } completion: {
                    if coasting == spin { coasting = nil }
                }
                set(target)
            }
    }

    private func caught() -> Double {
        let at = coasting == nil ? position : shown.position ?? position
        coasting = nil
        return at
    }

    private func set(_ index: Int) {
        let number = (Double(index) * step).rounded(toPlaces: 2)
        if number != value { value = number }
    }
}

private struct NumberRulerFace: View, Animatable {
    var position: Double
    let step: Double
    let last: Int
    let gap: CGFloat
    let middle: Int
    let big: Int
    let lit: ClosedRange<Double>?
    let accent: Color
    let shown: Shown
    let ticks: Bool
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let _ = { shown.position = position }()
        let palette = Tokens.Palette.for(scheme)
        Canvas { context, size in
            let centre = size.width / 2
            let reach = Int(centre / gap) + 6
            let near = min(max(Int(position.rounded()), 0), last)
            let first = max(0, near - reach), end = min(last, near + reach)
            for index in first...max(first, end) {
                let away: Double = Double(index) - position
                let x: CGFloat = centre + CGFloat(away) * gap
                let isBig = index % big == 0
                let base: Double = isBig ? 18 : index % middle == 0 ? 13 : 8
                // Marks stand up as they pass the needle, and fade towards the edges.
                let height = CGFloat(base * (1 + 0.6 * exp(-away * away / 3.2)))
                let edge: Double = min(1, (1 - min(Double(abs(x - centre) / centre), 1)) * 2.5)
                let isLit = lit?.contains(Double(index) * step) ?? false
                let mark = CGRect(x: x - 1, y: 16 - height / 2, width: 2, height: height)
                let colour: Color = isLit ? accent : palette.ink.opacity(isBig ? 0.85 : 0.4)
                context.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(colour.opacity(edge)))
                if isBig {
                    context.draw(Text(GymFormat.number(Double(index) * step)).font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(palette.muted.opacity(edge)), at: CGPoint(x: x, y: 42))
                }
            }
            let needle = CGRect(x: centre - 1.5, y: 0, width: 3, height: 32)
            context.fill(Path(needle.insetBy(dx: -2, dy: 0)), with: .color(palette.paper3))
            context.fill(Path(roundedRect: needle, cornerRadius: 1.5), with: .color(palette.ink))
        }
        .onChange(of: Int(position.rounded())) { if ticks { Haptics.play(.drop) } }
    }
}

/// Slide the knob across to confirm: nothing happens from a stray tap. The knob's arrow becomes a
/// tick that draws itself. VoiceOver gets a plain button.
struct SlideToConfirm: View {
    let title: String
    let id: String
    let action: () -> Void

    @State private var moved: CGFloat = 0
    @State private var isDone = false
    @State private var tick: CGFloat = 0
    @GestureState private var isHeld = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 60
    private static let inset: CGFloat = 5
    private static var knob: CGFloat { height - inset * 2 }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        GeometryReader { space in
            let most = max(space.size.width - SlideToConfirm.knob - SlideToConfirm.inset * 2, 1)
            ZStack(alignment: .leading) {
                Text(title)
                    .scaledFont(Tokens.Text.md, weight: .medium)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(palette.muted)
                    .padding(.leading, SlideToConfirm.knob + Tokens.Space.s3)
                    .padding(.trailing, Tokens.Space.s4)
                    .frame(maxWidth: .infinity)
                    .opacity(1 - Double(min(moved / most * 1.8, 1)))
                Capsule()
                    .fill(palette.ink.opacity(0.14))
                    .frame(width: moved + SlideToConfirm.knob)
                    .opacity(moved > 1 ? 1 : 0)
                Circle()
                    .fill(palette.button)
                    .overlay {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 18, weight: .semibold))
                            .opacity(isDone ? 0 : 1)
                        TickShape()
                            .trim(from: 0, to: tick)
                            .stroke(style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                            .frame(width: 24, height: 24)
                            .opacity(isDone ? 1 : 0)
                    }
                    .foregroundStyle(palette.buttonInk)
                    .frame(width: SlideToConfirm.knob, height: SlideToConfirm.knob)
                    .offset(x: moved)
                    .highPriorityGesture(slide(most: most))
            }
            .padding(SlideToConfirm.inset)
        }
        .frame(height: SlideToConfirm.height)
        .onChange(of: isHeld) { _, held in
            if !held, !isDone, moved > 0 { withAnimation(Motion.settle(reduceMotion)) { moved = 0 } }
        }
        .card(Tokens.Radius.pill, fill: palette.paper3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { finish(most: 0) }
        .accessibilityIdentifier(id)
    }

    private func slide(most: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { touch in
                if !isDone { moved = min(max(touch.translation.width, 0), most) }
            }
            .onEnded { touch in
                guard !isDone else { return }
                // Far enough, or thrown that far.
                if moved > most * 0.8 || (moved > most * 0.4 && touch.predictedEndTranslation.width > most) {
                    finish(most: most)
                } else {
                    withAnimation(Motion.settle(reduceMotion)) { moved = 0 }
                }
            }
    }

    private func finish(most: CGFloat) {
        guard !isDone else { return }
        withAnimation(Motion.settle(reduceMotion)) {
            moved = most
            isDone = true
        }
        withAnimation(reduceMotion ? nil : .timingCurve(0.3, 0, 0.1, 1, duration: 0.24).delay(0.08)) { tick = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 50 : 420))
            Haptics.play(.done)
            action()
            // The screen stayed (under the evening lock): ready to be used again.
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(Motion.settle(reduceMotion)) {
                moved = 0
                isDone = false
                tick = 0
            }
        }
    }
}
