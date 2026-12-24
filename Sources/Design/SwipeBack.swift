import SwiftUI
import UIKit

/// When letting go of a swipe back goes back: past half the width, or on its way there at the
/// speed the finger had. A flick to the left always stays.
enum SwipeBackRule {
    /// How far ahead the finger's speed is followed, in seconds.
    static let lookAhead: CGFloat = 0.2

    static func goesBack(distance: CGFloat, velocity: CGFloat, width: CGFloat) -> Bool {
        guard width > 0, distance > 0 else { return false }
        return distance + velocity * lookAhead > width / 2
    }
}

private struct FrontScreenKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False on a tab that is not the one showing. All tabs stay built, and a swipe on one must
    /// not go back on another.
    var isFrontScreen: Bool {
        get { self[FrontScreenKey.self] }
        set { self[FrontScreenKey.self] = newValue }
    }
}

extension View {
    /// A screen lying over the one it was opened from: on its own paper, and dragged off from the
    /// left edge of the phone. The screen slides off on a spring that carries the finger's movement
    /// on, and `back` runs once it is off. Put the transition after this. Only the top screen listens for the swipe.
    func pushedScreen(paper: Color, isTop: Bool, back: @escaping () -> Void) -> some View {
        modifier(PushedScreen(paper: paper, isTop: isTop, back: back))
    }

    /// Under another screen: still drawn (a swipe back shows it) but out of reach of touches and
    /// VoiceOver.
    func covered(_ covered: Bool) -> some View {
        allowsHitTesting(!covered).accessibilityHidden(covered)
    }
}

private struct PushedScreen: ViewModifier {
    let paper: Color
    let isTop: Bool
    let back: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFrontScreen) private var isFrontScreen
    @State private var dragged: CGFloat = 0
    /// Let go of, and on its way off.
    @State private var isLeaving = false

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(paper.ignoresSafeArea())
            .contentShape(Rectangle())
            .offset(x: dragged)
            .gesture(EdgePan(isEnabled: isTop && isFrontScreen, moved: { if !isLeaving { dragged = max(0, $0) } }, ended: { distance, velocity, width in
                if isLeaving { return }
                if SwipeBackRule.goesBack(distance: distance, velocity: velocity, width: width) {
                    leave(velocity: velocity, left: width - distance, width: width)
                } else {
                    withAnimation(Motion.settle(reduceMotion, speed: -velocity, distance: distance)) { dragged = 0 }
                }
            }))
            // VoiceOver's two-finger scrub goes back too.
            .accessibilityAction(.escape) { if isTop { back() } }
    }

    /// The screen slides itself off and is then taken away without an animation. With the slide as
    /// its transition, SwiftUI now and then kept the screen after it had gone.
    private func leave(velocity: CGFloat, left: CGFloat, width: CGFloat) {
        if reduceMotion {
            withAnimation(Motion.settle(true)) { back() }
            return
        }
        isLeaving = true
        withAnimation(Motion.settle(false, speed: velocity, distance: left)) { dragged = width }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Motion.settleDuration))
            var plain = Transaction()
            plain.disablesAnimations = true
            withTransaction(plain) { back() }
        }
    }
}

/// The system's own left-edge pan, so it gives way to nothing but the edge and vertical scrolling
/// and buttons on the screen work as before.
private struct EdgePan: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let moved: (CGFloat) -> Void
    /// Distance, speed (points a second) and the window's width. A cancelled swipe ends at 0.
    let ended: (CGFloat, CGFloat, CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let pan = UIScreenEdgePanGestureRecognizer()
        pan.edges = .left
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIScreenEdgePanGestureRecognizer, context: Context) {
        if pan.isEnabled != isEnabled { pan.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ pan: UIScreenEdgePanGestureRecognizer, context: Context) {
        // Measured in the window: the screen itself moves with the finger.
        let window = pan.view?.window
        let distance = pan.translation(in: window).x
        switch pan.state {
        case .began, .changed:
            moved(distance)
        case .ended:
            ended(distance, pan.velocity(in: window).x, window?.bounds.width ?? 0)
        case .cancelled, .failed:
            ended(0, 0, 0)
        default:
            break
        }
    }
}
