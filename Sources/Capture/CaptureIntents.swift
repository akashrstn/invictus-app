import AppIntents
import Foundation

/// One-press capture (N6 task 6): two App Intents for the Action button, Control Centre, Siri and
/// Shortcuts. "Capture to Invictus" takes typed or spoken text and leaves it in the outbox (the
/// app sends it next time it is open); "Open Invictus capture" opens the + sheet, for a photo.
extension CaptureIntentBridge {
    /// What the capture intent saves: a thought or task in the outbox. Returns the entry.
    @discardableResult
    static func save(text: String, kind: CaptureIntentKind, outbox: CaptureOutbox = .standard) throws -> OutboxEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try outbox.add(type: kind == .task ? "task" : "thought", text: trimmed)
    }
}

enum CaptureIntentKind: String, AppEnum {
    case thought, task

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Capture Type"
    static let caseDisplayRepresentations: [CaptureIntentKind: DisplayRepresentation] = [
        .thought: "Thought",
        .task: "Task",
    ]
}

struct AddCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture to Invictus"
    static let description = IntentDescription(
        "Sends a thought, a task or a link to Invictus. It is sorted on its own, or waits in Ideas to sort.")
    static let openAppWhenRun = false

    @Parameter(title: "Text", requestValueDialog: "What Do You Want to Capture?")
    var text: String

    @Parameter(title: "Type", default: .thought)
    var kind: CaptureIntentKind

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try CaptureIntentBridge.save(text: text, kind: kind)
        return .result(dialog: "Saved for Invictus.")
    }
}

struct OpenCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Invictus Capture"
    static let description = IntentDescription("Opens the + sheet, to type, or to add a screenshot or photo.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CaptureIntentBridge.requestOpen()
        return .result()
    }
}

struct InvictusShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddCaptureIntent(),
                    phrases: ["Capture to \(.applicationName)", "Add to \(.applicationName)"],
                    shortTitle: "Capture",
                    systemImageName: "plus.circle")
        AppShortcut(intent: OpenCaptureIntent(),
                    phrases: ["Open \(.applicationName) Capture"],
                    shortTitle: "Open Capture",
                    systemImageName: "camera")
        AppShortcut(intent: ShowLaptopTimerIntent(),
                    phrases: ["Show My Laptop Timer in \(.applicationName)"],
                    shortTitle: "Show Laptop Timer",
                    systemImageName: "timer")
    }
}
