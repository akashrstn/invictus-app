import SwiftUI
import UIKit

// Hand-written shared pieces built on the generated tokens.

extension Font {
    /// Display type: the system face at a medium weight.
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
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
/// Secondary: the same pill with ink at 8%, or `pane` on a coloured card. Disabled, either is quiet words on that wash.
struct PillButtonStyle: ButtonStyle {
    var primary = true
    var pane: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, primary: primary, pane: pane)
    }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    let pane: Color?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let solid = primary && isEnabled
        configuration.label
            .scaledFont(Tokens.Text.md, weight: .semibold)
            .foregroundStyle(solid ? palette.buttonInk : isEnabled ? palette.ink : palette.muted)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control)
            .padding(.horizontal, Tokens.Space.s4)
            .background(Capsule().fill(solid ? palette.button : pane ?? palette.ink.opacity(Tokens.Alpha.wash)))
            .contentShape(Capsule())
            .modifier(PressScale(pressed: configuration.isPressed))
    }
}

/// What a finger on a button does: it gives a little, at once, and springs back.
struct PressScale: ViewModifier {
    let pressed: Bool
    var scale: CGFloat = 0.97
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? scale : 1)
            .opacity(pressed && reduceMotion ? Tokens.Alpha.pressed : 1)
            .animation(Motion.press(reduceMotion), value: pressed)
    }
}

/// The hairline of light round a card on the dark paper; on the light paper a card is lifted by a
/// soft shadow instead.
struct CardEdge<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            shape.strokeBorder((scheme == .dark ? Color.white : Color.black)
                .opacity(contrast == .increased ? 0.4 : scheme == .dark ? 0.055 : 0.035), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

/// Glass for what floats over the page: the tab bar, the pill at the top. Snapshots cannot draw
/// glass, so there it is the sheet paper.
struct FloatingGlass: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let palette = Tokens.Palette.for(scheme)
        if isSnapshot || reduceTransparency {
            content.card(Tokens.Radius.pill, fill: palette.paper2)
        } else {
            // Tinted with the paper, so words on it read over anything that scrolls under.
            content.glassEffect(.regular.tint(palette.paper2.opacity(0.72)), in: Capsule())
        }
    }
}

extension View {
    /// A card: the card paper, its corner and its edge.
    func card(_ radius: CGFloat = Tokens.Radius.card, fill: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(fill)).modifier(CardEdge(shape: shape))
    }
}

/// The hairline between two rows of a card, inset on both sides. `leading` starts it at the words, past an icon.
struct RowDivider: View {
    var leading: CGFloat = Tokens.Space.s4
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle()
            .fill(Tokens.Palette.for(scheme).ink.opacity(Tokens.Alpha.rule))
            .frame(height: 1)
            .padding(.leading, leading)
            .padding(.trailing, Tokens.Space.s4)
            .accessibilityHidden(true)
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
/// a text style, so 17 stays 17 at the default size. `display` is a touch tighter.
private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight
    let tight: Bool
    let monospacedDigits: Bool

    init(size: CGFloat, weight: Font.Weight, tight: Bool, relativeTo style: Font.TextStyle, monospacedDigits: Bool) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
        self.tight = tight
        self.monospacedDigits = monospacedDigits
    }

    func body(content: Content) -> some View {
        let font = Font.system(size: size, weight: weight)
        content.font(monospacedDigits ? font.monospacedDigit() : font)
            .tracking(tight ? -size * 0.016 : 0)
    }
}

extension View {
    /// Body text at a token size that follows Dynamic Type.
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body,
                    digits: Bool = false) -> some View {
        modifier(ScaledFont(size: size, weight: weight, tight: false, relativeTo: style, monospacedDigits: digits))
    }

    /// Display type at a token size that follows Dynamic Type.
    func scaledDisplay(_ size: CGFloat, weight: Font.Weight = .semibold, relativeTo style: Font.TextStyle = .title,
                       digits: Bool = true) -> some View {
        modifier(ScaledFont(size: size, weight: weight, tight: true, relativeTo: style, monospacedDigits: digits))
    }
}

/// A button that is only a word (Done, Close, Undo), pressable over the full touch size. A frame set
/// around such a button does not count: only the word itself would take the press.
struct TextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    /// Paper behind the clock and a short fade under it, so a page never scrolls through the time.
    func statusBarPaper(_ paper: Color) -> some View {
        overlay(alignment: .top) {
            VStack(spacing: 0) {
                paper.ignoresSafeArea(edges: .top).frame(height: 0)
                LinearGradient(colors: [paper, paper.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 14)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Motion

/// One shared set of motion, so everything in the app feels like one material: a press answers in
/// 140 ms, what moves settles on one spring with a hint of bounce, and what opens slows down to a
/// stop. A spring keeps a gesture's speed and can be caught mid-flight. With Reduce Motion
/// everything is a 150 ms fade and nothing slides or scales.
enum Motion {
    static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.22, y: 1), endControlPoint: UnitPoint(x: 0.36, y: 1))
    /// How long the settling spring seems to take.
    static let settleDuration: Double = 0.42
    static let fade: Animation = .easeOut(duration: 0.15)

    static func press(_ reduce: Bool) -> Animation { reduce ? fade : .spring(duration: Tokens.Duration.micro, bounce: 0) }
    /// Something changes in place: a row opens, a word swaps.
    static func state(_ reduce: Bool) -> Animation { reduce ? fade : .spring(duration: 0.34, bounce: 0.08) }
    /// A screen or a panel opens or closes.
    static func screen(_ reduce: Bool) -> Animation { reduce ? fade : .timingCurve(curve, duration: Tokens.Duration.long) }
    /// Something moves to a new place, by itself or let go by a finger.
    static func settle(_ reduce: Bool) -> Animation { reduce ? fade : .spring(duration: settleDuration, bounce: 0.2) }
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

    // Kept: a new generator each time starts the motor cold, and the tick lags the finger.
    @MainActor private static let light = UIImpactFeedbackGenerator(style: .light)
    @MainActor private static let soft = UIImpactFeedbackGenerator(style: .soft)
    @MainActor private static let selection = UISelectionFeedbackGenerator()
    @MainActor private static let notice = UINotificationFeedbackGenerator()

    @MainActor
    static func play(_ haptic: Haptic, defaults: UserDefaults = .standard) {
        guard isEnabled(defaults) else { return }
        switch kind(haptic) {
        case .impactLight: light.impactOccurred()
        case .impactSoft: soft.impactOccurred()
        case .selection:
            selection.selectionChanged()
            // More ticks usually follow.
            selection.prepare()
        case .success: notice.notificationOccurred(.success)
        case .error: notice.notificationOccurred(.error)
        }
    }
}

extension Tokens {
    /// The outline round a missed block.
    static func missedLine(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#FF5A5F") : Color(hex: "#E5383B")
    }

    /// Crimson as text (a warning line, "Time is up"). The crimson itself on the light paper;
    /// on the dark paper a lighter crimson so body-size text reaches 4.5:1.
    static func warningText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? warningDark : warning
    }
}
