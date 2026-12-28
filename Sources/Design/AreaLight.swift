import SwiftUI
import UIKit

/// The four colours of one area's light, from the deep edge of it to its brightest point, and a
/// second colour that drifts through it.
struct LightHue {
    struct Tone {
        let red: Double, green: Double, blue: Double

        init(_ hex: UInt32) {
            red = Double((hex >> 16) & 0xFF) / 255
            green = Double((hex >> 8) & 0xFF) / 255
            blue = Double(hex & 0xFF) / 255
        }

        private init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// This much of the way to another tone.
        func to(_ other: Tone, _ share: Double) -> Tone {
            let part = min(max(share, 0), 1)
            return Tone(red: red + (other.red - red) * part, green: green + (other.green - green) * part,
                        blue: blue + (other.blue - blue) * part)
        }

        var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }

        /// "#RRGGBB", for the widget.
        var hex: String {
            String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
        }

        static let white = Tone(0xFFFFFF)
    }

    let deep: Tone, main: Tone, light: Tone, side: Tone

    /// As the widget and the Live Activity take it.
    var hexes: [String] { [deep, main, light, side].map(\.hex) }
}

extension LightHue {
    /// A light made from one accent, for the gym's split days.
    init(accent: Tone, side: Tone) {
        self.init(deep: accent.to(Tone(0x08090B), 0.68), main: accent, light: accent.to(.white, 0.45), side: side)
    }
}

extension BlockArea {
    var light: LightHue {
        switch self {
        case .education: return LightHue(deep: .init(0x0B2A8F), main: .init(0x3FAFF3), light: .init(0x8FF4FF), side: .init(0xB098FA))
        case .faith: return LightHue(deep: .init(0x3B1B8C), main: .init(0xA585FA), light: .init(0xE6D6FF), side: .init(0x726EFF))
        case .interests: return LightHue(deep: .init(0x043F55), main: .init(0x0CA3A9), light: .init(0x7DF5DC), side: .init(0x3FAFF3))
        case .free: return LightHue(deep: .init(0x03453F), main: .init(0x08C6AB), light: .init(0xA5FFE4), side: .init(0x3FAFF3))
        case .adventures: return LightHue(deep: .init(0x24148F), main: .init(0x726EFF), light: .init(0xC3B4FF), side: .init(0x3FAFF3))
        case .applications: return LightHue(deep: .init(0x3B1B8C), main: .init(0xA585FA), light: .init(0xE6D6FF), side: .init(0x726EFF))
        case .neutral: return LightHue(deep: .init(0x262A3A), main: .init(0x8089A8), light: .init(0xD5DAEA), side: .init(0x9A93C8))
        }
    }
}

/// The light's own time: it stands still while the light is out of sight.
private final class LightClock {
    private var restedAt: TimeInterval?
    private var skipped: TimeInterval = 0

    func time(_ now: TimeInterval, resting: Bool) -> TimeInterval {
        if resting {
            let at = restedAt ?? now
            restedAt = at
            return at - skipped
        }
        if let at = restedAt { skipped += now - at }
        restedAt = nil
        return now - skipped
    }
}

/// One soft body of coloured light that rises from the foot of a card and slowly drifts. It is the
/// only glow in the app and it stays inside the thing it belongs to: the block on now. On the dark
/// paper nothing bright reaches the upper part, where the words are.
///
/// `level` is how high it stands (0 to about 0.5), `flood` fills the whole card with it (Done).
struct AreaLight: View, Animatable {
    let hue: LightHue
    var level: Double
    var flood: Double = 0
    var moving = true
    /// What it rises over: the card, or the whole page inside a block.
    var overPage = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.isFrontScreen) private var isFront
    @State private var clock = LightClock()

    init(hue: LightHue, level: Double, flood: Double = 0, moving: Bool = true, overPage: Bool = false) {
        self.hue = hue
        self.level = level
        self.flood = flood
        self.moving = moving
        self.overPage = overPage
    }

    init(area: BlockArea, level: Double, flood: Double = 0, moving: Bool = true, overPage: Bool = false) {
        self.init(hue: area.light, level: level, flood: flood, moving: moving, overPage: overPage)
    }

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(level, flood) }
        set {
            level = newValue.first
            flood = newValue.second
        }
    }

    var body: some View {
        let still = !moving || reduceMotion || isSnapshot
        // Out of sight it stops where it is, so it does not jump when it is seen again.
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: still || !isFront)) { context in
            mesh(at: still ? 4 : clock.time(context.date.timeIntervalSinceReferenceDate, resting: !isFront).truncatingRemainder(dividingBy: 3600))
        }
        .overlay { grain }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func mesh(at time: Double) -> some View {
        MeshGradient(width: 4, height: 4, points: points(time), colors: colors, smoothsColors: true)
    }

    /// The corners and edges stay on the card; the inner points wander a little, each at its own pace.
    private func points(_ time: Double) -> [SIMD2<Float>] {
        func drift(_ pace: Double, _ phase: Double, _ size: Double) -> Double { sin(time * pace + phase) * size }
        let reach = min(level, 0.62)
        let top = max(0.04, 1 - reach * 1.6), middle = max(0.36, 1 - reach * 0.78)
        let sway = min(reach, 0.4) * 0.34
        let xs: [Double] = [0, 0.34, 0.68, 1]
        var out: [SIMD2<Float>] = xs.map { SIMD2(Float($0), 0) }
        for column in 0..<4 {
            let inner = column == 1 || column == 2
            let x = xs[column] + (inner ? drift(0.23, Double(column) * 2.1, 0.07) : 0)
            out.append(SIMD2(Float(x), Float(min(max(top + drift(0.31, Double(column) * 1.7, sway), 0.02), 0.94))))
        }
        for column in 0..<4 {
            let inner = column == 1 || column == 2
            let x = xs[column] + (inner ? drift(0.29, 1 + Double(column) * 1.3, 0.11) : 0)
            out.append(SIMD2(Float(x), Float(min(max(middle + drift(0.37, 2 + Double(column) * 2.4, sway), top + 0.05), 0.97))))
        }
        out += xs.enumerated().map { column, x in
            SIMD2(Float(x + (column == 1 || column == 2 ? drift(0.19, Double(column) * 3, 0.1) : 0)), 1)
        }
        return out
    }

    private var colors: [Color] {
        let dark = scheme == .dark
        let paper: LightHue.Tone = dark ? .init(overPage ? 0x08090B : 0x131418) : .init(overPage ? 0xF3F3F7 : 0xFFFFFF)
        let low: [LightHue.Tone], foot: [LightHue.Tone]
        if dark {
            low = [hue.deep.to(hue.main, 0.12), hue.deep.to(hue.main, 0.3), hue.deep.to(hue.side, 0.3), hue.deep.to(hue.side, 0.12)]
            foot = [hue.main.to(hue.side, 0.45), hue.main, hue.light.to(hue.main, 0.25), hue.main.to(hue.light, 0.35)]
        } else {
            low = [paper.to(hue.side, 0.28), paper.to(hue.light, 0.4), paper.to(hue.side, 0.4), paper.to(hue.light, 0.3)]
            foot = [hue.side.to(.white, 0.35), hue.main.to(.white, 0.35), hue.light.to(.white, 0.1), hue.main.to(.white, 0.25)]
        }
        // The flood keeps its own light and dark, so it reads as light and not as a flat colour.
        let full: [LightHue.Tone] = [
            hue.main, hue.main.to(hue.side, 0.5), hue.side, hue.main.to(hue.side, 0.3),
            hue.main.to(hue.light, 0.4), hue.main, hue.side.to(hue.main, 0.4), hue.side,
            hue.light.to(hue.main, 0.3), hue.main.to(hue.light, 0.5), hue.main, hue.main.to(hue.side, 0.4),
            hue.light, hue.light.to(hue.main, 0.4), hue.main.to(hue.light, 0.3), hue.main,
        ]
        let rest = Array(repeating: paper, count: 8) + low + foot
        return zip(rest, full).map { $0.to($1, flood).color }
    }

    /// Fine grain: it keeps the slow fade from showing bands.
    private var grain: some View {
        Image(uiImage: Grain.tile)
            .resizable(resizingMode: .tile)
            .blendMode(.overlay)
            .opacity(scheme == .dark ? 0.2 : 0.14)
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: flood > 0.5 ? 0 : 0.35), .init(color: .black, location: 0.8)],
                               startPoint: .top, endPoint: .bottom)
            }
    }
}

private enum Grain {
    /// A small square of grey noise, made once.
    static let tile: UIImage = {
        let side = 128
        var seed: UInt32 = 0x9E3779B9
        let bytes = (0..<(side * side)).map { _ -> UInt8 in
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return UInt8(truncatingIfNeeded: seed >> 11)
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return UIImage() }
        return UIImage(cgImage: image, scale: 2, orientation: .up)
    }()
}
