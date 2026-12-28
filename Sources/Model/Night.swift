import Foundation

/// The `night` object of a sync answer: what the night screen shows for planning `day`
/// (tomorrow). Every part is read tolerantly: a missing or unreadable part is empty, so an
/// older server (no `night` at all) gives `NightPayload.empty`.
struct NightPayload: Codable, Equatable {
    /// The day being planned, "YYYY-MM-DD". Empty when the server sent none.
    var day: String
    var review: NightReview
    var chunks: [NightChunk]
    /// Recipe names.
    var meals: [String]
    var gymSplits: [NightSplit]
    var specialDates: [SpecialDate]
    /// The review inbox as the server renders it.
    var inbox: [NightItem]
    var plan: NightPlanStatus
    /// The fixed events of the day being planned (clock times).
    var events: [NightEvent] = []
    /// The server's free gaps of that day (08:00 to 23:00). The sheet works its own out from the
    /// events and the picks placed tonight; these are kept for reference.
    var gaps: [NightGap] = []
    /// N6: the review inbox with each item's kind and choices (the server sends it as `inbox`),
    /// and the captures sorted on their own in the last day, each with Undo.
    var reviewItems: [ReviewEntry] = []
    var sorted: [SortedCapture] = []

    static let empty = NightPayload(day: "", review: .empty, chunks: [], meals: [], gymSplits: [],
                                    specialDates: [], inbox: [], plan: .empty)

    init(day: String, review: NightReview, chunks: [NightChunk], meals: [String], gymSplits: [NightSplit],
         specialDates: [SpecialDate], inbox: [NightItem], plan: NightPlanStatus,
         events: [NightEvent] = [], gaps: [NightGap] = [], reviewItems: [ReviewEntry] = [],
         sorted: [SortedCapture] = []) {
        self.day = day
        self.review = review
        self.chunks = chunks
        self.meals = meals
        self.gymSplits = gymSplits
        self.specialDates = specialDates
        self.inbox = inbox
        self.plan = plan
        self.events = events
        self.gaps = gaps
        self.reviewItems = reviewItems
        self.sorted = sorted
    }

    enum CodingKeys: String, CodingKey {
        case day, review, chunks, meals, gymSplits, specialDates, inbox, plan, events, gaps, reviewItems, sorted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? ""
        review = (try? c.decodeIfPresent(NightReview.self, forKey: .review)) ?? .empty
        chunks = NightPayload.list(c, .chunks)
        meals = NightPayload.list(c, .meals)
        gymSplits = NightPayload.list(c, .gymSplits)
        specialDates = NightPayload.list(c, .specialDates)
        inbox = NightPayload.list(c, .inbox)
        plan = (try? c.decodeIfPresent(NightPlanStatus.self, forKey: .plan)) ?? .empty
        events = NightPayload.list(c, .events)
        gaps = NightPayload.list(c, .gaps)
        // The cache keeps the review items under their own key; the server sends them as `inbox`.
        if c.contains(.reviewItems) {
            reviewItems = NightPayload.list(c, .reviewItems)
        } else {
            reviewItems = NightPayload.list(c, .inbox)
        }
        sorted = NightPayload.list(c, .sorted)
    }

    /// A list whose unreadable items are skipped, not the whole list.
    fileprivate static func list<T: Decodable, K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [T] {
        guard let items = try? c.decodeIfPresent([Lenient<T>].self, forKey: key) else { return [] }
        return items.compactMap { $0.value }
    }

    /// True when the server has sent a night (a day to plan).
    var hasDay: Bool { !day.isEmpty }

    /// The special date's title on a day, if there is one.
    func specialDate(on day: String) -> SpecialDate? {
        specialDates.first { $0.date == day }
    }
}

/// Decodes one item, or nil when it cannot be read.
private struct Lenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// One row with an id and a title (review lines, inbox lines).
struct NightItem: Codable, Equatable, Identifiable {
    let id: String
    let title: String

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    enum CodingKeys: String, CodingKey { case id, title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(LooseText.self, forKey: .id).text
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
    }
}

/// Today in review: what was done, marked not needed, and carried to tomorrow.
struct NightReview: Codable, Equatable {
    var done: [NightItem]
    var notNeeded: [NightItem]
    var carried: [NightItem]

    static let empty = NightReview(done: [], notNeeded: [], carried: [])

    init(done: [NightItem], notNeeded: [NightItem], carried: [NightItem]) {
        self.done = done
        self.notNeeded = notNeeded
        self.carried = carried
    }

    enum CodingKeys: String, CodingKey { case done, notNeeded, carried }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        done = NightPayload.list(c, .done)
        notNeeded = NightPayload.list(c, .notNeeded)
        carried = NightPayload.list(c, .carried)
    }

    var isEmpty: Bool { done.isEmpty && notNeeded.isEmpty && carried.isEmpty }
}

/// The next To do chunk of one board (version C).
struct NightChunk: Codable, Equatable, Identifiable {
    let id: String
    let board: String
    let code: String
    let title: String
    /// Length in minutes.
    let min: Int
    /// The first step; may be empty.
    let first: String
    /// The block kind it becomes (study, life, ...), which gives its area colour.
    let kind: String
    /// The planner's board ("adventures"), which colours it first; nil from an older server.
    let boardId: String?

    init(id: String, board: String, code: String, title: String, min: Int, first: String, kind: String,
         boardId: String? = nil) {
        self.id = id
        self.board = board
        self.code = code
        self.title = title
        self.min = min
        self.first = first
        self.kind = kind
        self.boardId = boardId
    }

    enum CodingKeys: String, CodingKey { case id, board, code, title, min, first, kind, boardId }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(LooseText.self, forKey: .id).text
        board = (try? c.decodeIfPresent(String.self, forKey: .board)) ?? ""
        code = (try? c.decodeIfPresent(String.self, forKey: .code)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        min = (try? c.decodeIfPresent(Int.self, forKey: .min)) ?? 0
        first = (try? c.decodeIfPresent(String.self, forKey: .first)) ?? ""
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "study"
        boardId = try? c.decodeIfPresent(String.self, forKey: .boardId)
    }

    var area: BlockArea {
        let area = Block.areaFor(kind: kind, linkType: nil, board: boardId)
        return area == .neutral ? .education : area
    }
}

/// A gym split to pick for tomorrow.
struct NightSplit: Codable, Equatable, Identifiable {
    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    enum CodingKeys: String, CodingKey { case id, name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(LooseText.self, forKey: .id).text
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
    }
}

/// A fixed event of the day being planned.
struct NightEvent: Codable, Equatable {
    /// "HH:MM"
    let start: String
    /// "HH:MM"
    let end: String
    let title: String
    /// False when the event note gave no end (the server assumed one).
    let endGiven: Bool

    init(start: String, end: String, title: String, endGiven: Bool = true) {
        self.start = start
        self.end = end
        self.title = title
        self.endGiven = endGiven
    }

    enum CodingKeys: String, CodingKey { case start, end, title, endGiven }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = try c.decode(String.self, forKey: .start)
        end = (try? c.decodeIfPresent(String.self, forKey: .end)) ?? start
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        endGiven = (try? c.decodeIfPresent(Bool.self, forKey: .endGiven)) ?? true
    }
}

/// A free gap the server worked out.
struct NightGap: Codable, Equatable {
    let start: String
    let end: String
    let min: Int

    init(start: String, end: String, min: Int) {
        self.start = start
        self.end = end
        self.min = min
    }

    enum CodingKeys: String, CodingKey { case start, end, min }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = try c.decode(String.self, forKey: .start)
        end = try c.decode(String.self, forKey: .end)
        min = (try? c.decodeIfPresent(Int.self, forKey: .min)) ?? 0
    }
}

/// A date with a banner line and a silent notification at midnight.
struct SpecialDate: Codable, Equatable {
    /// "YYYY-MM-DD"
    let date: String
    let title: String

    init(date: String, title: String) {
        self.date = date
        self.title = title
    }
}

/// Where tomorrow's plan stands: none yet, accepted by the server, or refused with reasons.
struct NightPlanStatus: Codable, Equatable {
    var state: String
    var reasons: [String]
    var inboxVersion: Int

    static let empty = NightPlanStatus(state: "none", reasons: [], inboxVersion: 0)
    static let stateNone = "none"
    static let stateAccepted = "accepted"
    static let stateRefused = "refused"

    init(state: String, reasons: [String], inboxVersion: Int) {
        self.state = state
        self.reasons = reasons
        self.inboxVersion = inboxVersion
    }

    enum CodingKeys: String, CodingKey { case state, reasons, inboxVersion }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? NightPlanStatus.stateNone
        reasons = NightPayload.list(c, .reasons)
        inboxVersion = (try? c.decodeIfPresent(Int.self, forKey: .inboxVersion)) ?? 0
    }

    var isAccepted: Bool { state == NightPlanStatus.stateAccepted }
    var isRefused: Bool { state == NightPlanStatus.stateRefused }
}

extension NightPayload {
    /// The cache form (plain keys), kept in SyncState so the night screen works offline.
    func cacheData() -> Data? {
        try? JSONEncoder().encode(self)
    }

    static func fromCache(_ data: Data?) -> NightPayload {
        guard let data, let night = try? JSONDecoder().decode(NightPayload.self, from: data) else { return .empty }
        return night
    }
}

/// One item in the review inbox (N6, N8 task 4): a capture the router could not place, a chunk
/// draft, a carried task or a Next steps line with no area. `choices` are what the server accepts.
/// "2026-12-16", "13:00", "17:00": the one day and time a capture names (the end may be missing).
struct ReviewEventHint: Codable, Equatable {
    var date: String
    var start: String
    var end: String?

    /// The moment it starts, in London. `date` is the calendar date: DayKey.date would put 00:30 on the
    /// next one.
    var startDate: Date? {
        let day = date.split(separator: "-").compactMap { Int($0) }
        let time = start.split(separator: ":").compactMap { Int($0) }
        guard day.count == 3, time.count == 2 else { return nil }
        let parts = DateComponents(year: day[0], month: day[1], day: day[2], hour: time[0], minute: time[1])
        return DayKey.calendar.date(from: parts)
    }
}

struct ReviewEntry: Codable, Equatable, Identifiable {
    static let kindCapture = "capture"
    static let kindDraft = "draft"

    let id: String
    let kind: String
    let title: String
    /// One line under the title: why it waits, or the draft's board and length.
    let line: String
    let choices: [String]
    let captureId: String?
    /// What the router would have done (event, thought ...), if anything.
    let suggestion: String?
    /// A draft's first step.
    let first: String?
    /// N7: a summarised link, screenshot or video: the summary the summariser wrote (Markdown),
    /// its one-line title, and "title only" when it could not read the source.
    var summary: String? = nil
    var summaryTitle: String? = nil
    var summaryRead: String? = nil
    /// The day and time the capture names, when the server could read one: the Event sheet opens on it.
    var event: ReviewEventHint? = nil

    init(id: String, kind: String, title: String, line: String, choices: [String], captureId: String? = nil,
         suggestion: String? = nil, first: String? = nil, summary: String? = nil, summaryTitle: String? = nil,
         summaryRead: String? = nil, event: ReviewEventHint? = nil) {
        self.event = event
        self.id = id
        self.kind = kind
        self.title = title
        self.line = line
        self.choices = choices
        self.captureId = captureId
        self.suggestion = suggestion
        self.first = first
        self.summary = summary
        self.summaryTitle = summaryTitle
        self.summaryRead = summaryRead
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, title, line, choices, captureId, suggestion, first, summary, summaryTitle, summaryRead, event
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(LooseText.self, forKey: .id).text
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "item"
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        line = (try? c.decodeIfPresent(String.self, forKey: .line)) ?? ""
        choices = (try? c.decodeIfPresent([String].self, forKey: .choices)) ?? []
        captureId = try? c.decodeIfPresent(String.self, forKey: .captureId)
        suggestion = try? c.decodeIfPresent(String.self, forKey: .suggestion)
        first = try? c.decodeIfPresent(String.self, forKey: .first)
        event = try? c.decodeIfPresent(ReviewEventHint.self, forKey: .event)
        summary = try? c.decodeIfPresent(String.self, forKey: .summary)
        summaryTitle = try? c.decodeIfPresent(String.self, forKey: .summaryTitle)
        summaryRead = try? c.decodeIfPresent(String.self, forKey: .summaryRead)
    }
}

/// Choices made in the review inbox on this phone, by what they are about.
struct ReviewChoices: Equatable {
    private(set) var items = Set<String>()
    private(set) var captures = Set<String>()
    /// Captures sorted on their own whose filing he took back.
    private(set) var undone = Set<String>()

    /// Oldest first: an Undo puts back a capture he had filed.
    mutating func add(type: String, data: [String: Any]) {
        switch type {
        case "approve_draft", "resolve_review":
            if let id = data["item_id"] as? String { items.insert(id) }
        case "review_capture":
            guard let id = data["capture_id"] as? String else { return }
            captures.insert(id)
            undone.remove(id)
        case "undo_capture":
            guard let id = data["capture_id"] as? String else { return }
            undone.insert(id)
            captures.remove(id)
        default:
            break
        }
    }

    func covers(_ item: ReviewEntry) -> Bool {
        items.contains(item.id) || item.captureId.map { captures.contains($0) } ?? false
    }
}

/// A capture the router sorted on its own in the last day: shown quieter, with Undo.
struct SortedCapture: Codable, Equatable, Identifiable {
    let id: String
    let title: String
    let route: String

    init(id: String, title: String, route: String) {
        self.id = id
        self.title = title
        self.route = route
    }

    enum CodingKeys: String, CodingKey { case id, title, route }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(LooseText.self, forKey: .id).text
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        route = (try? c.decodeIfPresent(String.self, forKey: .route)) ?? ""
    }

    /// "Added to Events", as the phone says it.
    var line: String { SortedCapture.line(for: route) }

    static func line(for route: String) -> String {
        switch route {
        case "event": return "Added to Events"
        case "thought": return "Saved As a Thought"
        case "quote": return "Saved to Sources"
        case "task": return "Added to Your To-Dos"
        case "summary": return "Waiting for a Summary"
        case "meal": return "Kept for Meals"
        default: return "Sorted"
        }
    }
}
