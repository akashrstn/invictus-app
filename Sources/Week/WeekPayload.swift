import Foundation

/// The `week` object of a sync answer (N9): the Sunday week screen's data for the Monday to
/// Sunday week that today falls in. Read leniently like the night object: a missing or unreadable
/// part is empty, so an older server (no `week` at all) gives `WeekPayload.empty`.
/// The gym count is never here: the Gym tab has it (24 Dec; Obsidian only until then, D63).
struct WeekPayload: Codable, Equatable {
    /// The week's Monday, "YYYY-MM-DD". Empty when the server sent none.
    var week: String
    var end: String
    var next: WeekRange
    /// open | done | skipped
    var state: String
    var boards: [WeekBoard]
    var nights: WeekNights
    var blocks: WeekBlocks
    var carried: [WeekTask]
    var chunks: [WeekChunk]

    static let empty = WeekPayload(week: "", end: "", next: WeekRange(start: "", end: ""), state: "open", boards: [],
                                   nights: WeekNights(planned: 0, skipped: 0, of: 0),
                                   blocks: WeekBlocks(done: 0, notNeeded: 0, left: 0), carried: [], chunks: [])

    init(week: String, end: String, next: WeekRange, state: String, boards: [WeekBoard], nights: WeekNights,
         blocks: WeekBlocks, carried: [WeekTask], chunks: [WeekChunk]) {
        self.week = week
        self.end = end
        self.next = next
        self.state = state
        self.boards = boards
        self.nights = nights
        self.blocks = blocks
        self.carried = carried
        self.chunks = chunks
    }

    enum CodingKeys: String, CodingKey { case week, end, next, state, boards, nights, blocks, carried, chunks }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = (try? c.decodeIfPresent(String.self, forKey: .week)) ?? ""
        end = (try? c.decodeIfPresent(String.self, forKey: .end)) ?? ""
        next = (try? c.decodeIfPresent(WeekRange.self, forKey: .next)) ?? WeekRange(start: "", end: "")
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? "open"
        boards = WeekPayload.list(c, .boards)
        nights = (try? c.decodeIfPresent(WeekNights.self, forKey: .nights)) ?? WeekNights(planned: 0, skipped: 0, of: 0)
        blocks = (try? c.decodeIfPresent(WeekBlocks.self, forKey: .blocks)) ?? WeekBlocks(done: 0, notNeeded: 0, left: 0)
        carried = WeekPayload.list(c, .carried)
        chunks = WeekPayload.list(c, .chunks)
    }

    private static func list<T: Decodable>(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [T] {
        guard let items = try? c.decodeIfPresent([WeekLenient<T>].self, forKey: key) else { return [] }
        return items.compactMap { $0.value }
    }

    var isEmpty: Bool { week.isEmpty }

    /// The seven days of next week, "YYYY-MM-DD", Monday first.
    var nextDays: [String] {
        guard !next.start.isEmpty else { return [] }
        return (0..<7).map { DayKey.key(next.start, addingDays: $0) }
    }

    func cacheData() -> Data? { try? JSONEncoder().encode(self) }

    static func fromCache(_ data: Data?) -> WeekPayload {
        guard let data, let payload = try? JSONDecoder().decode(WeekPayload.self, from: data) else { return .empty }
        return payload
    }
}

struct WeekRange: Codable, Equatable {
    let start: String
    let end: String
}

struct WeekNights: Codable, Equatable {
    let planned: Int
    let skipped: Int
    let of: Int
}

struct WeekBlocks: Codable, Equatable {
    let done: Int
    let notNeeded: Int
    let left: Int

    init(done: Int, notNeeded: Int, left: Int) {
        self.done = done
        self.notNeeded = notNeeded
        self.left = left
    }

    // The cache writes camelCase; the server sends not_needed (read through convertFromSnakeCase).
    enum CodingKeys: String, CodingKey { case done, notNeeded, left }
}

/// One board and how far it moved this week: `done` cards finished, `open` still on it.
struct WeekBoard: Codable, Equatable, Identifiable {
    let code: String
    let name: String
    let kind: String
    let done: Int
    let open: Int
    let stalled: Int

    var id: String { code }
    /// All the board's cards this week: finished plus still open.
    var total: Int { done + open }
    var area: BlockArea { Block.areaFor(kind: kind, linkType: nil) }

    init(code: String, name: String, kind: String, done: Int, open: Int, stalled: Int = 0) {
        self.code = code
        self.name = name
        self.kind = kind
        self.done = done
        self.open = open
        self.stalled = stalled
    }

    enum CodingKeys: String, CodingKey { case code, name, kind, done, open, stalled }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? code
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "study"
        done = max(0, (try? c.decodeIfPresent(Int.self, forKey: .done)) ?? 0)
        open = max(0, (try? c.decodeIfPresent(Int.self, forKey: .open)) ?? 0)
        stalled = (try? c.decodeIfPresent(Int.self, forKey: .stalled)) ?? 0
    }
}

/// A small task carried into this week's review, with its decision so far.
struct WeekTask: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let area: String?
    /// Days carried.
    let days: Int
    let flagged: Bool
    /// do | schedule | drop, or nil when undecided.
    var decision: String?
    var day: String?

    init(id: String, title: String, area: String? = nil, days: Int, flagged: Bool = false,
         decision: String? = nil, day: String? = nil) {
        self.id = id
        self.title = title
        self.area = area
        self.days = days
        self.flagged = flagged
        self.decision = decision
        self.day = day
    }

    enum CodingKeys: String, CodingKey { case id, title, area, days, flagged, decision, day }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        area = try? c.decodeIfPresent(String.self, forKey: .area)
        days = (try? c.decodeIfPresent(Int.self, forKey: .days)) ?? 0
        flagged = (try? c.decodeIfPresent(Bool.self, forKey: .flagged)) ?? false
        decision = try? c.decodeIfPresent(String.self, forKey: .decision)
        day = try? c.decodeIfPresent(String.self, forKey: .day)
    }
}

/// A chunk offered for next week (up to three a board), and whether it is picked and for which day.
struct WeekChunk: Codable, Equatable, Identifiable {
    let id: String
    let board: String
    let code: String
    let title: String
    let min: Int?
    let kind: String
    var picked: Bool
    var day: String?

    var area: BlockArea { Block.areaFor(kind: kind, linkType: nil) }

    init(id: String, board: String, code: String, title: String, min: Int? = nil, kind: String = "study",
         picked: Bool = false, day: String? = nil) {
        self.id = id
        self.board = board
        self.code = code
        self.title = title
        self.min = min
        self.kind = kind
        self.picked = picked
        self.day = day
    }

    enum CodingKeys: String, CodingKey { case id, board, code, title, min, kind, picked, day }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        board = (try? c.decodeIfPresent(String.self, forKey: .board)) ?? ""
        code = (try? c.decodeIfPresent(String.self, forKey: .code)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? id
        min = try? c.decodeIfPresent(Int.self, forKey: .min)
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "study"
        picked = (try? c.decodeIfPresent(Bool.self, forKey: .picked)) ?? false
        day = try? c.decodeIfPresent(String.self, forKey: .day)
    }
}

/// Decodes one item, or nil when it cannot be read.
struct WeekLenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
