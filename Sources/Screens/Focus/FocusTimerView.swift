import SwiftUI

/// What the timer screen's buttons do.
struct FocusTimerActions {
    /// Adds this many minutes.
    var extend: (Int) -> Void = { _ in }
    var replan: () -> Void = {}
    var done: () -> Void = {}
    var notNeeded: () -> Void = {}
    var close: () -> Void = {}
    /// A moving picture fills the screen, or the dial does.
    var showFilm: (Bool) -> Void = { _ in }
}

/// Inside a block: its name, a dial with the time left, and the light of its area rising from the
/// foot of the page; or, in its place, a moving picture that fills the screen (TimerScene), with the
/// time left in tall digits over it. The dial turns: pulling the knob on gives the block more time, 5 minutes a
/// step. Under it when it ends, then +25 min and Done; Not needed and Replan are in the corner menu.
///
/// Only the dial and the digits update every second (their own TimelineView); the title, the
/// buttons, Today underneath, the notifications and the widget are not touched by the tick.
struct FocusTimerView: View {
    let state: FocusTimerState
    var actions = FocusTimerActions()
    /// A fixed moment for snapshots; nil follows the clock, once a second.
    var fixedNow: Date? = nil
    /// Steps of this block ticked so far.
    var steps: Int

    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Done, as on the Now card: the light fills the page, then the tick draws.
    @State private var flood: Double = 0
    @State private var tick: CGFloat = 0
    @State private var scene: TimerScene
    /// Trail ends on the summit before the timer closes.
    @State private var isOnSummit = false
    @State private var hasLeftSummit = false

    init(state: FocusTimerState, actions: FocusTimerActions = FocusTimerActions(), fixedNow: Date? = nil,
         steps: Int = 0, scene: TimerScene? = nil) {
        self.state = state
        self.actions = actions
        self.fixedNow = fixedNow
        self.steps = steps
        _scene = State(initialValue: scene ?? TimerScene.picked(for: BlockArea(rawValue: state.area) ?? .neutral))
    }

    private var isFilm: Bool { scene != .dial }
    /// A picture is dark or bright by itself: over it everything is white, in light mode too.
    private var palette: Tokens.Palette { Tokens.Palette.for(isFilm ? .dark : scheme) }
    private var area: BlockArea { BlockArea(rawValue: state.area) ?? .neutral }

    var body: some View {
        VStack(spacing: 0) {
            bar
            GeometryReader { space in
                ScrollView {
                    VStack(spacing: isFilm ? Tokens.Space.s1 : Tokens.Space.s5) {
                        heading
                        if isFilm {
                            SceneClock(state: state, fixedNow: fixedNow)
                        } else {
                            Spacer(minLength: 0)
                            FocusClock(state: state, fixedNow: fixedNow, area: area, onExtend: actions.extend)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.vertical, isFilm ? 0 : Tokens.Space.s3)
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            buttons
                .padding(.horizontal, Tokens.Space.s4)
                // Room for the floating +, which stays while the tab bar hides.
                .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s4 * 2)
        }
        .opacity(isOnSummit ? 0 : 1 - flood)
        .allowsHitTesting(flood == 0 && !isOnSummit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            TickShape()
                .trim(from: 0, to: tick)
                .stroke(LightHue.Tone(0x08090B).color, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                .frame(width: 88, height: 88)
                .opacity(tick > 0 ? 1 : 0)
                .accessibilityHidden(true)
        }
        .background {
            AreaLight(area: area, level: isFilm ? 0 : 0.34, flood: flood, overPage: true)
                .opacity(isFilm ? flood : 1)
                .ignoresSafeArea()
        }
        .background {
            if isFilm { TimerSceneView(scene: scene, state: state, steps: steps, isFinishing: isOnSummit).ignoresSafeArea() }
        }
        .overlay {
            // A tap goes on without waiting for the end of it.
            if isOnSummit {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: leaveSummit)
                    .accessibilityLabel("Close the Timer").accessibilityAddTraits(.isButton)
            }
        }
        // Left the app in the middle: the block is done all the same.
        .onChange(of: phase) { _, new in if new != .active { leaveSummit() } }
        .onChange(of: isFilm, initial: true) { _, film in actions.showFilm(film) }
        .background(palette.paper.ignoresSafeArea())
        .environment(\.colorScheme, isFilm ? .dark : scheme)
    }

    private var pick: Binding<TimerScene> {
        Binding(get: { scene }, set: { new in
            new.save(for: area)
            withAnimation(Motion.screen(reduceMotion)) { scene = new }
        })
    }

    /// The screen leaves as the tick lands.
    private func finish() {
        guard flood == 0 else { return }
        if reduceMotion {
            Haptics.play(.done)
            actions.done()
            return
        }
        if scene == .trail {
            guard !isOnSummit else { return }
            withAnimation(.easeOut(duration: 0.2)) { isOnSummit = true }
            Task { @MainActor in
                // His eyes, then the words, which land here.
                try? await Task.sleep(for: .milliseconds(1100))
                if isOnSummit { Haptics.play(.done) }
                try? await Task.sleep(for: .milliseconds(2300))
                leaveSummit()
            }
            return
        }
        withAnimation(.easeOut(duration: 0.26)) { flood = 1 }
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.24).delay(0.18)) { tick = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            Haptics.play(.done)
            try? await Task.sleep(for: .milliseconds(140))
            actions.done()
            // Still here (the change was turned down): ready to be used again.
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(Motion.state(false)) {
                flood = 0
                tick = 0
            }
        }
    }

    private func leaveSummit() {
        guard isOnSummit, !hasLeftSummit else { return }
        hasLeftSummit = true
        actions.done()
        // Still here a moment later (the change was turned down): ready to be used again.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            isOnSummit = false
            hasLeftSummit = false
        }
    }

    private var bar: some View {
        HStack {
            Button(action: actions.close) { round("chevron.down") }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Back to Today, the timer keeps running")
                .accessibilityIdentifier("timer.close")
            Spacer()
            Menu {
                if isFilm {
                    Button("5 More Min", systemImage: "plus") { actions.extend(5) }
                        .accessibilityIdentifier("timer.plus5")
                }
                Menu {
                    Picker("Timer Look", selection: pick) {
                        ForEach(TimerScene.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Label("Timer Look", systemImage: "sparkles")
                }
                .accessibilityIdentifier("timer.look")
                Button("Replan the Rest of Today", systemImage: "arrow.triangle.2.circlepath", action: actions.replan)
                    .accessibilityIdentifier("timer.replan")
                Button("Later", systemImage: "tray.and.arrow.down", action: actions.notNeeded)
                    .accessibilityIdentifier("timer.notNeeded")
            } label: {
                round("ellipsis")
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("timer.more")
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.top, Tokens.Space.s2)
    }

    private func round(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(palette.ink)
            .frame(width: Tokens.Size.target, height: Tokens.Size.target)
            .card(Tokens.Radius.pill, fill: palette.paper3)
            .contentShape(Circle())
    }

    private var heading: some View {
        VStack(spacing: isFilm ? 2 : Tokens.Space.s2) {
            Text(state.title)
                .scaledDisplay(isFilm ? 19 : Tokens.Text.xl, relativeTo: .title2, digits: false)
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let step = state.firstStep, !step.isEmpty {
                Text(step)
                    .scaledFont(isFilm ? 15 : 16, relativeTo: .callout)
                    .foregroundStyle(isFilm ? Color.white.opacity(0.85) : palette.muted)
                    .lineLimit(isFilm ? 2 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("First step: " + step)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(maxWidth: .infinity)
        .shadow(color: isFilm ? Color.black.opacity(0.45) : .clear, radius: 8, x: 0, y: 1)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("timer.screen")
    }

    private var buttons: some View {
        let stacked = typeSize.isAccessibilitySize
        let row = stacked ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
        return row {
            Button {
                Haptics.play(.drop)
                actions.extend(FocusTimerState.extendStep)
            } label: {
                Label("25 Min", systemImage: "plus")
            }
            .buttonStyle(GlowButtonStyle(primary: false))
            .accessibilityLabel("Add 25 minutes")
            .accessibilityIdentifier("timer.plus25")
            Button(action: finish) {
                Label("Done", systemImage: "checkmark")
            }
            .buttonStyle(GlowButtonStyle())
            .accessibilityLabel("Done")
            .accessibilityIdentifier("timer.done")
        }
    }
}

/// The dial under his finger: the minutes left it stands at, and the time it adds. One turn is an hour.
struct DialTurn: Equatable {
    /// Nil while nobody holds it.
    private(set) var minutes: Double?
    private var lastAngle: Double?

    /// The finger is at `angle` (in turns, clockwise from the top). True when that is another step.
    mutating func move(angle: Double, left: Double) -> Bool {
        defer { lastAngle = angle }
        guard let lastAngle, let before = minutes else {
            minutes = left
            return false
        }
        var step = angle - lastAngle
        if step > 0.5 { step -= 1 }
        if step < -0.5 { step += 1 }
        let next = min(max(before + step * 60, left), Double(FocusClock.mostMinutes))
        minutes = next
        return FocusClock.stepped(next, from: left) != FocusClock.stepped(before, from: left)
    }

    /// Let go: the minutes to add, and the dial is free again.
    mutating func end(left: Double) -> Int {
        let extra = minutes.map { Int(FocusClock.stepped($0, from: left) - left.rounded(.up)) } ?? 0
        cancel()
        return extra
    }

    /// The touch was taken away (a call, another gesture): nothing is added.
    mutating func cancel() { self = DialTurn() }
}

/// The dial and the digits: the only part of the timer that redraws every second.
struct FocusClock: View {
    let state: FocusTimerState
    var fixedNow: Date? = nil
    let area: BlockArea
    var onExtend: (Int) -> Void = { _ in }

    @State private var turn = DialTurn()
    /// His finger is on the dial: this goes back by itself, also when the system takes the touch away.
    @GestureState private var isHeld = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var digits: CGFloat = 58

    private var turned: Double? { turn.minutes }

    static let size: CGFloat = 264
    private static let line: CGFloat = 14
    // DialTurn, which is off the main actor, reads these two.
    nonisolated static let mostMinutes = 240

    var body: some View {
        if let fixedNow {
            face(now: fixedNow)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                face(now: AppClock.shifted(context.date))
            }
        }
    }

    private func face(now: Date) -> some View {
        let palette = Tokens.Palette.for(scheme)
        let left = state.remaining(at: now) / 60
        let shown = turned ?? left
        let end = turned == nil ? state.endsAt : now.addingTimeInterval(FocusClock.stepped(shown, from: left) * 60)
        let over = state.isOver(at: now) && turned == nil
        return VStack(spacing: Tokens.Space.s5) {
            ZStack {
                dial(minutes: shown, palette: palette)
                    // Let go, or given more time, it springs there; a second only creeps.
                    .animation(reduceMotion || turned != nil ? nil : .spring(duration: 0.35, bounce: 0), value: turned == nil)
                    .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0), value: state.endsAt)
                    .animation(reduceMotion || turned != nil ? nil : .linear(duration: 1), value: shown)
                VStack(spacing: 0) {
                    Text(turned == nil ? state.clockLeft(at: now) : "\(Int(FocusClock.stepped(shown, from: left).rounded(.up)))")
                        .font(.system(size: min(digits, 72), weight: .semibold).monospacedDigit())
                        .tracking(-1.5)
                        .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: turned == nil))
                        .animation(Motion.state(reduceMotion), value: turned == nil ? state.clockLeft(at: now) : "\(FocusClock.stepped(shown, from: left))")
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(palette.ink)
                        .accessibilityIdentifier("timer.remaining")
                    Text(over ? "Time Is Up" : (turned == nil ? "Left" : "Min Left"))
                        .scaledFont(16, relativeTo: .callout)
                        .foregroundStyle(over ? Tokens.warningText(scheme) : palette.muted)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .frame(maxWidth: FocusClock.size * 0.62)
            }
            .frame(width: FocusClock.size, height: FocusClock.size)
            // Only the ring turns: the middle is left to the page.
            .contentShape(Circle().inset(by: FocusClock.line / 2).stroke(lineWidth: 56))
            .highPriorityGesture(turning(left: left))
            .onChange(of: isHeld) { _, held in
                // The touch was taken away (a call, Control Centre): no end was reported, so nothing is added.
                if !held, turned != nil { withAnimation(Motion.settle(reduceMotion)) { turn.cancel() } }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.spokenLeft(at: now))
            .accessibilityIdentifier("timer.clock")
            // UI tests read the whole minutes left here, as before.
            .accessibilityValue("\(state.minutesLeft(at: now))")
            .accessibilityAdjustableAction { direction in
                if direction == .increment { onExtend(5) }
            }

            Text(over ? "Ended \(TimelineLayout.clock(state.endsAt))" : "Ends \(TimelineLayout.clock(end))")
                .scaledFont(15, weight: .medium, relativeTo: .subheadline, digits: true)
                .foregroundStyle(palette.ink)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(Motion.state(reduceMotion), value: end)
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.vertical, Tokens.Space.s2)
                .background(Capsule().fill(scheme == .dark ? Color.black.opacity(0.55) : Color.white.opacity(0.8)))
                .accessibilityIdentifier("timer.until")
        }
    }

    /// One turn is an hour. Past an hour the ring stays full, but fainter, and the next hour goes over it.
    private func dial(minutes: Double, palette: Tokens.Palette) -> some View {
        let turns = minutes / 60
        let full = min(max(turns, 0), 1)
        let colour = area == .neutral ? palette.muted : area.fill(palette)
        let radius = (FocusClock.size - FocusClock.line) / 2
        return ZStack {
            Canvas { context, size in
                let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                for index in 0..<60 {
                    let angle = Double(index) * .pi / 30
                    let outer = radius - 20, inner = outer - (index % 5 == 0 ? 10 : 5)
                    var tick = Path()
                    tick.move(to: CGPoint(x: middle.x + inner * sin(angle), y: middle.y - inner * cos(angle)))
                    tick.addLine(to: CGPoint(x: middle.x + outer * sin(angle), y: middle.y - outer * cos(angle)))
                    context.stroke(tick, with: .color(palette.ink.opacity(Double(index) / 60 <= full ? 0.8 : 0.22)),
                                   style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            }
            Circle()
                .inset(by: FocusClock.line / 2)
                .stroke(palette.ink.opacity(0.12), lineWidth: FocusClock.line)
            Circle()
                .inset(by: FocusClock.line / 2)
                .stroke(colour, lineWidth: FocusClock.line)
                .opacity(turns > 1 ? 0.35 : 0)
            TurnArc(turns: turns)
                .stroke(colour, style: StrokeStyle(lineWidth: FocusClock.line, lineCap: .round))
                .padding(FocusClock.line / 2)
            Circle()
                .fill(.white)
                .frame(width: 28, height: 28)
                .shadow(color: .black.opacity(0.3), radius: 5, x: 0, y: 2)
                .scaleEffect(turned == nil || reduceMotion ? 1 : 1.18)
                .animation(Motion.press(reduceMotion), value: turned == nil)
                .offset(y: -radius)
                .rotationEffect(.degrees(max(turns, 0) * 360))
        }
        .accessibilityHidden(true)
    }

    /// To the next 5 minutes from what is left; the server only takes more time, never less.
    nonisolated static func stepped(_ minutes: Double, from left: Double) -> Double {
        let whole = left.rounded(.up)
        return whole + max(0, ((minutes - whole) / 5).rounded()) * 5
    }

    private func turning(left: Double) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isHeld) { _, held, _ in held = true }
            .onChanged { touch in
                let middle = FocusClock.size / 2
                let angle = atan2(touch.location.x - middle, middle - touch.location.y) / (2 * .pi)
                if turn.move(angle: angle, left: left) { Haptics.play(.drop) }
            }
            .onEnded { _ in
                let extra = turn.end(left: left)
                if extra > 0 { onExtend(extra) }
            }
    }
}

/// The part of the hour under way, from the top round to the knob.
private struct TurnArc: Shape {
    var turns: Double

    var animatableData: Double {
        get { turns }
        set { turns = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let part = turns > 1 ? turns.truncatingRemainder(dividingBy: 1) : max(turns, 0)
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                    startAngle: .degrees(-90), endAngle: .degrees(-90 + part * 360), clockwise: false)
        return path
    }
}
