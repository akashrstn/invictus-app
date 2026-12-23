import SwiftUI
import UIKit

// The touches on a block in the agenda. They are UIKit recognizers because a SwiftUI drag inside a
// scroll view either stops the page scrolling or never gets the touch: these two decide at the
// first movement and leave everything else to the scroll view.

/// A sideways pan. A touch that starts moving up or down is left to the page.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    var onChange: (CGFloat) -> Void
    /// The distance and the speed when he lets go; zero for both when it was interrupted.
    var onEnd: (_ distance: CGFloat, _ speed: CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let moved = pan.translation(in: pan.view)
            let speed = pan.velocity(in: pan.view)
            let way = moved == .zero ? speed : moved
            return abs(way.x) > abs(way.y) * 1.3
        }

        /// The page's own scroll waits until this one has said no, which it does at once.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let moved = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed: onChange(moved)
        case .ended: onEnd(moved, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: onEnd(0, 0)
        default: break
        }
    }
}

/// Press and hold, then drag up or down. Reports how far the finger is from where it was held.
struct HoldAndDrag: UIGestureRecognizerRepresentable {
    var onBegin: () -> Void
    var onMove: (CGFloat) -> Void
    /// True when he let go; false when it was interrupted.
    var onEnd: (Bool) -> Void

    final class Coordinator {
        var from: CGFloat = 0
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.35
        return hold
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let y = recognizer.location(in: nil).y
        switch recognizer.state {
        case .began:
            context.coordinator.from = y
            onBegin()
        case .changed:
            onMove(y - context.coordinator.from)
        case .ended:
            onEnd(true)
        case .cancelled, .failed:
            onEnd(false)
        default:
            break
        }
    }
}

/// When a sideways swipe counts: far enough, or a clear flick in the same direction.
enum SwipeRule {
    static let distance: CGFloat = 88
    static let flick: CGFloat = 700

    enum Outcome: Equatable { case none, right, left }

    static func outcome(distance moved: CGFloat, speed: CGFloat, right: Bool, left: Bool) -> Outcome {
        let flicked = abs(speed) > flick && abs(moved) > 24 && (speed > 0) == (moved > 0)
        guard abs(moved) >= distance || flicked else { return .none }
        if moved > 0 { return right ? .right : .none }
        return left ? .left : .none
    }

    /// The card follows the finger; past the point where it counts it gets heavier, and a side
    /// with nothing on it barely gives.
    static func shown(_ moved: CGFloat, right: Bool, left: Bool) -> CGFloat {
        let allowed = moved > 0 ? right : left
        if !allowed { return moved * 0.12 }
        let far = abs(moved)
        let eased = far <= distance ? far : distance + (far - distance) * 0.55
        return moved < 0 ? -eased : eased
    }
}

/// A card he can swipe: right to reschedule, left for not needed. What it will do shows behind it
/// as it moves and fills in once letting go would do it.
struct SwipeCard<Content: View>: View {
    /// Nil: nothing on that side.
    let onRight: (() -> Void)?
    let onLeft: (() -> Void)?
    let radius: CGFloat
    let content: Content

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @State private var offset: CGFloat = 0
    @State private var armed = false
    @State private var width: CGFloat = 400

    init(onRight: (() -> Void)?, onLeft: (() -> Void)?, radius: CGFloat = Tokens.Radius.card,
         @ViewBuilder content: () -> Content) {
        self.onRight = onRight
        self.onLeft = onLeft
        self.radius = radius
        self.content = content()
    }

    var body: some View {
        if isSnapshot || (onRight == nil && onLeft == nil) {
            content
        } else {
            content
                .offset(x: offset)
                .background { behind }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .gesture(SidewaysPan(onChange: moved, onEnd: ended))
        }
    }

    private var behind: some View {
        let palette = Tokens.Palette.for(scheme)
        let right = offset >= 0
        return HStack(spacing: Tokens.Space.s2) {
            if !right { Spacer(minLength: 0) }
            Image(systemName: right ? "calendar.badge.clock" : "xmark")
                .font(.system(size: 17, weight: .semibold))
                .scaleEffect(armed ? 1.12 : 0.9)
            Text(right ? "Reschedule" : "Not needed")
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .lineLimit(1)
                .opacity(armed ? 1 : 0)
            if right { Spacer(minLength: 0) }
        }
        .foregroundStyle(armed ? palette.buttonInk : palette.ink)
        .padding(.horizontal, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(armed ? palette.button : palette.neutral))
        .opacity(offset == 0 ? 0 : 1)
        .animation(Motion.press(reduceMotion), value: armed)
        .accessibilityHidden(true)
    }

    private func moved(_ distance: CGFloat) {
        offset = SwipeRule.shown(distance, right: onRight != nil, left: onLeft != nil)
        let counts = SwipeRule.outcome(distance: distance, speed: 0, right: onRight != nil, left: onLeft != nil) != .none
        if counts != armed {
            armed = counts
            if counts { Haptics.play(.drop) }
        }
    }

    private func ended(_ distance: CGFloat, _ speed: CGFloat) {
        let outcome = SwipeRule.outcome(distance: distance, speed: speed, right: onRight != nil, left: onLeft != nil)
        switch outcome {
        case .left:
            withAnimation(Motion.settle(reduceMotion)) { offset = -width - 40 } completion: {
                onLeft?()
                // If the row stays (the change was refused), the card is back in place.
                offset = 0
                armed = false
            }
        case .right, .none:
            withAnimation(Motion.settle(reduceMotion)) {
                offset = 0
                armed = false
            }
            if outcome == .right { onRight?() }
        }
    }
}
