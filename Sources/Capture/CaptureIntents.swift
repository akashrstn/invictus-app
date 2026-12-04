import AppIntents
import Foundation

/// One-press capture (N6 task 6): two App Intents for the Action button, Control Centre, Siri and
/// Shortcuts. "Capture to Invictus" takes typed or spoken text and leaves it in the outbox (the
/// app sends it next time it is open); "Open Invictus capture" opens the + sheet, for a photo.
enum CaptureIntentBridge {
    static let openSheet = Notification.Name("invictus.capture.openSheet")

    /// Set when the open intent ran before the + sheet's screen was on screen (a cold launch).
    @MainActor static var pendingOpen = false

    /// True once, after the open intent asked for the + sheet.
    @MainActor static func consumeOpen() -> Bool {
        defer { pendingOpen = false }
        return pendingOpen
    }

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

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Capture type"
    static let caseDisplayRepresentations: [CaptureIntentKind: DisplayRepresentation] = [
        .thought: "Thought",
        .task: "Task",
    ]
}

struct AddCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture to Invictus"
    static let description = IntentDescription(
        "Sends a thought, a task or a link to Invictus. It is sorted on its own, or waits in the review inbox.")
    static let openAppWhenRun = false

    @Parameter(title: "Text", requestValueDialog: "What do you want to capture?")
    var text: String

    @Parameter(title: "Type", default: .thought)
    var kind: CaptureIntentKind

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try CaptureIntentBridge.save(text: text, kind: kind)
        return .result(dialog: "Saved for Invictus.")
    }
}

struct OpenCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Invictus capture"
    static let description = IntentDescription("Opens the + sheet, to type, or to add a screenshot or photo.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CaptureIntentBridge.pendingOpen = true
        NotificationCenter.default.post(name: CaptureIntentBridge.openSheet, object: nil)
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
                    phrases: ["Open \(.applicationName) capture"],
                    shortTitle: "Open capture",
                    systemImageName: "camera")
    }
}
