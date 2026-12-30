import ActivityKit
import Foundation
import SwiftUI

// Compiled into both the app and the widget extension (project.yml lists Shared/ in both).

/// The one Live Activity: a single card on the Lock Screen and in the Dynamic Island, whose content
/// changes with what he is doing.
struct FocusActivityAttributes: ActivityAttributes {
    typealias ContentState = CardState
}

struct CardState: Codable, Hashable {
    enum Kind: String, Codable {
        /// A block is running.
        case block
        /// A routine is running: its steps, one at a time.
        case steps
        /// The rest between two sets.
        case rest
        /// A block's time has come and it has not been started.
        case due
        /// A timer stands still.
        case paused
    }

    var kind: Kind
    /// The timer, rest or planned start it stands for. The same id is the same card.
    var id: String
    /// The block its buttons are about; empty for a rest.
    var blockId = ""
    var title: String
    /// The module or kind; for steps the routine's name, for a rest the split.
    var place: String
    var detail: String?
    var symbol: String
    /// Deep, main, light and side, as "#RRGGBB".
    var light: [String]
    var startedAt: Date
    var endsAt: Date
    /// The step he is on, from 1, and how many there are.
    var step = 0
    var steps = 0
    /// About medication: the Lock Screen does not say so.
    var isPrivate = false
    /// Where a paused one stands still. Optional, as the next: a card that an older app put up is still read.
    var pausedAt: Date? = nil
    /// A running block offers Pause, as its screen does.
    var canPause: Bool? = nil

    /// Words for a phone anyone can look at.
    var forLockScreen: CardState {
        guard isPrivate else { return self }
        var plain = self
        plain.title = "Next Step"
        plain.place = "Routine"
        plain.detail = nil
        plain.symbol = "repeat"
        return plain
    }
}

/// Medication by its words, in a title or a step.
enum PrivateWords {
    private static let words: Set<String> = [
        "medication", "medications", "medicine", "medicines", "meds", "pill", "pills", "tablet", "tablets",
        "capsule", "capsules", "dose", "prescription",
    ]

    static func found(in text: String?) -> Bool {
        guard let text else { return false }
        return !words.isDisjoint(with: text.lowercased().split { !$0.isLetter }.map(String.init))
    }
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
}
