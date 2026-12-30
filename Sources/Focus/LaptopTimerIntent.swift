import AppIntents

/// For an automation in Shortcuts: a message that a timer began on the laptop runs it, and the card comes
/// up on the locked phone, with nothing opened. Only a Live Activity intent may start a card from there.
struct ShowLaptopTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Show Laptop Timer"
    static let description = IntentDescription("Shows the timer that runs on the laptop on the Lock Screen.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    /// Set when the app starts, as CardButtons.pressed is.
    @MainActor static var show: (() async -> Void)?

    @MainActor
    func perform() async throws -> some IntentResult {
        await ShowLaptopTimerIntent.show?()
        return .result()
    }
}
