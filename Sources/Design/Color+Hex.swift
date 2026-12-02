import SwiftUI

// Hand-written: the generated Tokens.swift builds its colours with Color(hex:).
extension Color {
    /// Red, green and blue (0...1) of a "#RRGGBB" string, or nil if it is not one.
    static func rgbComponents(hex: String) -> (red: Double, green: Double, blue: Double)? {
        var text = hex
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy({ $0.isHexDigit }),
              let value = UInt32(text, radix: 16) else { return nil }
        return (
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// An sRGB colour from "#RRGGBB". A malformed string gives black (the tokens are checked by tests).
    init(hex: String) {
        let rgb = Color.rgbComponents(hex: hex) ?? (red: 0, green: 0, blue: 0)
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }
}
