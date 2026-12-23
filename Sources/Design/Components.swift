import SwiftUI
import UIKit

// Hand-written shared pieces built on the generated tokens.

extension Font {
    /// Display type: SF Pro Rounded.
    static func display(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// True while a view is rendered for a snapshot image. ImageRenderer draws only SwiftUI's own
/// views, so screens drop their scroll view (and text fields show their text) when it is set.
private struct SnapshotModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isSnapshot: Bool {
        get { self[SnapshotModeKey.self] }
        set { self[SnapshotModeKey.self] = newValue }
    }
}

/// A screen's scrolling body: a scroll view on the phone, a plain stack in a snapshot.
struct ScreenScroll<Content: View>: View {
    @Environment(\.isSnapshot) private var isSnapshot
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if isSnapshot {
            VStack(spacing: 0) {
                content
                Spacer(minLength: 0)
            }
        } else {
            ScrollView {
                content
            }
            .modifier(HidesPlusWhileScrolling())
        }
    }
}

/// When the floating + hides: it goes once the content has moved down 12 points, and comes
/// back on a move up of 12 points or at the top. (It also comes back when scrolling stops.)
enum PlusHideRule {
    static let travel: CGFloat = 12

    static func step(hidden: Bool, anchor: CGFloat, offset: CGFloat) -> (hidden: Bool, anchor: CGFloat) {
        if offset <= 0 { return (false, offset) }
        if offset - anchor > travel { return (true, offset) }
        if anchor - offset > travel { return (false, offset) }
        // A small move the other way resets where the next move is measured from.
        if (hidden && offset > anchor) || (!hidden && offset < anchor) { return (hidden, offset) }
        return (hidden, anchor)
    }
}

/// The floating + slides away while the content under it is scrolled down, so it never sits
/// over a row being read (his pick, 6 Dec), and returns on a scroll up or when scrolling stops.
struct HidesPlusWhileScrolling: ViewModifier {
    @Environment(TabBarState.self) private var tabBar: TabBarState?
    @State private var anchor: CGFloat = 0
    @State private var scrolling = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                (geometry.contentOffset.y + geometry.contentInsets.top).rounded()
            } action: { _, offset in
                guard let tabBar else { return }
                // Only his own scrolling hides the +. The offset also moves with no scroll at all,
                // when the content above changes height (a card opens, data lands, a redraw at
                // the foot of the page); hiding then left the + away for good, as no scroll
                // would end to bring it back.
                guard scrolling else {
                    anchor = offset
                    return
                }
                let next = PlusHideRule.step(hidden: tabBar.plusHidden, anchor: anchor, offset: offset)
                anchor = next.anchor
                if tabBar.plusHidden != next.hidden { tabBar.plusHidden = next.hidden }
            }
            .onScrollPhaseChange { _, phase in
                scrolling = phase != .idle
                if phase == .idle, tabBar?.plusHidden == true { tabBar?.plusHidden = false }
            }
            .onDisappear {
                if tabBar?.plusHidden == true { tabBar?.plusHidden = false }
            }
    }
}

/// Full pill, 48 high. Primary: ink fill with a paper label, one per screen.
/// Secondary: the same pill with ink at 8%. Dimmed to 40% when disabled.
struct PillButtonStyle: ButtonStyle {
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, primary: primary)
    }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        configuration.label
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(primary ? palette.buttonInk : palette.ink)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control)
            .padding(.horizontal, Tokens.Space.s4)
            .background(Capsule().fill(primary ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? Tokens.Alpha.pressed : 1) : Tokens.Alpha.disabled)
    }
}

/// An outlined crimson chip with an alert icon: the warning style. Never a fill.
struct WarningChip: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // The lighter crimson on the dark paper, so the words reach 4.5:1.
        let red = Tokens.warningText(scheme)
        return HStack(spacing: Tokens.Space.s1) {
            Image(systemName: "exclamationmark.circle")
            Text(text)
        }
        .scaledFont(Tokens.Text.sm, weight: .semibold)
        .foregroundStyle(red)
        .padding(.horizontal, Tokens.Space.s2)
        .padding(.vertical, Tokens.Space.s1)
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.chip).stroke(red, lineWidth: 1.5))
    }
}

// MARK: - Type that follows the text size setting

/// A token size that grows and shrinks with the person's text size (Dynamic Type), relative to
/// a text style, so 17 stays 17 at the default size. `display` uses SF Pro Rounded.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let monospacedDigits: Bool

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo style: Font.TextStyle, monospacedDigits: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.design = design
        self.monospacedDigits = monospacedDigits
    }

    func body(content: Content) -> some View {
        let font = Font.system(size: size, weight: weight, design: design)
        content.font(monospacedDigits ? font.monospacedDigit() : font)
    }
}

extension View {
    /// Body text at a token size that follows Dynamic Type.
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body,
                    digits: Bool = false) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: .default, relativeTo: style, monospacedDigits: digits))
    }

    /// Display type (SF Pro Rounded) at a token size that follows Dynamic Type.
    func scaledDisplay(_ size: CGFloat, weight: Font.Weight = .heavy, relativeTo style: Font.TextStyle = .title,
                       digits: Bool = true) -> some View {
        modifier(ScaledFont(size: size, weight: weight, design: .rounded, relativeTo: style, monospacedDigits: digits))
    }
}

// MARK: - Motion

/// The design's motion (design.md): presses 120 ms, state changes 220 ms, sheets and screen
/// changes 420 ms, all ease out (0.2, 0, 0, 1). With Reduce Motion everything is a 120 ms fade
/// and nothing slides or scales.
enum Motion {
    static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0), endControlPoint: UnitPoint(x: 0, y: 1))

    static func press(_ reduce: Bool) -> Animation { .timingCurve(curve, duration: Tokens.Duration.micro) }
    static func state(_ reduce: Bool) -> Animation {
        reduce ? .easeOut(duration: Tokens.Duration.micro) : .timingCurve(curve, duration: Tokens.Duration.short)
    }
    static func screen(_ reduce: Bool) -> Animation {
        reduce ? .easeOut(duration: Tokens.Duration.micro) : .timingCurve(curve, duration: Tokens.Duration.long)
    }
    /// Motion that follows a finger (drag release, sheet snap, swipe return). A spring keeps the
    /// gesture's speed and can be grabbed mid-flight; no bounce. Taps and state changes keep the
    /// ease-out above. Reduce Motion: a short fade.
    /// Perceived length of the gesture spring.
    static let settleDuration: Double = 0.35
    static func settle(_ reduce: Bool) -> Animation {
        reduce ? .easeOut(duration: Tokens.Duration.micro) : .snappy(duration: settleDuration)
    }
    /// The same spring, carrying on at the finger's speed. `speed` is points a second towards the
    /// target and `distance` the points left; without this the screen stops dead at release.
    static func settle(_ reduce: Bool, speed: CGFloat, distance: CGFloat) -> Animation {
        if reduce { return settle(true) }
        return .interpolatingSpring(duration: settleDuration, bounce: 0,
                                    initialVelocity: relativeSpeed(speed, distance: distance))
    }
    /// A spring takes its speed as a share of the distance left. Held to 0...12, so a hard flick
    /// near the end does not shoot past.
    static func relativeSpeed(_ speed: CGFloat, distance: CGFloat) -> Double {
        guard distance > 1 else { return 0 }
        return Double(min(max(speed / distance, 0), 12))
    }
}

/// One haptic per meaning. Short, never on scroll. Off when `Haptics.enabledKey` is false.
enum Haptic: Equatable {
    case start, done, drop, undo, error
}

enum Haptics {
    static let enabledKey = "haptics.enabled"

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    /// The UIKit generator kind for each meaning, so the mapping is testable without a device.
    enum Kind: Equatable { case impactLight, impactSoft, selection, success, error }

    static func kind(_ haptic: Haptic) -> Kind {
        switch haptic {
        case .start: .impactLight
        case .done: .success
        case .drop: .selection
        case .undo: .impactSoft
        case .error: .error
        }
    }

    @MainActor
    static func play(_ haptic: Haptic, defaults: UserDefaults = .standard) {
        guard isEnabled(defaults) else { return }
        switch kind(haptic) {
        case .impactLight: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .impactSoft: UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case .selection: UISelectionFeedbackGenerator().selectionChanged()
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

extension Tokens {
    /// Crimson as text (a warning line, "Time is up"). The crimson itself on the light paper;
    /// on the dark paper a lighter crimson so body-size text reaches 4.5:1.
    static func warningText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#F06A82") : warning
    }
}
