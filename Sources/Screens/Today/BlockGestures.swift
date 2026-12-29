import SwiftUI
import UIKit

// The touches on a block in the agenda. They are UIKit recognizers because a SwiftUI drag inside a
// scroll view either stops the page scrolling or never gets the touch: these two decide at the
// first movement and leave everything else to the scroll view.

/// The end of a swipe or a hold is also a finger lifting off the card, which its button takes for a
/// tap. While one runs, and for a moment after it, a card ignores taps.
@MainActor
enum CardTouch {
    private static var busyUntil: TimeInterval = 0
    private static var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Not for ever: a touch that never reports its end must not leave the cards dead.
    static func moving(for seconds: TimeInterval = 10) { busyUntil = uptime + seconds }
    static func ended() { busyUntil = uptime + 0.3 }
    static var ignoresTaps: Bool { uptime < busyUntil }
}

/// What a card's two swipes do, handed down to the part of the card VoiceOver lands on.
struct CardSwipes {
    var reschedule: (() -> Void)?
    var remove: (() -> Void)?
}

private struct CardSwipesKey: EnvironmentKey {
    static var defaultValue: CardSwipes { CardSwipes() }
}

extension EnvironmentValues {
    var cardSwipes: CardSwipes {
        get { self[CardSwipesKey.self] }
        set { self[CardSwipesKey.self] = newValue }
    }
}

/// The swipes as VoiceOver actions. For the element itself: on the card around it they are not found.
struct SwipesAsActions: ViewModifier {
    @Environment(\.cardSwipes) private var swipes

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if let reschedule = swipes.reschedule { Button("Reschedule", action: reschedule) }
            if let remove = swipes.remove { Button("Not Needed", action: remove) }
        }
    }
}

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
        case .began, .changed:
            CardTouch.moving()
            onChange(moved)
        case .ended:
            CardTouch.ended()
            onEnd(moved, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed:
            CardTouch.ended()
            onEnd(0, 0)
        default: break
        }
    }
}

/// Press and hold, then drag up or down. Reports how far the finger is from where it was held, on
/// the page: near the top or bottom edge the page scrolls under it, and that counts too.
struct HoldAndDrag: UIGestureRecognizerRepresentable {
    var onBegin: () -> Void
    var onMove: (CGFloat) -> Void
    /// True when he let go; false when it was interrupted.
    var onEnd: (Bool) -> Void

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The card is a button, whose own touch starts first and would keep the hold from ever
        /// starting: the two go side by side (CardTouch drops the tap that ends a hold). The page's
        /// scroll and the sideways swipe still give way to a hold, and the hold to them.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(other is UIPanGestureRecognizer)
        }

        private var onMove: (CGFloat) -> Void = { _ in }
        private var from: CGFloat = 0
        private var finger: CGFloat = 0
        /// The page being scrolled. Nil when it was not found: then it stays still, as a drag needs no more.
        private weak var page: UIScrollView?
        private var pageFrom: CGFloat = 0
        private var frames: Task<Void, Never>?

        func begin(at y: CGFloat, page: UIScrollView?, onMove: @escaping (CGFloat) -> Void) {
            from = y
            finger = y
            self.page = page
            pageFrom = page?.contentOffset.y ?? 0
            self.onMove = onMove
            frames?.cancel()
            frames = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    guard self != nil else { return }
                    self?.frame()
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
        }

        func move(to y: CGFloat, onMove: @escaping (CGFloat) -> Void) {
            finger = y
            self.onMove = onMove
            report()
        }

        func end() {
            frames?.cancel()
            frames = nil
            CardTouch.ended()
        }

        private func report() {
            onMove(finger - from + (page?.contentOffset.y ?? 0) - pageFrom)
        }

        private func frame() {
            CardTouch.moving(for: 0.3)
            guard let page, let window = page.window else { return }
            let shown = page.convert(page.bounds, to: window)
            let inset = page.adjustedContentInset
            // The floating tab bar covers the foot of the page.
            let step = EdgeScroll.step(y: finger, top: shown.minY + inset.top,
                                       bottom: shown.maxY - Tokens.Size.tabbar - Tokens.Space.s4)
            // Only the way he is dragging: a card held near an edge does not set off by itself.
            guard step * (finger - from) > 0, abs(finger - from) > 8 else { return }
            let first = -inset.top
            let last = max(first, page.contentSize.height + inset.bottom - page.bounds.height)
            let next = min(max(page.contentOffset.y + step, first), last)
            guard next != page.contentOffset.y else { return }
            page.contentOffset.y = next
            report()
        }

        /// The scroll view the touch is in: above the recognizer's own view, or above what is under the
        /// finger when SwiftUI keeps the recognizer further out.
        static func page(under recognizer: UIGestureRecognizer) -> UIScrollView? {
            let touched = recognizer.view?.window?.hitTest(recognizer.location(in: nil), with: nil)
            for start in [recognizer.view, touched] {
                var view = start
                while let current = view {
                    if let scroll = current as? UIScrollView, scroll.contentSize.height > scroll.bounds.height { return scroll }
                    view = current.superview
                }
            }
            return nil
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.35
        hold.delegate = context.coordinator
        return hold
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let y = recognizer.location(in: nil).y
        switch recognizer.state {
        case .began:
            context.coordinator.begin(at: y, page: Coordinator.page(under: recognizer), onMove: onMove)
            onBegin()
        case .changed:
            context.coordinator.move(to: y, onMove: onMove)
        case .ended:
            context.coordinator.end()
            onEnd(true)
        case .cancelled, .failed:
            context.coordinator.end()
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

/// What a swipe either way means on a card that only has the one: it goes, and these are its words.
struct SwipeAway {
    let title: String
    let symbol: String
}

/// A card he can swipe: right to reschedule, left for not needed. What it will do shows behind it
/// as it moves and fills in once letting go would do it.
struct SwipeCard<Content: View>: View {
    /// Nil: nothing on that side.
    let onRight: (() -> Void)?
    let onLeft: (() -> Void)?
    let radius: CGFloat
    /// Set: both ways do the same, in these words, and the card goes off whichever way he swipes it.
    let away: SwipeAway?
    let content: Content

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @State private var offset: CGFloat = 0
    @State private var armed = false
    /// With Reduce Motion the card fades instead of flying off.
    @State private var faded = false
    @State private var width: CGFloat = 400

    init(onRight: (() -> Void)?, onLeft: (() -> Void)?, radius: CGFloat = Tokens.Radius.card,
         away: SwipeAway? = nil, @ViewBuilder content: () -> Content) {
        self.onRight = onRight
        self.onLeft = onLeft
        self.radius = radius
        self.away = away
        self.content = content()
    }

    var body: some View {
        if isSnapshot || (onRight == nil && onLeft == nil) {
            content
        } else {
            content
                .environment(\.cardSwipes, away == nil ? CardSwipes(reschedule: onRight, remove: onLeft) : CardSwipes())
                .offset(x: offset)
                .opacity(faded ? 0 : 1)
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
            Image(systemName: away?.symbol ?? (right ? "calendar.badge.clock" : "xmark"))
                .font(.system(size: 17, weight: .semibold))
                .scaleEffect(armed ? 1.12 : 0.9)
            Text(away?.title ?? (right ? "Reschedule" : "Not Needed"))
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
        let leaves = outcome == .left || (outcome == .right && away != nil)
        if leaves {
            let side: CGFloat = outcome == .left ? -1 : 1
            withAnimation(Motion.settle(reduceMotion, speed: side * speed, distance: width + 40 - abs(offset))) {
                if reduceMotion { faded = true } else { offset = side * (width + 40) }
            } completion: {
                if outcome == .left { onLeft?() } else { onRight?() }
                // Out of sight until the row has faded. If the row stays, the card comes back.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    withAnimation(Motion.state(reduceMotion)) {
                        offset = 0
                        armed = false
                        faded = false
                    }
                }
            }
        } else {
            withAnimation(Motion.settle(reduceMotion)) {
                offset = 0
                armed = false
            }
            if outcome == .right { onRight?() }
        }
    }
}
