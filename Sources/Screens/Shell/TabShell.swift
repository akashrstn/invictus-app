import SwiftUI
import UIKit

enum AppTab: String, CaseIterable, Identifiable {
    // Today sits in the middle. Goals live on the You page (23 Dec), not here.
    case gym, today, money

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gym: return "Gym"
        case .today: return "Today"
        case .money: return "Money"
        }
    }
}

/// Lets a screen hide the tab bar (an open gym workout does); the + stays.
@MainActor
@Observable
final class TabBarState {
    var isHidden = false
    /// The focus timer covers the screen. Kept apart: closing it must not bring the bar back over a
    /// screen that hides it too.
    var isUnderTimer = false
    var hidesTabs: Bool { isHidden || isUnderTimer }
    /// The + is away while a screen scrolls down (HidesPlusWhileScrolling).
    var plusHidden = false
    /// A gym workout is open: the + is away until it closes. Kept apart from scrolling, which brings it back.
    var isPlusAway = false
}

/// The app once paired: the current screen, and one floating row 16 off the bottom: the pill tab
/// bar and the + beside it on the right. The focus timer covers the screen
/// while it shows; the tab bar hides then, the + stays.
struct TabShell: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var selection: AppTab
    @State private var visited: Set<AppTab> = []
    @State private var tabBar = TabBarState()
    @State private var showingCapture = false
    /// The + is open into its menu.
    @State private var showingAdd = false
    @State private var captureStart: CaptureStart?
    @State private var newEvent: EventDraft?
    @State private var newDeadline: DeadlineDraft?
    @AccessibilityFocusState private var menuFocused: Bool
    /// The 22:00 lock's current screen (Sources/Lock).
    @State private var lock = LockState()

    init(selection: AppTab = .today) {
        _selection = State(initialValue: selection)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            LockGate(state: lock) { screen }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Under the timer, VoiceOver must not walk into Today's blocks.
                .accessibilityHidden(model.focus.isShowing || showingAdd)

            if model.focus.isShowing, let timer = model.focus.timer {
                FocusTimerView(state: timer, actions: focusActions)
                    .accessibilityHidden(showingAdd)
                    // It moves as one: without this a button on its own spring trails behind the rest.
                    .geometryGroup()
                    // It rises a little and fades in, the way the Now card grows into it, and leaves
                    // by sliding down whole: two screens fading through each other read as a ghost.
                    // With Reduce Motion it only fades.
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .offset(y: 28).combined(with: .opacity),
                                              removal: .offset(y: 1100)))
                    .zIndex(1)
            }
        }
        // Above every screen, the timer too: he may be on any of them when a change is turned down.
        // Not around the floating + and tab bar, which stay where they are.
        .safeAreaInset(edge: .top, spacing: 0) {
            if let engine = model.engine, engine.notice != nil {
                RefusalLine(engine: engine, id: "app.notice", behindSheets: true)
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.vertical, Tokens.Space.s1)
                    .transition(.opacity)
            }
        }
        // The page is under and the floating row over it by structure, not by zIndex.
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                if lock.screen == .runningOnly {
                    VStack {
                        PlanAfterThisBanner()
                            .padding(.top, Tokens.Space.s2)
                        Spacer(minLength: 0)
                    }
                    .allowsHitTesting(false)
                    .zIndex(3)
                }

                // What was just done, above the bar: a capture sorted on its own (N6, 10 seconds), and under it
                // the changes he made himself, so neither hides the other's Undo.
                VStack(spacing: Tokens.Space.s2) {
                    if let toast = model.capture.toast {
                        ToastLine(text: toast.line, id: "capture.toast", actionTitle: toast.canUndo ? "Undo" : nil, action: {
                            model.capture.undo(toast)
                        })
                        .transition(.opacity)
                    }
                    if !model.undo.toasts.isEmpty {
                        UndoStack(center: model.undo)
                            .transition(reduceMotion ? .opacity : .offset(y: 12).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s4 * 2)
                .zIndex(4)

                if showingAdd {
                    // A tap anywhere else closes the menu.
                    Color.black.opacity(0.28)
                        .ignoresSafeArea()
                        .onTapGesture { closeAdd() }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                        .zIndex(5)
                    AddMenu(plans: model.planner != nil, choose: { start in
                        closeAdd()
                        captureStart = start
                        showingCapture = true
                    }, plan: { kind in
                        closeAdd()
                        let today = DayKey.key(for: AppClock.now())
                        switch kind {
                        case .event: newEvent = EventDraft(day: today)
                        case .deadline: newDeadline = DeadlineDraft(day: today)
                        }
                    })
                    .accessibilityAction(.escape) { closeAdd() }
                    .accessibilityFocused($menuFocused)
                    .onAppear { menuFocused = true }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, Tokens.Space.s4)
                    .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s4 + Tokens.Space.s2)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(reduceMotion ? .opacity
                                : .scale(scale: 0.25, anchor: UnitPoint(x: 0.92, y: 1.1)).combined(with: .opacity))
                    .zIndex(6)
                }

                // The page fades out under the floating row, so nothing shows between the pill and the +.
                if !tabBar.hidesTabs && !lock.screen.hidesTabBar {
                    let paper = Tokens.Palette.for(scheme).paper
                    LinearGradient(stops: [.init(color: paper.opacity(0), location: 0),
                                           .init(color: paper.opacity(0.92), location: 0.5),
                                           .init(color: paper, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: Tokens.Size.tabbar + Tokens.Space.s4 * 2)
                        .background(alignment: .bottom) { paper.frame(height: 60).offset(y: 60) }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                        .zIndex(1.5)
                }

                // One row: the pill and the + beside it (testers, 4 Dec: a + one row above the pill
                // covered buttons and text on the right edge). It stays at the bottom when the keyboard
                // opens, so it never sits over a text field's Add button.
                HStack(alignment: .center, spacing: Tokens.Space.s3) {
                    // Hidden while the timer shows or the lock holds the screen; the + stays.
                    let hideTabs = tabBar.hidesTabs || lock.screen.hidesTabBar
                    FloatingTabBar(selection: $selection)
                        .frame(maxWidth: .infinity)
                        .opacity(hideTabs ? 0 : 1)
                        .allowsHitTesting(!hideTabs && !showingAdd)
                        .accessibilityHidden(hideTabs || showingAdd)
                    PlusButton(hidden: tabBar.plusHidden || tabBar.isPlusAway, captureRequested: showingCapture, isOpen: showingAdd) {
                        if showingAdd {
                            closeAdd()
                        } else {
                            Haptics.play(.start)
                            withAnimation(Motion.settle(reduceMotion)) { showingAdd = true }
                        }
                    }
                }
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.bottom, Tokens.Space.s4)
                .ignoresSafeArea(.container, edges: .bottom)
                .ignoresSafeArea(.keyboard, edges: .bottom)
                // Over its own menu's shade, so the + (now a cross) closes it.
                .zIndex(showingAdd ? 6 : 2)
            }
        }
        .animation(Motion.state(reduceMotion), value: model.engine?.notice)
        .animation(Motion.state(reduceMotion), value: model.capture.toast)
        .animation(Motion.settle(reduceMotion), value: model.undo.toasts)
        .animation(Motion.settle(reduceMotion), value: model.undo.isOpen)
        // It opens on the screen curve. Closing on that one, it was gone in a tenth of a second.
        .animation(model.focus.isShowing || reduceMotion ? Motion.screen(reduceMotion) : .spring(duration: 0.5, bounce: 0),
                   value: model.focus.isShowing)
        .onChange(of: model.focus.isShowing, initial: true) { _, showing in
            withAnimation(Motion.state(reduceMotion)) { tabBar.isUnderTimer = showing }
        }
        .environment(tabBar)
        .onChange(of: showingCapture || newEvent != nil || newDeadline != nil) { _, up in model.undo.cover("capture", up) }
        .onDisappear { model.undo.cover("capture", false) }
        .onChange(of: selection == .gym && !model.focus.isShowing, initial: true) { _, dark in
            if model.showsDarkTab != dark { model.showsDarkTab = dark }
        }
        .sheet(isPresented: $showingCapture, onDismiss: { captureStart = nil }) {
            CaptureSheet(start: captureStart)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $newEvent) { draft in
            EventForm(draft: draft)
                .environment(model)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $newDeadline) { draft in
            DeadlineForm(draft: draft, rows: model.planner?.rows ?? PlannerRows())
                .environment(model)
                .presentationDragIndicator(.visible)
        }
        .onChange(of: selection, initial: true) { _, tab in NotificationResponder.shared.isGymInFront = tab == .gym }
        // Log Set on the card. The Gym tab takes the request from there.
        .onChange(of: model.gymRequest != nil, initial: true) { _, asked in
            if asked { selection = .gym }
        }
        .onChange(of: model.wantsGym, initial: true) { _, asked in
            guard asked else { return }
            model.wantsGym = false
            selection = .gym
        }
        // "Open Invictus capture" (N6 task 6): the + sheet, from the Action button or Control Centre.
        .onReceive(NotificationCenter.default.publisher(for: CaptureIntentBridge.openSheet)) { _ in
            _ = CaptureIntentBridge.consumeOpen()
            showingAdd = false
            showingCapture = true
        }
        .onAppear {
            if CaptureIntentBridge.consumeOpen() { showingCapture = true }
        }
    }

    private func closeAdd() {
        withAnimation(Motion.state(reduceMotion)) { showingAdd = false }
    }

    private var focusActions: FocusTimerActions {
        let app = model, focus = model.focus
        // The block on the screen now: Done waits for its animation, and a sync may bring another meanwhile.
        let block = focus.timer?.blockId
        return FocusTimerActions(
            extend: { focus.extend(by: $0) },
            replan: { focus.replan() },
            // The same Done and Not needed as on Today; a timer with no block only stops.
            done: { if let block { app.finishBlock(block) } else { focus.done() } },
            notNeeded: { if let block { app.removeBlock(block) } else { focus.notNeeded() } },
            close: { focus.close() },
            pause: app.canPauseTimer ? { if app.canPauseTimer { focus.pause() } } : nil,
            resume: { focus.resume() }
        )
    }

    /// A screen is built the first time it is shown, so the app opens on one, and stays built after
    /// that: going back only shows it again, with no rebuild and no fade.
    private var screen: some View {
        ZStack {
            ForEach(AppTab.allCases) { tab in
                let shown = tab == selection
                Group {
                    if shown || visited.contains(tab) { tabScreen(tab) }
                }
                    .environment(\.isFrontScreen, shown && !model.focus.isShowing)
                    .opacity(shown ? 1 : 0)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
                    // The shown tab sits on top: a hidden tab's scroll view stays in the
                    // accessibility tree, and above the shown one it covered its buttons (N10).
                    .zIndex(shown ? 1 : 0)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: Tokens.Duration.micro), value: selection)
        .onChange(of: selection, initial: true) { _, tab in visited.insert(tab) }
        .onChange(of: model.focus.arrivedId) { _, _ in openArrived() }
    }

    /// A timer begun on the laptop opens by itself only over Today, with nothing being added; anywhere
    /// else it stays quiet, and Today shows it.
    private func openArrived() {
        let isAdding = showingAdd || showingCapture || newEvent != nil || newDeadline != nil
        guard selection == .today, !isAdding, !model.lockHoldsScreen, model.focus.timer?.id == model.focus.arrivedId else { return }
        model.focus.isPresented = true
    }

    @ViewBuilder
    private func tabScreen(_ tab: AppTab) -> some View {
        switch tab {
        case .gym: GymView()
        case .today: TodayView()
        case .money: MoneyView()
        }
    }
}

/// The pill: an icon over its name for each tab, and a highlight that glides to the one chosen.
struct FloatingTabBar: View {
    @Binding var selection: AppTab
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var highlight

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab == selection
                Button {
                    guard tab != selection else { return }
                    Haptics.play(.drop)
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        icon(tab)
                            .frame(height: 22)
                            .accessibilityHidden(true)
                        Text(tab.title)
                            .scaledFont(11, weight: .medium, relativeTo: .caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selected ? palette.ink : palette.ink.opacity(0.66))
                    .frame(maxWidth: .infinity, minHeight: Tokens.Size.tabbar - 10)
                    .background {
                        if selected {
                            Capsule().fill(palette.ink.opacity(scheme == .dark ? 0.13 : 0.08))
                                .modifier(Glides(id: "tab", in: highlight))
                        }
                    }
                    // The whole square, as on the +: a press at a capsule's corner went to the page under it.
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                // The words stop growing here, so a long press shows them large.
                .accessibilityShowsLargeContentViewer {
                    icon(tab)
                    Text(tab.title)
                }
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("tab.\(tab.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .frame(minHeight: Tokens.Size.tabbar)
        // The pill stays one row; at the largest text sizes the labels stop growing here.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(Motion.settle(reduceMotion), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .modifier(FloatingGlass())
    }

    @ViewBuilder
    private func icon(_ tab: AppTab) -> some View {
        switch tab {
        case .gym: Image(systemName: "dumbbell").font(.system(size: 17, weight: .medium))
        // The app icon's day ring.
        case .today:
            Circle()
                .trim(from: 0.06, to: 0.88)
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 17, height: 17)
        case .money: Image(systemName: "sterlingsign.circle").font(.system(size: 18, weight: .medium))
        }
    }
}

/// What the + opens into: one row for each thing it can add. It grows out of the button.
struct AddMenu: View {
    enum Plan: String, CaseIterable, Identifiable {
        case event, deadline
        var id: String { rawValue }
        var title: String { self == .event ? "Event or Birthday" : "Deadline" }
        var symbol: String { self == .event ? "calendar" : "flag" }
    }

    /// The server takes events and deadlines from the phone.
    var plans = false
    let choose: (CaptureStart) -> Void
    var plan: (Plan) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(CaptureStart.allCases) { start in
                row(start.title, start.symbol, id: start.rawValue, palette) { choose(start) }
            }
            if plans {
                ForEach(Plan.allCases) { kind in
                    row(kind.title, kind.symbol, id: kind.rawValue, palette) { plan(kind) }
                }
            }
        }
        .padding(.vertical, Tokens.Space.s2)
        .frame(maxWidth: 252)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .card(26, fill: palette.paper2)
        .shadow(color: Color.black.opacity(0.3), radius: 30, x: 0, y: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plus.menu")
    }

    private func row(_ title: String, _ symbol: String, id: String, _ palette: Tokens.Palette,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.s3) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(palette.muted)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(title)
                    .scaledFont(Tokens.Text.md, weight: .medium)
                    .foregroundStyle(palette.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("plus.\(id)")
    }
}

/// The floating +: opens its menu. Stays when the tab bar hides.
struct PlusButton: View {
    let hidden: Bool
    let captureRequested: Bool
    /// Open into its menu: the + turns to a cross.
    let isOpen: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPressed = false

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        PlusControl(hidden: hidden, captureRequested: captureRequested, isOpen: isOpen, action: action,
                    onPress: { isPressed = $0 })
            .frame(width: Tokens.Size.tabbar, height: Tokens.Size.tabbar)
            .allowsHitTesting(!hidden)
            .overlay {
                Image(systemName: "plus")
                    .scaledFont(22, weight: .medium)
                    // The circle keeps its size, so the + stops growing before it fills it.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(palette.buttonInk)
                    .rotationEffect(.degrees(isOpen ? 45 : 0))
                    .frame(width: Tokens.Size.tabbar, height: Tokens.Size.tabbar)
                    .background(Circle().fill(palette.button))
                    .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
                    .modifier(PressScale(pressed: isPressed, scale: 0.94))
                    .opacity(hidden ? 0 : 1)
                    .offset(y: hidden && !reduceMotion ? Tokens.Size.tabbar + Tokens.Space.s4 : 0)
                    .animation(Motion.state(reduceMotion), value: hidden)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// A sibling of the native scroll views. A touch in the visible circle belongs to this
/// control from touch-down, including while the content underneath is decelerating.
/// It takes its whole square, not only the circle: a press at a corner went to the page under it,
/// and at 11:00 that is the "Plan tomorrow" row (24 Dec).
private struct PlusControl: UIViewRepresentable {
    let hidden: Bool
    let captureRequested: Bool
    let isOpen: Bool
    let action: () -> Void
    let onPress: (Bool) -> Void

    final class Control: UIButton {
        var onActivate: (() -> Void)?
        var onPress: ((Bool) -> Void)?

        override var isHighlighted: Bool {
            didSet { if isHighlighted != oldValue { onPress?(isHighlighted) } }
        }

        @objc func activate() { onActivate?() }
    }

    func makeUIView(context: Context) -> Control {
        let control = Control(type: .custom)
        control.accessibilityLabel = "Add"
        control.accessibilityIdentifier = "plus"
        control.showsLargeContentViewer = true
        control.largeContentTitle = "Add"
        control.largeContentImage = UIImage(systemName: "plus")
        control.addInteraction(UILargeContentViewerInteraction())
        control.addTarget(control, action: #selector(Control.activate), for: .primaryActionTriggered)
        return control
    }

    func updateUIView(_ control: Control, context: Context) {
        control.onActivate = action
        control.onPress = onPress
        control.isHidden = hidden
        control.accessibilityLabel = isOpen ? "Close" : "Add"
        control.accessibilityValue = captureRequested ? "capture requested" : (hidden ? "hidden" : "shown")
    }
}
