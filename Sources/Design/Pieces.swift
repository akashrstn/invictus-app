import SwiftUI

// Small drawn pieces of the look: a block's icon tile, the wave of time gone, the tick that draws
// itself, and the card that closes to a circle.

extension Block {
    /// The picture on the block's tile: what it links to, then what its title is about, then its kind.
    var symbol: String { Block.symbol(title: title, kind: kind, linkType: linkType) }

    static func symbol(title: String, kind: String, linkType: String?) -> String {
        switch linkType {
        case "recipe": return "fork.knife"
        case "split": return "dumbbell"
        default: break
        }
        let words = Set(title.lowercased().split { !$0.isLetter }.map(String.init))
        for (keys, symbol) in Block.symbolWords where !words.isDisjoint(with: keys) { return symbol }
        switch kind {
        case "study": return "book"
        case "health": return "heart"
        case "free": return "sun.max"
        case "fixed": return "calendar"
        default: return linkType == "routine" ? "repeat" : "leaf"
        }
    }

    private static let symbolWords: [(Set<String>, String)] = [
        (["teeth", "tooth", "floss"], "mouth"),
        (["water", "drink"], "drop"),
        (["medication", "supplements", "vitamins", "pills"], "pills"),
        (["skin", "shower", "face"], "sparkles"),
        (["hair", "beard"], "comb"),
        (["gym", "lift", "workout"], "dumbbell"),
        (["breakfast", "lunch", "dinner", "cook", "meal"], "fork.knife"),
        (["shift", "work", "interview", "apply"], "briefcase"),
        (["walk", "run", "hike"], "figure.walk"),
        (["email", "emails", "reply"], "envelope"),
        (["shop", "shopping", "groceries"], "cart"),
        (["read", "write", "study", "revise", "lecture"], "book"),
    ]
}

/// A block's icon on a tile tinted with its area colour.
struct AreaTile: View {
    let symbol: String
    let area: BlockArea
    var quiet = false
    /// On a card that is itself the area's colour.
    var onFill = false
    var size: CGFloat = 38
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let plain = quiet || area == .neutral
        let colour = area.fill(palette)
        Image(systemName: symbol)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(onFill ? area.ink(palette) : plain ? palette.muted : (scheme == .dark ? colour : colour.mix(with: .black, by: 0.38)))
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                .fill(onFill ? Color.white.opacity(0.26) : plain ? palette.neutral : colour.opacity(scheme == .dark ? 0.2 : 0.16)))
            .accessibilityHidden(true)
    }
}

/// How far through its time a block is, as a row of thin bars that stand up where it is now.
struct TimeWave: View, Animatable {
    var progress: Double
    let ink: Color

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let count = 45
            let step = size.width / CGFloat(count)
            let at = progress * Double(count - 1)
            for index in 0..<count {
                let away = Double(index) - at
                let lift = exp(-away * away / 5)
                let height = size.height * CGFloat(0.42 + 0.58 * lift)
                let bar = CGRect(x: step * CGFloat(index) + (step - 2.5) / 2, y: (size.height - height) / 2, width: 2.5, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.25),
                             with: .color(ink.opacity(Double(index) <= at ? 0.95 : 0.34)))
            }
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }
}

/// A rounded card that closes to a circle in its middle.
struct ClosingShape: Shape {
    let radius: CGFloat
    /// 0 is the card, 1 the circle.
    var closed: CGFloat
    var circle: CGFloat = 76

    var animatableData: CGFloat {
        get { closed }
        set { closed = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let share = min(max(closed, 0), 1)
        let width = rect.width + (circle - rect.width) * share
        let height = rect.height + (circle - rect.height) * share
        let box = CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        return Path(roundedRect: box, cornerRadius: radius + (circle / 2 - radius) * share, style: .continuous)
    }
}

/// A tick, drawn from its left end with `trim`.
struct TickShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.minY + rect.height * 0.54))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.41, y: rect.minY + rect.height * 0.76))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.82, y: rect.minY + rect.height * 0.28))
        return path
    }
}

/// How round a row's corners are: rows of a group share one outline, with small corners between them.
struct RowCorners: Equatable {
    static let outer: CGFloat = 24
    static let inner: CGFloat = 7

    var top = RowCorners.outer
    var bottom = RowCorners.outer

    var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom,
                               topTrailingRadius: top, style: .continuous)
    }
}

private struct RowCornersKey: EnvironmentKey {
    static let defaultValue = RowCorners()
}

private struct LandingStartKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

extension EnvironmentValues {
    var rowCorners: RowCorners {
        get { self[RowCornersKey.self] }
        set { self[RowCornersKey.self] = newValue }
    }

    /// While a block is dragged: when it would start if he let go.
    var landingStart: Date? {
        get { self[LandingStartKey.self] }
        set { self[LandingStartKey.self] = newValue }
    }
}

/// The highlight that moves to what he chose. With Reduce Motion it fades there instead.
struct Glides: ViewModifier {
    let id: String
    let space: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(id: String, in space: Namespace.ID) {
        self.id = id
        self.space = space
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            content.transition(.opacity)
        } else {
            content.matchedGeometryEffect(id: id, in: space)
        }
    }
}
