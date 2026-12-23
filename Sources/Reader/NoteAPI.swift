import Foundation

/// The in-app note reader's data (6 Dec 2026): GET /app/v1/note gives one note already split into
/// blocks by the server (invictus-server src/notes/read.js), so the app only draws. Online only, like
/// search: nothing is cached.
struct NoteDoc: Decodable, Equatable {
    let path: String
    let title: String
    let folder: String
    let modified: String?
    /// obsidian://open?vault=...&file=...
    let link: String?
    /// Frontmatter as [key, text] pairs.
    let properties: [[String]]
    let blocks: [NoteBlock]
    /// Set for a book's own note or one of its chapter notes (04 - Library).
    var book: NoteBook? = nil
}

/// Where a note sits in a book, and how far through it he is.
struct NoteBook: Decodable, Equatable {
    let title: String
    /// "book" (the book's own note) or "chapter".
    let role: String
    let chapter: Int?
    let chapters: Int
    /// 0...100, from the reading list and the chapters read; nil when neither knows.
    let pct: Int?
    let note: String?
    let first: String?
    let next: String?
    /// The book's line on a reading list, for the progress slider.
    let list: NoteListLine?

    var isChapter: Bool { role == "chapter" }
}

struct NoteListLine: Decodable, Equatable {
    let path: String
    let line: Int
    let text: String
}

/// One block of a note. `type` is heading, paragraph, list, quote, callout, table, code, math,
/// rule, embed, file or query; the other fields are filled for the types that use them. Inline text
/// is markdown, with wikilinks as invictus-note: links.
struct NoteBlock: Decodable, Equatable {
    let type: String
    var level: Int?
    var text: String?
    var lang: String?
    var kind: String?
    var title: String?
    var target: String?
    var ordered: Bool?
    var items: [NoteItem]?
    var header: [String]?
    var rows: [[String]]?
    var blocks: [NoteBlock]?
    /// "dataview", "tasks" or "base" when the server ran the query and sent its rows.
    var source: String?
}

struct NoteItem: Decodable, Equatable {
    let indent: Int
    let text: String
    /// nil for a plain list item, else whether the task box is ticked.
    let checked: Bool?
    /// The task's line in the note file; set only for a task the phone may tick (tick_note_task).
    var line: Int? = nil
    /// The note the task lives in, when it is not the open note (a query's task list).
    var path: String? = nil

    /// The key a tick on this item is kept under while it is sent: its note and line.
    func tickKey(in notePath: String) -> String? { line.map { "\(path ?? notePath):\($0)" } }
}

/// The Read lists: "Reading now" and a shelf per library folder.
struct ShelvesResponse: Decodable, Equatable {
    let shelves: [Shelf]
}

struct Shelf: Decodable, Equatable, Identifiable {
    let title: String
    let items: [ShelfItem]
    var id: String { title }
}

struct ShelfItem: Decodable, Equatable, Identifiable {
    let path: String
    let title: String
    /// 0...100 when a reading list knows how far he is.
    let pct: Int?
    let subtitle: String?
    var id: String { path }
}

extension APIClient {
    /// GET /app/v1/shelves.
    func shelves() async throws -> ShelvesResponse {
        decodeShelves(try await perform(try makeRequest("GET", path: "shelves")))
    }

    private func decodeShelves(_ data: Data) -> ShelvesResponse {
        (try? decode(ShelvesResponse.self, from: data)) ?? ShelvesResponse(shelves: [])
    }

    /// GET /app/v1/note?path=: 403 for a note the phone may not read, 404 for none.
    func note(path: String) async throws -> NoteDoc {
        let request = try makeRequest("GET", path: "note", query: [URLQueryItem(name: "path", value: path)])
        return try decode(NoteDoc.self, from: try await perform(request))
    }

    /// GET /app/v1/note?link=&from=: a wikilink target, resolved by the server as Obsidian does.
    func note(link: String, from: String) async throws -> NoteDoc {
        let request = try makeRequest("GET", path: "note", query: [
            URLQueryItem(name: "link", value: link), URLQueryItem(name: "from", value: from),
        ])
        return try decode(NoteDoc.self, from: try await perform(request))
    }
}

/// Inline text and links for the reader.
enum NoteText {
    static let scheme = "invictus-note"

    /// Markdown inline text (bold, italic, code, links) as an AttributedString; the text itself when
    /// it cannot be read.
    static func inline(_ text: String?) -> AttributedString {
        let raw = text ?? ""
        let key = raw as NSString
        if let kept = parsed.object(forKey: key) { return kept.text }
        let text = parse(raw)
        parsed.setObject(Parsed(text), forKey: key)
        return text
    }

    /// Text already read. The reader draws every block again whenever its screen changes (a tick,
    /// the progress line), and reading markdown is the slow part. Emptied by the system when
    /// memory is short.
    private static let parsed: NSCache<NSString, Parsed> = {
        let cache = NSCache<NSString, Parsed>()
        cache.countLimit = 2000
        return cache
    }()

    private final class Parsed {
        let text: AttributedString
        init(_ text: AttributedString) { self.text = text }
    }

    private static func parse(_ raw: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: raw, options: options)) ?? AttributedString(raw)
    }

    /// The note a reader link points at ("invictus-note:AI%20OS%2FCalendar" -> "AI OS/Calendar"),
    /// nil for any other link.
    static func target(of url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        let rest = url.absoluteString.dropFirst(scheme.count + 1)
        return String(rest).removingPercentEncoding ?? String(rest)
    }

    /// "Uni › Year 3 › MECH0026" from a folder path, numbered prefixes dropped.
    static func breadcrumb(_ folder: String) -> String {
        folder.split(separator: "/").map { part -> String in
            let s = String(part)
            if let range = s.range(of: #"^\d+\s*-\s*"#, options: .regularExpression) { return String(s[range.upperBound...]) }
            return s
        }.joined(separator: " › ")
    }

    /// The label for a Dataview / Bases block the app cannot draw yet.
    static func queryLabel(_ lang: String?) -> String {
        switch lang {
        case "dataview": return "Dataview table"
        case "dataviewjs": return "Dataview script"
        case "base", "bases": return "Bases table"
        case "tasks": return "Tasks list"
        default: return "Live block"
        }
    }
}
