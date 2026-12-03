import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    // Today sits in the centre.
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
}

/// The app once paired: the current screen, a floating pill tab bar (56 high, 16 off the bottom,
/// centred) and a floating + one row above it at the right. The focus timer covers the screen
/// while it shows; the tab bar hides then, the + stays.
struct TabShell: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: AppTab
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
                    .accessibilityAddTraits(.isModal)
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

            VStack(alignment: .trailing, spacing: Tokens.Space.s4) {
                PlusButton { showingCapture = true }
                // Hidden while the timer shows or the lock holds the screen; the + stays.
                let hideTabs = tabBar.isHidden || lock.screen.hidesTabBar
                FloatingTabBar(selection: $selection)
                    .frame(maxWidth: .infinity)
                    .opacity(hideTabs ? 0 : 1)
                    .allowsHitTesting(!hideTabs)
                    .accessibilityHidden(hideTabs)
            }
            .padding(.horizontal, Tokens.Space.s4)
            .padding(.bottom, Tokens.Space.s4)
            .ignoresSafeArea(.container, edges: .bottom)
            .zIndex(2)
        }
        .animation(Motion.screen(reduceMotion), value: model.focus.isShowing)
        .onChange(of: model.focus.isShowing, initial: true) { _, showing in
            withAnimation(Motion.state(reduceMotion)) { tabBar.isHidden = showing }
        }
        .environment(tabBar)
        .sheet(isPresented: $showingCapture) {
            CaptureSheet()
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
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

    /// All three screens stay built, so a tab switch only shows another one: no rebuild, no fade.
    private var screen: some View {
        ZStack {
            ForEach(AppTab.allCases) { tab in
                let shown = tab == selection
                tabScreen(tab)
                    .opacity(shown ? 1 : 0)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: Tokens.Duration.micro), value: selection)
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
                        .padding(.horizontal, Tokens.Space.s5)
                        .frame(minWidth: 84, minHeight: Tokens.Size.target)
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
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        Button(action: action) {
            Image(systemName: "plus")
                .scaledFont(22, weight: .bold)
                .foregroundStyle(palette.buttonInk)
                .frame(width: Tokens.Size.tabbar, height: Tokens.Size.tabbar)
                .background(Circle().fill(palette.button))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
        .accessibilityLabel("Add")
        .accessibilityIdentifier("plus")
    }
}

/// What + will capture. Disabled until capture arrives.
struct CaptureSheet: View {
    @Environment(\.colorScheme) private var scheme

    private struct Row: Identifiable {
        let id: String
        let title: String
        let symbol: String
    }

    private let rows = [
        Row(id: "capture.thought", title: "Thought", symbol: "text.bubble"),
        Row(id: "capture.task", title: "Task", symbol: "checkmark.circle"),
        Row(id: "capture.photo", title: "Screenshot or photo", symbol: "photo"),
    ]

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Add")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.capture")
            VStack(spacing: Tokens.Space.s2) {
                ForEach(rows) { row in
                    Button {} label: {
                        HStack(spacing: Tokens.Space.s3) {
                            Image(systemName: row.symbol)
                                .frame(width: 24)
                            Text(row.title)
                            Spacer()
                        }
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .padding(.horizontal, Tokens.Space.s4)
                        .frame(minHeight: Tokens.Size.control)
                        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper3))
                    }
                    .buttonStyle(.plain)
                    .disabled(true)
                    .opacity(Tokens.Alpha.disabled)
                    .accessibilityIdentifier(row.id)
                }
            }
            Text("Capture comes in a later update")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
            Spacer(minLength: 0)
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }
}
