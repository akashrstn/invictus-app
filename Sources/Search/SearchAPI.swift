import Foundation

/// N16: keyword search and the Stuck list. Both ask the server directly and are online only:
/// nothing here is cached, so a result is always what the server holds now.
struct SearchResponse: Decodable, Equatable {
    let q: String
    let captures: [SearchCapture]
    let notes: [SearchNote]
}

struct SearchCapture: Decodable, Equatable, Identifiable {
    let id: String
    let title: String?
    let day: String?
    /// Matched words are marked with [ and ].
    let snippet: String?
}

struct SearchNote: Decodable, Equatable, Identifiable {
    let path: String
    let title: String
    let day: String?
    let snippet: String?
    /// obsidian://open?vault=...&file=...
    let link: String?
    var id: String { path }
}

/// One open item on the Stuck list: what, where and since when.
struct StuckItem: Decodable, Equatable, Identifiable {
    let id: String
    let what: String
    let wherePath: String?
    let since: String
    let lastError: String?
}

struct StuckResponse: Decodable {
    let stuck: [StuckItem]
}

extension APIClient {
    /// GET /app/v1/search?q=. A query with no word in it is `.server(status: 400, ...)`.
    func search(_ q: String) async throws -> SearchResponse {
        let request = try makeRequest("GET", path: "search", query: [URLQueryItem(name: "q", value: q)])
        return try decode(SearchResponse.self, from: try await perform(request))
    }

    /// GET /app/v1/stuck: the open Stuck list, oldest first.
    func stuck() async throws -> [StuckItem] {
        let request = try makeRequest("GET", path: "stuck")
        return try decode(StuckResponse.self, from: try await perform(request)).stuck
    }

    /// The clear_stuck action, sent at once (not queued): the screen shows the result.
    func clearStuck(id: String, at: Date = Date()) async throws -> ActionResult {
        let data = (try? JSONSerialization.data(withJSONObject: ["stuck_id": id])) ?? Data()
        let payload = ActionPayload(id: UUID().uuidString.lowercased(), type: "clear_stuck",
                                    at: ISO8601DateFormatter().string(from: at), dataJSON: data)
        guard let result = try await send(actions: [payload]).first else { throw APIError.unreadable }
        return result
    }
}

/// Text helpers shared by the two screens.
enum SearchText {
    /// A snippet without the [ ] marks, for VoiceOver and plain display.
    static func plain(_ snippet: String?) -> String {
        (snippet ?? "").replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
            .replacingOccurrences(of: "\n", with: " ")
    }

    /// The snippet with matched words in bold.
    static func marked(_ snippet: String?) -> AttributedString {
        var out = AttributedString()
        var bold = false
        var run = ""
        func flush() {
            guard !run.isEmpty else { return }
            var piece = AttributedString(run.replacingOccurrences(of: "\n", with: " "))
            if bold { piece.inlinePresentationIntent = .stronglyEmphasized }
            out.append(piece)
            run = ""
        }
        for ch in snippet ?? "" {
            if ch == "[" { flush(); bold = true } else if ch == "]" { flush(); bold = false } else { run.append(ch) }
        }
        flush()
        return out
    }

    /// "4 Dec" from a day key or a UTC time; the text itself when it cannot be read.
    static func shortDay(_ text: String?) -> String {
        guard let text, text.count >= 10 else { return text ?? "" }
        let key = String(text.prefix(10))
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_GB")
        parser.timeZone = TimeZone(identifier: "Europe/London")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: key) else { return key }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_GB")
        out.timeZone = TimeZone(identifier: "Europe/London")
        out.dateFormat = "d MMM"
        return out.string(from: date)
    }
}
