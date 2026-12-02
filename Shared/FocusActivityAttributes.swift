import Foundation
import SwiftUI
import ActivityKit

// Compiled into both the app and the widget extension (project.yml lists Shared/ in both).

/// The focus timer's Live Activity: what never changes (the timer) and what does (ContentState).
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var startedAt: Date
        var endsAt: Date
        var title: String
        var firstStep: String?
        /// "#RRGGBB": the block's area colour.
        var areaHex: String
        var extendedMinutes: Int
    }

    var timerId: String
}

/// Colours from "#RRGGBB" for code shared with the widget, which does not see the app's tokens.
enum SharedColor {
    static func color(hex: String) -> Color {
        var text = hex
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return Color.gray }
        return Color(.sRGB,
                     red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255,
                     opacity: 1)
    }

    /// Dark text on the light area colours (interests, free, the neutral grey), white on the rest.
    static func ink(onHex hex: String) -> Color {
        var text = hex
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return Color.white }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return luminance > 0.45 ? Color(.sRGB, red: 0x16 / 255, green: 0x16 / 255, blue: 0x1A / 255, opacity: 1) : Color.white
    }
}
