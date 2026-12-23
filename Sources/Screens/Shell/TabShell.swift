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

/// Lets a screen hide the tab bar (the focus timer does); the + stays.
@MainActor
@Observable
final class TabBarState {
    var isHidden = false
    /// The + is away while a screen scrolls down (HidesPlusWhileScrolling).
    var plusHidden = false
}

/// The app once paired: the current screen, and one floating row 16 off the bottom: the pill tab
/// bar and the + beside it on the right. The focus timer covers the screen
/// while it shows; the tab bar hides then, the + stays.
struct TabShell: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: AppTab
    @State private var visited: Set<AppTab> = []
    @State private var tabBar = TabBarState()
    @State private var showingCapture = false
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
                .accessibilityHidden(model.focus.isShowing)

            if model.focus.isShowing, let timer = model.focus.timer {
                FocusTimerView(state: timer, actions: focusActions)
                    // From rest: it rises a little and fades in, the way the Now card grows
                    // into it; with Reduce Motion it only fades.
                    .transition(reduceMotion ? .opacity
                                : .asymmetric(insertion: .offset(y: 28).combined(with: .opacity),
                                              removal: .offset(y: 20).combined(with: .opacity)))
                    .zIndex(1)
            }

            if lock.screen == .runningOnly {
                VStack {
                    PlanAfterThisBanner()
                        .padding(.top, Tokens.Space.s2)
                    Spacer(minLength: 0)
                }
                .allowsHitTesting(false)
                .zIndex(3)
            }

            // The undo toast after a capture was sorted on its own (N6): above the bar, 10 seconds.
            if let toast = model.capture.toast {
                ToastLine(text: toast.line, id: "capture.toast", actionTitle: toast.canUndo ? "Undo" : nil) {
                    model.capture.undo(toast)
                }
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s4 * 2)
                .transition(.opacity)
                .zIndex(4)
            } else if let toast = model.undo.toast {
                ToastLine(text: toast.line, id: "undo.toast", actionTitle: toast.canUndo ? "Undo" : nil) {
                    Haptics.play(.undo)
                    model.undo.undo()
                }
                .id(toast.id)
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s4 * 2)
                .transition(reduceMotion ? .opacity : .offset(y: 12).combined(with: .opacity))
                .zIndex(4)
            }

            // One row: the pill and the + beside it (testers, 4 Dec: a + one row above the pill
            // covered buttons and text on the right edge). It stays at the bottom when the keyboard
            // opens, so it never sits over a text field's Add button.
            HStack(alignment: .center, spacing: Tokens.Space.s3) {
                // Hidden while the timer shows or the lock holds the screen; the + stays.
                let hideTabs = tabBar.isHidden || lock.screen.hidesTabBar
                FloatingTabBar(selection: $selection)
                    .frame(maxWidth: .infinity)
                    .opacity(hideTabs ? 0 : 1)
                    .allowsHitTesting(!hideTabs)
                    .accessibilityHidden(hideTabs)
                PlusButton(hidden: tabBar.plusHidden, captureRequested: showingCapture) { showingCapture = true }
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.bottom, Tokens.Space.s4)
            .ignoresSafeArea(.container, edges: .bottom)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .zIndex(2)
        }
        .animation(Motion.state(reduceMotion), value: model.capture.toast)
        .animation(Motion.state(reduceMotion), value: model.undo.toast)
        .animation(Motion.screen(reduceMotion), value: model.focus.isShowing)
        .onChange(of: model.focus.isShowing, initial: true) { _, showing in
            withAnimation(Motion.state(reduceMotion)) { tabBar.isHidden = showing }
        }
        .environment(tabBar)
        .sheet(isPresented: $showingCapture) {
            CaptureSheet()
                .presentationDragIndicator(.visible)
        }
        // "Open Invictus capture" (N6 task 6): the + sheet, from the Action button or Control Centre.
        .onReceive(NotificationCenter.default.publisher(for: CaptureIntentBridge.openSheet)) { _ in
            _ = CaptureIntentBridge.consumeOpen()
            showingCapture = true
        }
        .onAppear {
            if CaptureIntentBridge.consumeOpen() { showingCapture = true }
        }
    }

    private var focusActions: FocusTimerActions {
        let focus = model.focus
        return FocusTimerActions(
            extend: { focus.extend() },
            replan: { focus.replan() },
            done: { focus.done() },
            notNeeded: { focus.notNeeded() },
            close: { focus.close() }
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

/// The pill: the current tab is a solid ink pill with a paper label.
struct FloatingTabBar: View {
    @Binding var selection: AppTab
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(spacing: Tokens.Space.s1) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab == selection
                Button {
                    withAnimation(reduceMotion ? nil : Animation.easeOut(duration: Tokens.Duration.short)) {
                        selection = tab
                    }
                } label: {
                    Text(tab.title)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(selected ? palette.buttonInk : palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, Tokens.Space.s2)
                        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                        .background {
                            if selected {
                                Capsule().fill(palette.button)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab.\(tab.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .frame(minHeight: Tokens.Size.tabbar)
        // The pill stays one row; at the largest text sizes the labels stop growing here.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .background(Capsule().fill(palette.paper2))
        .overlay(Capsule().stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
    }
}

/// The floating +: opens capture. Stays when the tab bar hides.
struct PlusButton: View {
    let hidden: Bool
    let captureRequested: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        PlusControl(hidden: hidden, captureRequested: captureRequested, action: action)
            .frame(width: Tokens.Size.tabbar, height: Tokens.Size.tabbar)
            .allowsHitTesting(!hidden)
            .overlay {
                Image(systemName: "plus")
                    .scaledFont(22, weight: .bold)
                    .foregroundStyle(palette.buttonInk)
                    .frame(width: Tokens.Size.tabbar, height: Tokens.Size.tabbar)
                    .background(Circle().fill(palette.button))
                    .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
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
private struct PlusControl: UIViewRepresentable {
    let hidden: Bool
    let captureRequested: Bool
    let action: () -> Void

    final class Control: UIButton {
        var onActivate: (() -> Void)?

        @objc func activate() { onActivate?() }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            UIBezierPath(ovalIn: bounds).contains(point)
        }
    }

    func makeUIView(context: Context) -> Control {
        let control = Control(type: .custom)
        control.accessibilityLabel = "Add"
        control.accessibilityIdentifier = "plus"
        control.addTarget(control, action: #selector(Control.activate), for: .primaryActionTriggered)
        return control
    }

    func updateUIView(_ control: Control, context: Context) {
        control.onActivate = action
        control.isHidden = hidden
        control.accessibilityValue = captureRequested ? "capture requested" : (hidden ? "hidden" : "shown")
    }
}
