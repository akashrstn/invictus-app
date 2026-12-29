import SwiftUI

/// The colours of the widgets: his own board colours, solid (picked for the laptop planner on 14 Dec 2026,
/// asked for here on 29 Dec), on white or near-black. No glow, no blends.
struct WidgetInk {
    /// On the plain ground.
    let ink, soft, line, plain: Color
    /// On a board's colour.
    let onSolid, button, onButton: Color
    let page, edge, white: Color
    let isTinted: Bool

    static let black = SharedColor.color(hex: "#101114")
    static let sky = "#3FAFF3", teal = "#0C969C", indigo = "#726EFF", lavender = "#B098FA", aqua = "#08C6AB", green = "#8ED86F"

    static func set(_ scheme: ColorScheme, tinted: Bool) -> WidgetInk { tinted ? tint : scheme == .dark ? dark : light }

    private static let light = WidgetInk(ink: black, soft: black.opacity(0.69), line: black.opacity(0.11), plain: .white, onSolid: black, button: black, onButton: .white,
                                         page: .white, edge: SharedColor.color(hex: "#C9CAD2"), white: .white, isTinted: false)
    private static let dark = WidgetInk(ink: SharedColor.color(hex: "#F3F3F6"), soft: SharedColor.color(hex: "#F3F3F6").opacity(0.65),
                                        line: SharedColor.color(hex: "#F3F3F6").opacity(0.17), plain: SharedColor.color(hex: "#17181C"), onSolid: black, button: black, onButton: .white,
                                        page: SharedColor.color(hex: "#ECECF1"), edge: SharedColor.color(hex: "#A5A6B0"), white: .white, isTinted: false)
    /// A tinted or clear Home Screen paints everything in one colour and keeps only how solid it is, so
    /// here the shapes are veils and the words are solid.
    private static let tint = WidgetInk(ink: .white, soft: .white.opacity(0.75), line: .white.opacity(0.15), plain: .clear, onSolid: .white, button: .white.opacity(0.22),
                                        onButton: .white, page: .white.opacity(0.25), edge: .white.opacity(0.3), white: .white, isTinted: true)

    /// A solid colour, or its veil.
    func solid(_ hex: String, veil: Double = 0.45) -> Color { isTinted ? .white.opacity(veil) : SharedColor.color(hex: hex) }

    /// The whole ground of a widget in a colour.
    func ground(_ hex: String) -> Color { isTinted ? .clear : SharedColor.color(hex: hex) }

    /// A hole cut in a shape, down to the ground behind it.
    func hole(_ hex: String) -> Color { isTinted ? .black.opacity(0.4) : SharedColor.color(hex: hex) }

    /// The colour of a block's board, as in the app and the laptop planner.
    static func board(_ area: String?) -> String {
        switch area {
        case "education": sky
        case "interests": teal
        case "adventures": indigo
        case "applications", "faith": lavender
        default: aqua
        }
    }
}

extension Path {
    /// The path of an SVG drawing: M, L, H, V, C, S, Q and Z, absolute or relative. No arcs.
    init(svg: String) {
        var path = Path()
        var numbers: [Double] = [], command: Character = "M", at = CGPoint.zero, start = CGPoint.zero, control: CGPoint?
        let need: [Character: Int] = ["M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4, "Q": 4]

        func point(_ index: Int, _ relative: Bool) -> CGPoint {
            CGPoint(x: numbers[index] + (relative ? at.x : 0), y: numbers[index + 1] + (relative ? at.y : 0))
        }
        func run() {
            let kind = Character(command.uppercased()), relative = command.isLowercase
            guard numbers.count == need[kind] else { return }
            var next: CGPoint?
            switch kind {
            case "M": at = point(0, relative); start = at; path.move(to: at); command = relative ? "l" : "L"
            case "L": at = point(0, relative); path.addLine(to: at)
            case "H": at.x = numbers[0] + (relative ? at.x : 0); path.addLine(to: at)
            case "V": at.y = numbers[0] + (relative ? at.y : 0); path.addLine(to: at)
            case "C":
                let (a, b, end) = (point(0, relative), point(2, relative), point(4, relative))
                path.addCurve(to: end, control1: a, control2: b); next = b; at = end
            case "S":
                let a = control.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at, b = point(0, relative), end = point(2, relative)
                path.addCurve(to: end, control1: a, control2: b); next = b; at = end
            default:
                let (a, end) = (point(0, relative), point(2, relative))
                path.addQuadCurve(to: end, control: a); at = end
            }
            control = next
            numbers = []
        }
        for match in svg.matches(of: #/[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)/#) {
            if let number = Double(match.output) {
                numbers.append(number)
                run()
            } else if let letter = match.output.first {
                command = letter
                control = nil
                if letter == "Z" || letter == "z" { path.closeSubpath(); at = start }
            }
        }
        self = path
    }
}

/// Canvas calls in the units of the drawings: 170 high, 170 or 364 wide.
extension GraphicsContext {
    func fill(_ svg: String, _ color: Color) { fill(Path(svg: svg), with: .color(color)) }

    func line(_ svg: String, _ color: Color, _ width: Double, dash: [CGFloat] = []) {
        stroke(Path(svg: svg), with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }

    func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double, _ color: Color) {
        fill(Path(roundedRect: CGRect(x: x, y: y, width: max(0, width), height: height), cornerRadius: min(radius, max(0, width) / 2), style: .continuous), with: .color(color))
    }

    func dot(_ x: Double, _ y: Double, _ radius: Double, _ color: Color) { fill(circle(x, y, radius), with: .color(color)) }

    func circle(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    func moved(_ x: Double, _ y: Double) -> GraphicsContext {
        var copy = self
        copy.translateBy(x: x, y: y)
        return copy
    }

    func house(_ color: Color, hole: Color) {
        fill("M5 20 21 6l16 14v18c0 2-1 3-3 3H8c-2 0-3-1-3-3z", color)
        line("M5 20 21 6l16 14v18c0 2-1 3-3 3H8c-2 0-3-1-3-3z", color, 3)
        fill("M16 41V29c0-3 2-5 5-5s5 2 5 5v12z", hole)
    }

    func pin(_ color: Color, hole: Color) {
        fill("M19 2C27.3 2 34 8.7 34 17c0 11-15 26-15 26S4 28 4 17C4 8.7 10.7 2 19 2z", color)
        dot(19, 17, 6, hole)
    }

    func mug(_ color: Color, inside: Color) {
        line("M52 26h8c6 0 11 5 11 11s-5 11-11 11h-10", color, 5)
        fill("M8 18h46v30c0 9-7 16-16 16H24C15 64 8 57 8 48z", inside)
        line("M8 18h46v30c0 9-7 16-16 16H24C15 64 8 57 8 48z", color, 3)
        line("M20 10c-4-5 4-7 0-13M31 10c-4-5 4-7 0-13M42 10c-4-5 4-7 0-13", color, 2.6)
    }

    func bowl(_ color: Color, inside: Color) {
        line("M-14-20c-5-6 5-9 0-16M2-20c-5-6 5-9 0-16M18-20c-5-6 5-9 0-16", color, 3)
        fill("M-44-10H48C48 14 32 28 14 30H-10C-28 28-44 14-44-10z", inside)
        fill("M-44-10H48C48-4 47 0 45 4H-41C-43 0-44-4-44-10z", color)
        line("M-16 34H20", color, 5)
    }

    /// He hangs from the bar with a plate on his belt: the first lift of a day.
    func lifter(_ color: Color, body: Color, hole: Color) {
        line("M-74-46H88M-74-46v-14M88-46v-14", color, 7)
        line("M-22-8L-34-26-24-46M30-8L42-26 32-46", body, 13)
        fill("M-24-12C-10-18 18-18 32-12L22 34H-14z", body)
        dot(4, -31, 14, body)
        line("M4 34v18", color, 3)
        dot(4, 68, 18, color)
        dot(4, 68, 5, hole)
    }
}
