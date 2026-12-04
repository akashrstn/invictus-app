import Foundation

/// The `routines` object the server sends on every sync (N11): each routine note with its steps
/// and plain counts over the last 14 days, whether a new routine may be added (every active one
/// at 80% or more over 14 days), and the steps ticked today and tomorrow. Cached whole, so a
/// routine block opens to its steps with no signal. Every part decodes leniently.
struct RoutinesPayload: Codable, Equatable {
    var routines: [RoutineInfo]
    var canAdd: Bool
    var short: [RoutineShort]
    var runs: [RoutineRun]

    static let empty = RoutinesPayload(routines: [], canAdd: false, short: [], runs: [])

    init(routines: [RoutineInfo], canAdd: Bool, short: [RoutineShort], runs: [RoutineRun]) {
        self.routines = routines
        self.canAdd = canAdd
        self.short = short
        self.runs = runs
    }

    enum CodingKeys: String, CodingKey { case routines, canAdd, short, runs }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        routines = RoutinesPayload.list(c, .routines)
        canAdd = (try? c.decodeIfPresent(Bool.self, forKey: .canAdd)) ?? false
        short = RoutinesPayload.list(c, .short)
        runs = RoutinesPayload.list(c, .runs)
    }

    static func list<T: Decodable, K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [T] {
        guard let items = try? c.decodeIfPresent([RoutineLenient<T>].self, forKey: key) else { return [] }
        return items.compactMap { $0.value }
    }

    /// The routine a block links to (by note name), else one named like the block's title.
    func routine(named name: String?, title: String? = nil) -> RoutineInfo? {
        let wanted = [name, title].compactMap { $0?.lowercased() }
        for key in wanted {
            if let found = routines.first(where: { $0.name.lowercased() == key }) { return found }
        }
        return nil
    }

    func run(routine: String, day: String) -> RoutineRun? {
        runs.first { $0.routine == routine && $0.day == day }
    }

    /// Active routines, the ones the 80% rule is about.
    var active: [RoutineInfo] { routines.filter { $0.status == "active" && $0.problem == nil } }

    // MARK: Cache

    func cacheData() -> Data? { try? JSONEncoder().encode(self) }

    static func fromCache(_ data: Data?) -> RoutinesPayload {
        guard let data, let payload = try? JSONDecoder().decode(RoutinesPayload.self, from: data) else { return .empty }
        return payload
    }
}

/// Decodes one item, or nil when it cannot be read.
struct RoutineLenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// One routine note.
struct RoutineInfo: Codable, Equatable, Identifiable {
    var name: String
    var status: String
    var anchor: String?
    var length: Int?
    var days: [String]
    var steps: [String]
    var problem: String?
    var rate: RoutineRate?

    var id: String { name }

    init(name: String, status: String = "active", anchor: String? = nil, length: Int? = nil, days: [String] = [],
         steps: [String] = [], problem: String? = nil, rate: RoutineRate? = nil) {
        self.name = name
        self.status = status
        self.anchor = anchor
        self.length = length
        self.days = days
        self.steps = steps
        self.problem = problem
        self.rate = rate
    }

    enum CodingKeys: String, CodingKey { case name, status, anchor, length, days, steps, problem, rate }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "active"
        anchor = try? c.decodeIfPresent(String.self, forKey: .anchor)
        length = try? c.decodeIfPresent(Int.self, forKey: .length)
        days = (try? c.decodeIfPresent([String].self, forKey: .days)) ?? []
        steps = (try? c.decodeIfPresent([String].self, forKey: .steps)) ?? []
        problem = try? c.decodeIfPresent(String.self, forKey: .problem)
        rate = try? c.decodeIfPresent(RoutineRate.self, forKey: .rate)
    }
}

/// Plain counts over the last 14 days (no points).
struct RoutineRate: Codable, Equatable {
    var historyDays: Int
    var due: Int
    var done: Int
    var held: Bool
    var short: String?

    /// "Done 12 of the last 14 days", or how far it has got while still new.
    var countLine: String {
        if historyDays < 14 { return "Day \(min(historyDays + 1, 14)) of 14 · done \(done) of \(due) so far" }
        return "Done \(done) of the last \(due) days it was due"
    }
}

struct RoutineShort: Codable, Equatable {
    var name: String
    var reason: String
}

struct RoutineRun: Codable, Equatable {
    var routine: String
    var day: String
    var done: Bool
    var steps: [RoutineStepTick]
}

struct RoutineStepTick: Codable, Equatable {
    var step: Int
    var done: Bool
}
