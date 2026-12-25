import Foundation

/// The pairing screen's state, kept apart from the view so it can be tested.
struct PairingForm: Equatable {
    static let codeLength = 8
    static let tries = 5

    var address = ""
    private(set) var code = ""
    private(set) var triesLeft = PairingForm.tries

    init(address: String = "", code: String = "") {
        self.address = address
        setCode(code)
    }

    /// Keeps digits only, at most 8.
    mutating func setCode(_ text: String) {
        code = String(text.filter { "0123456789".contains($0) }.prefix(PairingForm.codeLength))
    }

    var codeIsComplete: Bool { code.count == PairingForm.codeLength }

    var canPair: Bool {
        codeIsComplete && triesLeft > 0 && !address.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The code as two groups of 4, as typed so far.
    var boxes: [String] {
        [String(code.prefix(4)), String(code.dropFirst(4).prefix(4))]
    }

    var hint: String {
        "The code lasts 10 minutes. \(triesLeft) \(triesLeft == 1 ? "try" : "tries") left." // in a sentence
    }

    /// The server answered 403: one try fewer, and the boxes empty for the next go.
    mutating func codeRefused() {
        triesLeft = max(0, triesLeft - 1)
        code = ""
    }

    mutating func newCodeSent() {
        triesLeft = PairingForm.tries
        code = ""
    }

    /// One line for the screen.
    static func message(for error: Error) -> String {
        if let failure = error as? PairingFailure {
            switch failure {
            case .badAddress: return "That server address does not look right."
            }
        }
        switch error as? APIError {
        case .some(.offline):
            return "No connection to the server."
        case .some(.server(let status, let message)):
            switch status {
            case 403: return "That code did not work."
            case 429: return "Wait a minute before asking for another code."
            case 503: return "This server cannot send codes yet."
            default: return message.map { "The server said: \($0)" } ?? "The server answered \(status)." // in a sentence
            }
        case .some(.unauthorised):
            return "The server did not accept this phone."
        case .some(.unreadable):
            return "The server's answer could not be read."
        case .none:
            return "Something went wrong."
        }
    }
}

enum PairingFailure: Error, Equatable {
    case badAddress
}

/// The address the user types: "example.invalid" becomes "https://example.invalid".
enum ServerAddress {
    static func url(from text: String) -> URL? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        if value.isEmpty || value.contains(where: { $0.isWhitespace }) { return nil }
        if !value.contains("://") { value = "https://" + value }
        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty else { return nil }
        return components.url
    }
}
