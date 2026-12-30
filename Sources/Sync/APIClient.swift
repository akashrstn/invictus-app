import Foundation

/// What can go wrong talking to the server.
enum APIError: Error, Equatable {
    /// No answer: no network, the server is unreachable, or the request timed out.
    case offline
    /// 401: the device token is missing or no longer accepted.
    case unauthorised
    /// Any other answer that is not a success, with the server's message when it sent one.
    case server(status: Int, message: String?)
    /// A success whose body could not be read.
    case unreadable
}

/// The server's API under /app/v1. The session is injectable so tests and the fixture server
/// can stand in for the network.
final class APIClient {
    let baseURL: URL
    private let session: URLSession
    private let token: () -> String?

    init(baseURL: URL, session: URLSession = .shared, token: @escaping () -> String?) {
        self.baseURL = baseURL
        self.session = session
        self.token = token
    }

    /// POST /app/v1/pair. No token needed. A wrong or expired code is `.server(status: 403, ...)`.
    func pair(code: String, deviceName: String) async throws -> PairResponse {
        let body: [String: Any] = ["code": code, "device_name": deviceName]
        let request = try makeRequest("POST", path: "pair", body: body, authorised: false)
        let data = try await perform(request)
        return try decode(PairResponse.self, from: data)
    }

    /// POST /app/v1/pair/request: asks the server to push a new code. No token needed.
    /// 503 when push is not set up, 429 when asked again within a minute.
    func requestCode() async throws {
        let request = try makeRequest("POST", path: "pair/request", body: [:], authorised: false)
        _ = try await perform(request)
    }

    /// GET /app/v1/sync?since=<marker>&caps=tasks1,plan1,timer1. `database` is the id the last answer carried: when
    /// the server's data has been restored from a backup since, the id differs and it sends everything.
    func sync(since: Int, database: String? = nil) async throws -> SyncResponse {
        var query = [URLQueryItem(name: "since", value: String(since)),
                     URLQueryItem(name: "caps", value: "tasks1,plan1,timer1")]
        if let database { query.append(URLQueryItem(name: "db", value: database)) }
        let request = try makeRequest("GET", path: "sync", query: query)
        let data = try await perform(request)
        return try decode(SyncResponse.self, from: data)
    }

    /// GET /app/v1/timer: the timer that runs or is paused, or nil. Only from a server whose `can` has `timer`.
    func timer() async throws -> ServerTimer? {
        let request = try makeRequest("GET", path: "timer")
        let data = try await perform(request)
        return try decode(TimerAnswer.self, from: data).timer
    }

    /// POST /app/v1/actions. One result comes back for each action sent.
    func send(actions: [ActionPayload]) async throws -> [ActionResult] {
        let list: [[String: Any]] = actions.map { $0.jsonObject }
        let request = try makeRequest("POST", path: "actions", body: ["actions": list])
        let data = try await perform(request)
        return try decode(ActionsResponse.self, from: data).results
    }

    /// GET /app/v1/money: this month's totals and categories, bills ahead and shift pay (N14).
    func money() async throws -> MoneyPayload {
        let request = try makeRequest("GET", path: "money")
        let data = try await perform(request)
        do {
            return try MoneyPayload.decode(data)
        } catch {
            throw APIError.unreadable
        }
    }

    /// GET /app/v1/goals: minutes per goal today and this week against his Goals note.
    func goals() async throws -> GoalsPayload {
        let request = try makeRequest("GET", path: "goals")
        let data = try await perform(request)
        do {
            return try GoalsPayload.decode(data)
        } catch {
            throw APIError.unreadable
        }
    }

    /// POST /app/v1/uploads: one image as the body (N6 capture). Returns the name the server gave it,
    /// which an add_capture action then names.
    func upload(_ image: Data, contentType: String) async throws -> String {
        var request = try makeRequest("POST", path: "uploads")
        request.httpBody = image
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        let data = try await perform(request)
        return try decode(UploadResponse.self, from: data).name
    }

    /// GET /app/v1/audit (N7): the audit log, newest first, a page at a time. `before` is the
    /// previous page's `before`.
    func audit(before: String? = nil, limit: Int = 50) async throws -> AuditPage {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let before { query.append(URLQueryItem(name: "before", value: before)) }
        let request = try makeRequest("GET", path: "audit", query: query)
        let data = try await perform(request)
        return try decode(AuditPage.self, from: data)
    }

    /// GET /app/v1/planner/deleted: what he deleted in the last 60 days, newest first. Online only.
    func deletedItems() async throws -> [DeletedItem] {
        let request = try makeRequest("GET", path: "planner/deleted")
        return try DeletedItem.list(from: try await perform(request))
    }

    // MARK: - Plumbing

    // Internal (not private) so the N16 search and Stuck list calls in Sources/Search can use them.
    func makeRequest(_ method: String, path: String, query: [URLQueryItem] = [],
                             body: [String: Any]? = nil, authorised: Bool = true) throws -> URLRequest {
        let endpoint = baseURL.appendingPathComponent("app/v1/" + path)
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw APIError.unreadable
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.unreadable }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if authorised, let bearer = token() {
            request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        }
        if let object = body {
            request.httpBody = try JSONSerialization.data(withJSONObject: object)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    func perform(_ request: URLRequest) async throws -> Data {
        let answer: (Data, URLResponse)
        do {
            answer = try await session.data(for: request)
        } catch {
            // Called off by the app, which says nothing about the network.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw APIError.offline
        }
        let data = answer.0
        guard let http = answer.1 as? HTTPURLResponse else { throw APIError.unreadable }
        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            throw APIError.unauthorised
        default:
            throw APIError.server(status: http.statusCode, message: APIClient.message(in: data))
        }
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw APIError.unreadable
        }
    }

    /// The text of an error body: {"error": "..."}, {"detail": "..."} or {"message": "..."}.
    private static func message(in data: Data) -> String? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        for key in ["error", "detail", "message"] {
            if let text = object[key] as? String { return text }
        }
        return nil
    }
}

// MARK: - Shapes

struct PairResponse: Decodable, Equatable {
    let deviceId: String
    let token: String
}

/// One action as it goes to the server.
struct ActionPayload: Equatable {
    let id: String
    let type: String
    let at: String
    /// The `data` object as JSON.
    let dataJSON: Data

    var jsonObject: [String: Any] {
        let data = (try? JSONSerialization.jsonObject(with: dataJSON)) as? [String: Any] ?? [:]
        return ["id": id, "type": type, "at": at, "data": data]
    }
}

/// Something he deleted, with the action that brings it back.
struct DeletedItem: Identifiable {
    /// tasks | chunks | steps | events | deadlines | lanes
    let table: String
    let rowId: String
    let title: String
    /// Its day for an event or a deadline, else words about where it was.
    let detail: String
    let deletedAt: String
    let restore: ActionDraft

    var id: String { table + "|" + rowId }

    /// Read by hand: `restore.data` is whatever that action needs.
    static func list(from data: Data) throws -> [DeletedItem] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let items = object["items"] as? [[String: Any]] else { throw APIError.unreadable }
        return items.compactMap { item in
            guard let table = item["table"] as? String, let id = item["id"] as? String, let title = item["title"] as? String,
                  let restore = item["restore"] as? [String: Any], let type = restore["type"] as? String,
                  let fields = restore["data"] as? [String: Any] else { return nil }
            return DeletedItem(table: table, rowId: id, title: title, detail: item["detail"] as? String ?? "",
                               deletedAt: item["deleted_at"] as? String ?? "", restore: ActionDraft(type: type, data: fields))
        }
    }
}

struct ActionsResponse: Decodable {
    let results: [ActionResult]
}

struct ActionResult: Decodable, Equatable {
    let id: String
    /// applied | dropped | duplicate | error
    let result: String
    let reason: String?
    /// On a duplicate, what the first answer was: applied or dropped.
    var first: String? = nil
    /// N6: an add_capture's answer: where the router put it, the line for the undo toast, and
    /// whether Undo can take it back.
    var captureId: String? = nil
    var route: String? = nil
    var line: String? = nil
    var undoable: Bool? = nil
    /// N7: filed at the "do quietly" level, so no toast.
    var quiet: Bool? = nil
    /// The version the planner's row is at now, and that of the event made for one day of another.
    var version: Int? = nil
    var newVersion: Int? = nil
    /// set_day_times: the work a late start left no room for, and its new day and time.
    var sentOn: [SentOn]? = nil
}

/// The timer as the server counts it, the same on every device. Times are ISO 8601 text.
struct ServerTimer: Decodable, Equatable {
    let id: String
    let blockId: String?
    /// running | paused
    let state: String
    let countsFrom: String
    let endsAt: String
    let pausedAt: String?
}

struct TimerAnswer: Decodable {
    let timer: ServerTimer?
}

struct UploadResponse: Decodable {
    let name: String
}

struct SyncResponse: Decodable {
    let marker: Int
    /// The id of the server's database. Missing on an older server.
    let database: String?
    /// True: `changed` is everything; rows not in it are gone.
    let full: Bool?
    let changed: SyncTables?
    let gone: SyncGone?
    /// The whole list of deadlines for "Due". The planner server (db mode, since 17 Dec 2026) sends it
    /// as `due`; the fixture server as `deadlines`. Missing: nil, and ticks still move the cached ones.
    let deadlines: [DeadlineRow]?
    let serverTime: String?
    /// The night screen's data (Night 4). Missing or unreadable: nil, which the engine reads as empty.
    let night: NightPayload?
    /// Top-level settings the server always sends (`{"night_lock": "off"}`), as text.
    let settings: [String: LooseText]?
    /// The server's lock inputs at its clock (Sources/Lock/LockCache.swift).
    let lock: LockRow?
    /// The Gym tab's data (N10). Missing or unreadable: nil, and the phone keeps its cached copy.
    let gym: GymPayload?
    /// Routine notes, counts and today's step ticks (N11). Missing: nil, the cached copy stays.
    let routines: RoutinesPayload?
    /// The meal plan, swap options and What should I eat (N12). Missing: nil, the cached copy stays.
    let meals: MealsPayload?
    /// The Sunday week screen's data (N9). Missing: nil, the cached copy stays.
    let week: WeekPayload?
    /// The welcome back after a gap. Missing or null: there is none.
    let restart: RestartPayload?
    /// What this server can do beyond the caps, by name ("missed_day"). Missing on an older server.
    let can: [String]?
    /// The timer that runs or is paused, from a server whose `can` has `timer`.
    let timer: ServerTimer?

    // Keys the app reads; another top-level key (such as `lock`) is added here with its property.
    enum CodingKeys: String, CodingKey {
        case marker, full, changed, gone, deadlines, due, serverTime, night, settings, lock, gym, routines, meals, week, restart, can, timer
        case database = "db"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        marker = try c.decode(Int.self, forKey: .marker)
        database = try? c.decodeIfPresent(String.self, forKey: .database)
        full = try c.decodeIfPresent(Bool.self, forKey: .full)
        changed = try c.decodeIfPresent(SyncTables.self, forKey: .changed)
        gone = try c.decodeIfPresent(SyncGone.self, forKey: .gone)
        // `due` is read softly: one bad row keeps the cached list instead of failing the whole sync.
        deadlines = try c.decodeIfPresent([DeadlineRow].self, forKey: .deadlines)
            ?? (try? c.decodeIfPresent([DeadlineRow].self, forKey: .due))
        serverTime = try c.decodeIfPresent(String.self, forKey: .serverTime)
        night = try? c.decodeIfPresent(NightPayload.self, forKey: .night)
        settings = try? c.decodeIfPresent([String: LooseText].self, forKey: .settings)
        lock = try? c.decodeIfPresent(LockRow.self, forKey: .lock)
        gym = try? c.decodeIfPresent(GymPayload.self, forKey: .gym)
        routines = try? c.decodeIfPresent(RoutinesPayload.self, forKey: .routines)
        meals = try? c.decodeIfPresent(MealsPayload.self, forKey: .meals)
        week = try? c.decodeIfPresent(WeekPayload.self, forKey: .week)
        restart = try? c.decodeIfPresent(RestartPayload.self, forKey: .restart)
        can = try? c.decodeIfPresent([String].self, forKey: .can)
        timer = try? c.decodeIfPresent(ServerTimer.self, forKey: .timer)
    }
}

/// The tables the app caches. Tables it does not use yet are ignored.
struct SyncTables: Decodable {
    let blocks: [BlockRow]?
    let smallTasks: [SmallTaskRow]?
    let tasks: [PlannerTaskRow]?
    let inboxPicks: [PickRow]?
    let settings: [SettingRow]?
    let deadlineTicks: [DeadlineTickRow]?
    /// Wake and sleep times by day. Missing on an older server.
    let daySettings: [DaySettingRow]?
    /// Focus timers: only the one running here is of use, for time given to it on the laptop.
    let timerSessions: [TimerRow]?
    /// The planner's own tables (cap `plan1`). Missing on an older server.
    let boards: SoftList<PlannerRows.Board>?
    let lanes: SoftList<PlannerRows.Lane>?
    let chunks: SoftList<PlannerRows.Card>?
    let steps: SoftList<PlannerRows.Step>?
    let events: SoftList<PlannerRows.Event>?
    let deadlines: SoftList<PlannerRows.Deadline>?
}

/// Ids of rows that no longer exist, by table.
struct SyncGone: Decodable {
    let blocks: [LooseText]?
    let smallTasks: [LooseText]?
    let tasks: [LooseText]?
    let inboxPicks: [LooseText]?
    let settings: [LooseText]?
    let deadlineTicks: [LooseText]?
    let daySettings: [LooseText]?
    let boards: [LooseText]?
    let lanes: [LooseText]?
    let chunks: [LooseText]?
    let steps: [LooseText]?
    let events: [LooseText]?
    let deadlines: [LooseText]?
}

struct PlannerTaskRow: Decodable {
    let id: String
    let list: String
    let title: String
    let area: String?
    let module: String?
    let dueDay: String?
    let doneAt: String?
    let anchor: String?
    let sortRank: String?
    let version: Int?
    let changedAt: String?
    let deletedAt: String?
}

struct DaySettingRow: Decodable {
    let day: String
    let wakeTime: String?
    let sleepTime: String?
    let changedAt: String?
    let version: Int?
}

struct BlockRow: Decodable {
    let id: String
    let planId: String?
    let day: String?
    let startAt: String?
    let endAt: String?
    let title: String?
    let kind: String?
    let chunkId: String?
    let linkType: String?
    let link: String?
    let state: String?
    let firstStep: String?
    let changedAt: String?
    let board: String?
    let lane: String?
}

struct SmallTaskRow: Decodable {
    let id: String
    let title: String?
    let area: String?
    let module: String?
    let createdDay: String?
    let state: String?
    let carriedDays: Int?
    let source: String?
    let changedAt: String?
}

struct PickRow: Decodable {
    let id: String
    let day: String?
    let title: String?
    let area: String?
    let state: String?
    let changedAt: String?
    let type: String?
    let ref: String?
    let text: String?
    let removedAt: String?
    let slotStart: String?
    let slotMin: Int?
}

struct SettingRow: Decodable {
    let key: String
    let value: LooseText?
    let changedAt: String?
}

struct TimerRow: Decodable {
    let id: String
    let endedAt: String?
    let extendedMinutes: Int?
}

struct DeadlineTickRow: Decodable {
    let deadlineKey: String
    let tickedAt: String?
    let untickedAt: String?

    /// Ticked when the last thing that happened was a tick.
    var isTicked: Bool {
        guard let ticked = tickedAt else { return false }
        guard let unticked = untickedAt else { return true }
        return ticked >= unticked
    }
}

struct DeadlineRow: Decodable {
    let key: String
    let title: String
    let due: String
    let ticked: Bool
}

/// A JSON string, number or boolean read as text, so an id or a setting's value can be any of them.
struct LooseText: Decodable, Equatable {
    let text: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            text = value
        } else if let value = try? container.decode(Int.self) {
            text = String(value)
        } else if let value = try? container.decode(Double.self) {
            text = String(value)
        } else if let value = try? container.decode(Bool.self) {
            text = value ? "true" : "false"
        } else {
            text = ""
        }
    }
}
