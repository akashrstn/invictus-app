import Foundation

/// N7: how much each kind of capture does by itself. One synced setting per capture type,
/// `autonomy:<type>`, with three values. The server holds the same defaults
/// (invictus-server src/capture/autonomy.js); with no setting stored, the default applies.
enum AutonomyLevel: String, CaseIterable, Identifiable {
    case ask, tell, quiet

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ask: return "Ask first"
        case .tell: return "Do and tell me"
        case .quiet: return "Do quietly"
        }
    }

    var explanation: String {
        switch self {
        case .ask: return "It waits in the review inbox with a suggestion."
        case .tell: return "It is filed at once; the undo toast and the inbox say so."
        case .quiet: return "It is filed at once with no toast; Activity still lists it."
        }
    }
}

struct AutonomyType: Identifiable, Equatable {
    let type: String
    let title: String
    /// What the level decides for this type.
    let covers: String
    /// "tell", "ask", or "mixed" (a dated event is done and told; anything else asks first).
    let defaultLevel: String

    var id: String { type }
    var settingKey: String { AutonomyType.prefix + type }

    static let prefix = "autonomy:"

    static let all: [AutonomyType] = [
        AutonomyType(type: "text", title: "Typed or shared text", covers: "A shift or event with a clear date goes into Events.", defaultLevel: "mixed"),
        AutonomyType(type: "screenshot", title: "Screenshots", covers: "Events from the text on it; otherwise where its summary goes.", defaultLevel: "mixed"),
        AutonomyType(type: "photo", title: "Photos", covers: "A shift or event read off the photo goes into Events.", defaultLevel: "mixed"),
        AutonomyType(type: "link", title: "Links", covers: "Where its summary goes (a task, Fleeting, the bin).", defaultLevel: "ask"),
        AutonomyType(type: "video", title: "Videos", covers: "Where its summary goes.", defaultLevel: "ask"),
        AutonomyType(type: "thought", title: "Thoughts", covers: "A note in Fleeting.", defaultLevel: "tell"),
        AutonomyType(type: "quote", title: "Quotes", covers: "A note in Sources.", defaultLevel: "tell"),
        AutonomyType(type: "task", title: "Tasks", covers: "A Small task, when you gave an area.", defaultLevel: "tell"),
        AutonomyType(type: "meal_photo", title: "Meal photos", covers: "Kept for meals; nothing is written.", defaultLevel: "tell"),
    ]

    /// The stored level, or nil when none (or an unknown value) is stored.
    static func stored(_ value: String?) -> AutonomyLevel? {
        value.flatMap { AutonomyLevel(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) }
    }

    /// The line under the choices when nothing is stored.
    var defaultLine: String {
        switch defaultLevel {
        case "tell": return "Default: do and tell me"
        case "mixed": return "Default: a dated event is done and told; anything else asks first"
        default: return "Default: ask first"
        }
    }
}
