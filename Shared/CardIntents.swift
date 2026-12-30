import AppIntents
import Foundation

// Compiled into both: the widget draws the buttons, and iOS runs their intents in the app.

/// What a button on the card or the widget does.
enum CardPress: String {
    case start, done, more, next, skip, pause, resume
}

/// The app listens here; in the widget's own process nobody does.
@MainActor
enum CardButtons {
    static var pressed: ((CardPress, String, Int) async -> Void)?
}

/// A Live Activity intent runs in the app's own process without opening it, from the widget too, so
/// it needs no shared folder and may start the card for the next block.
struct CardButtonIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Invictus Card Button"
    static let isDiscoverable = false

    @Parameter(title: "Press")
    var press: String
    @Parameter(title: "Block")
    var blockId: String
    @Parameter(title: "Step")
    var step: Int

    init() {}

    init(_ press: CardPress, blockId: String = "", step: Int = 0) {
        self.press = press.rawValue
        self.blockId = blockId
        self.step = step
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let press = CardPress(rawValue: press) { await CardButtons.pressed?(press, blockId, step) }
        return .result()
    }
}

/// Asks for the + sheet, from outside the app.
enum CaptureIntentBridge {
    static let openSheet = Notification.Name("invictus.capture.openSheet")

    /// Set when the open intent ran before the + sheet's screen was on screen (a cold launch).
    @MainActor static var pendingOpen = false

    /// True once, after the open intent asked for the + sheet.
    @MainActor static func consumeOpen() -> Bool {
        defer { pendingOpen = false }
        return pendingOpen
    }

    @MainActor static func requestOpen() {
        pendingOpen = true
        NotificationCenter.default.post(name: openSheet, object: nil)
    }
}

enum QuickAddPlace: String, AppEnum {
    case add

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place"
    static let caseDisplayRepresentations: [QuickAddPlace: DisplayRepresentation] = [.add: "Quick Add"]
}

/// The control in the corner of the Lock Screen, in Control Centre and on the Action button. A control
/// opens the app only through an OpenIntent that both targets have.
struct QuickAddIntent: OpenIntent {
    static let title: LocalizedStringResource = "Quick Add to Invictus"
    static let isDiscoverable = false

    @Parameter(title: "Place", default: .add)
    var target: QuickAddPlace

    init() { target = .add }

    @MainActor
    func perform() async throws -> some IntentResult {
        CaptureIntentBridge.requestOpen()
        return .result()
    }
}

/// Where a tap on the card or a widget leads.
enum CardLink: String {
    case timer, log, add, gym
    static let scheme = "invictus"

    var url: URL { URL(string: "\(CardLink.scheme)://\(rawValue)")! }

    init?(_ url: URL) {
        guard url.scheme == CardLink.scheme, let host = url.host() else { return nil }
        self.init(rawValue: host)
    }
}
