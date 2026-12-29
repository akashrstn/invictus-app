import AppIntents
import Foundation

/// The pages he taps in, by book, in the App Group folder. Only on this phone.
struct ReadingLog: Codable, Equatable {
    struct Book: Codable, Equatable {
        var page = 0
        /// The day he first tapped.
        var began: Date?
        /// The page before the last tap, so a slip can be taken back.
        var before: Int?

        /// The day he finishes at the pace so far; nil on the first day.
        func finishDay(pages: Int, at date: Date) -> Date? {
            guard let began, page > 0 else { return nil }
            let days = WidgetDay.days(from: began, to: date) + 1
            guard days > 1 else { return nil }
            let left = Int((Double(pages - page) * Double(days) / Double(page)).rounded(.up))
            return WidgetDay.calendar.date(byAdding: .day, value: left, to: WidgetDay.start(of: date))
        }
    }

    struct Current: Codable, Equatable {
        var title: String
        var pages: Int
    }

    var books: [String: Book] = [:]
    /// The book set on the Reading widget, for the one on his first page.
    var current: Current?

    /// `step` 0 takes the last tap back.
    mutating func read(_ step: Int, of title: String, pages: Int, at date: Date) {
        var book = books[title] ?? Book()
        if step == 0 {
            book.page = book.before ?? book.page
            book.before = nil
        } else {
            book.before = book.page
            book.page = min(max(1, pages), max(0, book.page + step))
        }
        if book.page == 0 { book.began = nil } else if book.began == nil { book.began = date }
        books[title] = book
    }

    static var url: URL? { AppGroup.folder?.appendingPathComponent("reading.json") }

    static func load() -> ReadingLog {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(ReadingLog.self, from: $0) } ?? ReadingLog()
    }

    func save() throws {
        guard let url = ReadingLog.url else { return }
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

struct ReadPagesIntent: AppIntent {
    static let title: LocalizedStringResource = "Read Pages"
    static let isDiscoverable = false

    @Parameter(title: "Book")
    var book: String
    @Parameter(title: "Pages in the Book")
    var pages: Int
    @Parameter(title: "Pages Read")
    var step: Int

    init() {}

    init(book: String, pages: Int, step: Int) {
        self.book = book
        self.pages = pages
        self.step = step
    }

    func perform() async throws -> some IntentResult {
        var log = ReadingLog.load()
        log.read(step, of: book, pages: pages, at: Date())
        try log.save()
        return .result()
    }
}
