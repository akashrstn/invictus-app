import AppIntents
import SwiftUI

// The pieces the card and the widgets are drawn from, in the app's own look: near-black, one light
// rising from the foot in the area's colour, and one white button.

enum CardInk {
    static let card = SharedColor.color(hex: "#131418")
    static let ink = SharedColor.color(hex: "#F3F3F6")
    static let soft = SharedColor.color(hex: "#C9CBD4")
    static let muted = SharedColor.color(hex: "#A3A5AF")
    static let button = SharedColor.color(hex: "#0B0C0F")
    static let faint = Color.white.opacity(0.24)
    /// For a block without a light of its own, and for free time.
    static let plainLight = ["#262A3A", "#8089A8", "#D5DAEA", "#9A93C8"]

    static func colour(_ light: [String]?, _ tone: Tone) -> Color {
        let all = light?.count == 4 ? light! : plainLight
        return SharedColor.color(hex: all[tone.rawValue])
    }

    enum Tone: Int { case deep, main, light, side }
}

/// The still light of a card. A widget cannot move it.
struct CardLight: View {
    let light: [String]?
    /// How high it stands: 1 as while a block runs.
    var level: CGFloat = 1

    var body: some View {
        GeometryReader { space in
            let size = space.size
            ZStack {
                CardInk.card
                glow(.deep, 0.95, x: 0.5, y: 1.18, width: 1.2, height: 0.95, in: size)
                glow(.main, 0.5, x: 0.22, y: 1.12, width: 0.7, height: 0.62, in: size)
                glow(.side, 0.45, x: 0.18, y: 1.12, width: 0.4, height: 0.4, in: size)
                glow(.main, 0.6, x: 0.78, y: 1.08, width: 0.6, height: 0.52, in: size)
                glow(.light, 0.7, x: 0.78, y: 1.1, width: 0.34, height: 0.3, in: size)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }

    /// One soft ellipse, its middle and its reach as parts of the card.
    private func glow(_ tone: CardInk.Tone, _ strength: Double, x: CGFloat, y: CGFloat,
                      width: CGFloat, height: CGFloat, in size: CGSize) -> some View {
        let colour = CardInk.colour(light, tone)
        return Ellipse()
            .fill(EllipticalGradient(colors: [colour.opacity(strength), colour.opacity(strength * 0.45), colour.opacity(0)],
                                     center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
            .frame(width: size.width * width * 2, height: size.height * height * level * 2)
            .position(x: size.width * x, y: size.height * y)
    }
}

/// The block's icon on a tile tinted with its colour.
struct CardTile: View {
    let symbol: String
    let light: [String]?
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(CardInk.colour(light, .light))
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                .fill(CardInk.colour(light, .main).opacity(0.22)))
            .accessibilityHidden(true)
    }
}

/// The time left, counting by itself: nothing here can run code to redraw. Past its end it counts up.
struct CardClock: View {
    let from: Date
    let to: Date
    var isOver = false
    let size: CGFloat
    var colour: Color = CardInk.ink

    var body: some View {
        Group {
            if isOver {
                Text(to, style: .timer)
            } else {
                Text(timerInterval: min(from, to)...to, countsDown: true)
            }
        }
        .font(.system(size: size, weight: .semibold))
        .monospacedDigit()
        .tracking(-size * 0.03)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(colour)
    }
}

/// Time gone, as the 45 ticks of the Now card. iOS moves its own bar by itself; the ticks are cut from it.
struct CardTicks: View {
    let from: Date
    let to: Date
    var isOver = false
    var colour: Color = .white

    static let count = 45

    private var shape: some View {
        HStack(spacing: 0) {
            ForEach(0..<CardTicks.count, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                Capsule().frame(width: 3)
            }
        }
    }

    var body: some View {
        ZStack {
            shape.foregroundStyle(CardInk.faint)
            Group {
                if isOver {
                    colour
                } else {
                    ProgressView(timerInterval: min(from, to)...to, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .progressViewStyle(.linear)
                        .tint(colour)
                        // The bar is 4 points high; the ticks are 14.
                        .scaleEffect(x: 1, y: 6)
                }
            }
            .mask { shape }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// A routine's steps, the ones done filled.
struct CardSteps: View {
    let done: Int
    let count: Int
    let colour: Color

    var body: some View {
        HStack(spacing: count > 12 ? 3 : 6) {
            ForEach(0..<max(count, 1), id: \.self) { index in
                Capsule().fill(index < done ? colour : CardInk.faint)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// The pill on a card's button. One is white; a second beside it is quiet.
struct CardPill: View {
    let title: String
    var symbol: String?
    var isQuiet = false
    var fills = false

    var body: some View {
        HStack(spacing: 7) {
            if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)) }
            Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(isQuiet ? Color.white : CardInk.button)
        .padding(.horizontal, 18)
        .frame(maxWidth: fills ? .infinity : nil)
        .frame(height: 44)
        .background(Capsule().fill(isQuiet ? Color.white.opacity(0.16) : Color.white))
        .contentShape(Capsule())
    }
}
