import Foundation

/// An in-process stand-in for the server, holding invented data only. It answers the same
/// paths with the same JSON shapes: pair, pair/request, sync and actions under /app/v1 (and, from
/// N16, search and stuck, answered by FixtureSearch).
/// The app uses it when launched with `-fixtureServer`; unit tests use it directly.
///
/// Requests reach it through `FixtureURLProtocol`, registered on the session that
/// `makeSession()` returns, so nothing touches the network. All state sits behind one lock.
final class FixtureServer: @unchecked Sendable {
    /// The one the app uses with `-fixtureServer`.
    static let shared = FixtureServer(
        supportsPlannerTasks: ProcessInfo.processInfo.arguments.contains("-fixturePlannerTasks"),
        supportsDayTimes: ProcessInfo.processInfo.arguments.contains("-fixtureDayTimes"),
        tomorrow: ProcessInfo.processInfo.arguments.contains("-fixtureTomorrow"),
        away: ProcessInfo.processInfo.arguments.contains("-fixtureAway"),
        supportsPlan: ProcessInfo.processInfo.arguments.contains("-fixturePlan"),
        supportsTimer: ProcessInfo.processInfo.arguments.contains("-fixtureTimer"),
        laptopTimer: ProcessInfo.processInfo.arguments.contains("-fixtureLaptopTimer"))

    /// A session that talks to the shared fixture server.
    static func session() -> URLSession { shared.makeSession() }

    static let pairingCode = "12345678"

    /// Each server has its own made-up host, so tests can run several side by side.
    let baseURL: URL
    private let host: String

    private let lock = NSLock()
    private let clock: () -> Date
    private let supportsPlannerTasks: Bool
    /// Wake and sleep times per day; without it this answers as an older server does.
    private let supportsDayTimes: Bool
    /// Events, deadlines and boards of the planner's own (cap `plan1`; Sources/Fixture/FixturePlan.swift).
    private let supportsPlan: Bool
    /// Names the timer that runs (cap `timer1`; Sources/Fixture/FixtureTimer.swift).
    private let supportsTimer: Bool
    /// A laptop starts, pauses and ends a timer by itself: when it began, and what it has done.
    private let laptopTimer: Bool
    private var laptopFrom: Date?
    private var laptopDone = 0
    private var delay: TimeInterval = 0
    private var timerRequests = 0
    /// The rows a change_event_day skipped a day of, by action id: what its undo puts back.
    private var changedDays: [String: (event: String, day: String, new: String)] = [:]

    // State, all guarded by `lock`.
    private var tables: [String: [[String: Any]]] = [:]
    private var deadlines: [[String: Any]] = []
    private var seq = 0
    private var log: [(seq: Int, table: String, id: String)] = []
    private var seenActionIds = Set<String>()
    private var tokens = Set<String>()
    private var issued = 0
    private var pairTriesLeft = 5
    private var offline = false
    private var offlineAfterSync = false
    private var failActions = false
    private var requests = 0
    private var actionRequests = 0
    private var syncRequests = 0
    /// Night 14: GET /app/v1/money calls.
    private var moneyRequests = 0
    private var applied = 0
    private var today = ""
    /// Night 10: the gym splits, exercises and session (invented).
    private let gymState = FixtureGym()
    /// Night 11: routine steps ticked, "<routine>|<day>|<step>" -> done (invented routines).
    private var routineSteps: [String: Bool] = [:]
    /// Night 12: meal states and swaps by meal id ("<day>|<slot>"), on the invented meal plan.
    private var mealStates: [String: String] = [:]
    private var mealSwaps: [String: String] = [:]
    /// Night 9: the Sunday week (Sources/Fixture/FixtureWeek.swift).
    private var week = FixtureWeek()
    /// Days he has planned: anything put on one (or sent) counts, as on the real server.
    private var plannedDays = Set<String>()
    /// The rows a place_task or move_block changed, as they were, by action id: what an undo puts back.
    private var undoRows: [String: [(table: String, id: String, before: [String: Any]?)]] = [:]
    private var inboxSends = 0
    /// N6: captures by id ({type, title, route, state}), the review inbox, and the captures sorted
    /// on their own (newest first), as the night's `inbox` and `sorted`.
    private var captureRows: [String: [String: Any]] = [
        "cap-seed-2": ["type": "text", "title": "Shift at Example Cafe, Sat 10:00", "route": "event", "state": "routed"],
        "cap-seed-3": ["type": "link", "title": "https://example.com/watch/demo-chords", "route": "summary", "state": "summarised"],
    ]
    private var reviewRows: [[String: Any]] = FixtureServer.seedReview + [FixtureServer.seedSummarised]
        + FixtureServer.testerSummaries
    private var sortedRows: [[String: Any]] = FixtureServer.seedSorted
    /// Review items he filed by hand, by capture id, with where each was: Undo puts it back.
    private var settledReview: [String: (index: Int, row: [String: Any])] = [:]
    private var uploadCount = 0
    /// N16: search and the Stuck list (Sources/Fixture/FixtureSearch.swift).
    private let searchFixture = FixtureSearch()

    private static let tableNames = [
        "plans", "blocks", "small_tasks", "inbox_picks", "plan_skips", "deadline_ticks",
        "settings", "completed_cards", "stuck", "timer_sessions",
    ]

    /// `away`: he comes back after some quiet days, with nothing done today yet.
    private let away: Bool

    /// `tomorrow`: the day after already holds its routines and fixed event, but nothing of his own.
    init(supportsPlannerTasks: Bool = true, supportsDayTimes: Bool = true, tomorrow: Bool = false, away: Bool = false,
         supportsPlan: Bool = false, supportsTimer: Bool = false, laptopTimer: Bool = false, now: @escaping () -> Date = { AppClock.now() }) {
        self.clock = now
        self.supportsPlannerTasks = supportsPlannerTasks
        self.supportsDayTimes = supportsDayTimes
        self.away = away
        self.supportsPlan = supportsPlan
        self.supportsTimer = supportsTimer || laptopTimer
        self.laptopTimer = laptopTimer
        let number = FixtureServer.nextNumber()
        self.host = "fixture-\(number).invalid"
        self.baseURL = URL(string: "https://fixture-\(number).invalid") ?? URL(fileURLWithPath: "/")
        for name in FixtureServer.tableNames { tables[name] = [] }
        seed()
        if tomorrow { seedTomorrow() }
        if supportsPlan { for row in FixturePlan.seed(today: today) { put(row.fields, in: row.table) } }
        FixtureServer.register(self)
    }

    deinit {
        FixtureServer.unregister(host: host)
    }

    func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    // MARK: - Registry (host name to server)

    private struct Entry {
        weak var server: FixtureServer?
    }

    private static let registryLock = NSLock()
    private static var registry: [String: Entry] = [:]
    private static var counter = 0

    private static func nextNumber() -> Int {
        registryLock.lock()
        defer { registryLock.unlock() }
        counter += 1
        return counter
    }

    private static func register(_ server: FixtureServer) {
        registryLock.lock()
        defer { registryLock.unlock() }
        registry[server.host] = Entry(server: server)
    }

    private static func unregister(host: String) {
        registryLock.lock()
        defer { registryLock.unlock() }
        registry[host] = nil
    }

    static func server(forHost host: String) -> FixtureServer? {
        registryLock.lock()
        defer { registryLock.unlock() }
        return registry[host]?.server
    }

    // MARK: - Controls for tests and the app

    /// Every request fails with "not connected to the internet" until `goOnline`.
    func goOffline() { locked { offline = true } }
    func goOnline() { locked { offline = false } }
    /// Answers the next sync, then goes offline (`-fixtureOffline`: the UI tests' offline day).
    func goOfflineAfterFirstSync() { locked { offlineAfterSync = true } }

    /// Every answer takes this long.
    func setDelay(_ seconds: TimeInterval) { locked { delay = seconds } }

    /// While true, every action gets the result `error` (the server could not take it just now).
    func setFailActions(_ fail: Bool) { locked { failActions = fail } }

    /// The night as the next sync would send it.
    var night: [String: Any] { locked { nightLocked() } }

    /// How many times send_inbox was applied.
    var inboxSendCount: Int { locked { inboxSends } }

    /// Active picks for a day, as rows.
    func picks(day: String) -> [[String: Any]] {
        locked {
            (tables["inbox_picks"] ?? []).filter { ($0["day"] as? String) == day && $0["removed_at"] == nil }
        }
    }

    /// A token as if the phone had paired, without going through the pairing screen.
    func issueToken() -> String {
        locked {
            issued += 1
            let token = "fixture-token-\(issued)"
            tokens.insert(token)
            return token
        }
    }

    /// Every request received, answered or not.
    var requestCount: Int { locked { requests } }
    /// Requests to /actions that were answered.
    var actionRequestCount: Int { locked { actionRequests } }
    /// Requests to /sync that were answered.
    var syncRequestCount: Int { locked { syncRequests } }
    /// GET /app/v1/timer calls (tests).
    var timerRequestCount: Int { locked { timerRequests } }
    /// GET /app/v1/money calls (tests).
    var moneyRequestCount: Int { locked { moneyRequests } }
    /// Actions that got the result `applied`.
    var appliedCount: Int { locked { applied } }
    /// Gym sets the fixture server holds for an exercise (tests).
    func gymSets(exercise: String) -> [[String: Any]] { locked { gymState.storedSets(exercise: exercise) } }
    /// Gym actions applied (tests).
    var gymAppliedCount: Int { locked { gymState.appliedCount } }
    /// The exercise targets accepted (tests).
    var gymTargets: [String: Double] { locked { gymState.targets } }
    var marker: Int { locked { seq } }
    var todayKey: String { locked { today } }

    /// Today's block ids, in time order.
    var todayBlockIds: [String] {
        locked { todayBlocksLocked().compactMap { $0["id"] as? String } }
    }

    func blockState(id: String) -> String? {
        locked { row(in: "blocks", id: id)?["state"] as? String }
    }

    func blockId(titled title: String) -> String? {
        locked { todayBlocksLocked().first { ($0["title"] as? String) == title }?["id"] as? String }
    }

    func smallTaskState(id: String) -> String? {
        locked { row(in: "small_tasks", id: id)?["state"] as? String }
    }

    func settingValue(key: String) -> String? {
        locked { settingValueLocked(key) }
    }

    private func settingValueLocked(_ key: String) -> String? {
        row(in: "settings", id: key)?["value"] as? String
    }

    func deadlineTicked(key: String) -> Bool? {
        locked { deadlines.first { ($0["key"] as? String) == key }?["ticked"] as? Bool }
    }

    func timerRow(id: String) -> [String: Any]? {
        locked { row(in: "timer_sessions", id: id) }
    }

    /// Replaces today's plan: the same day with new block ids, as a replan does.
    /// Blocks already done stay done; the rest go back to planned. Returns the new ids.
    @discardableResult
    func replaceTodayPlan() -> [String] {
        locked { replacePlanLocked(day: today) }
    }

    // MARK: - Handling a request

    enum Answer {
        case response(status: Int, body: Data)
        case failure(URLError)
    }

    func handle(_ request: URLRequest, body: Data) -> Answer {
        let wait = locked { delay }
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        lock.lock()
        defer { lock.unlock() }
        requests += 1
        if offline { return .failure(URLError(.notConnectedToInternet)) }

        let path = request.url?.path ?? ""
        let method = request.httpMethod ?? "GET"
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]

        switch (method, path) {
        case ("POST", "/app/v1/pair"):
            return pairLocked(json)
        case ("POST", "/app/v1/pair/request"):
            pairTriesLeft = 5
            return answer(202, ["sent": true])
        case ("GET", "/app/v1/sync"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            syncRequests += 1
            playLaptopLocked()
            let query = URLComponents(url: request.url ?? baseURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let since = Int(query.first { $0.name == "since" }?.value ?? "") ?? 0
            let caps = query.first { $0.name == "caps" }?.value ?? ""
            let asksTasks = caps.split(separator: ",").contains("tasks1")
            let reply = answer(200, syncLocked(since: since, includeTasks: supportsPlannerTasks && asksTasks,
                                               includeDayTimes: supportsDayTimes && asksTasks,
                                               includePlan: supportsPlan && caps.split(separator: ",").contains("plan1"),
                                               includeTimer: supportsTimer && caps.split(separator: ",").contains("timer1")))
            if laptopFrom == nil { laptopFrom = clock() }
            if offlineAfterSync {
                offlineAfterSync = false
                offline = true
            }
            return reply
        case ("GET", "/app/v1/timer"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            guard supportsTimer else { return answer(404, ["error": "not found"]) }
            timerRequests += 1
            playLaptopLocked()
            return answer(200, ["timer": timerLocked()])
        case ("GET", "/app/v1/money"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            moneyRequests += 1
            return answer(200, FixtureMoney.payload(today: FixtureMoney.londonToday(Date())))
        case ("GET", "/app/v1/goals"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            return answer(200, FixtureGoals.payload(today: FixtureMoney.londonToday(Date())))
        case ("POST", "/app/v1/uploads"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            guard !body.isEmpty else { return answer(400, ["error": "empty upload"]) }
            uploadCount += 1
            return answer(201, ["name": UUID().uuidString.lowercased() + ".jpg", "size": body.count])
        case ("GET", "/app/v1/search"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            let query = URLComponents(url: request.url ?? baseURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let (status, object) = searchFixture.search(query.first { $0.name == "q" }?.value ?? "")
            return answer(status, object)
        case ("GET", "/app/v1/shelves"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            return answer(200, searchFixture.shelves())
        case ("GET", "/app/v1/note"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            let query = URLComponents(url: request.url ?? baseURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let (status, object) = searchFixture.note(path: query.first { $0.name == "path" }?.value,
                                                      link: query.first { $0.name == "link" }?.value)
            return answer(status, object)
        case ("GET", "/app/v1/stuck"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            return answer(200, searchFixture.stuck())
        case ("GET", "/app/v1/planner/deleted"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            guard supportsPlan else { return answer(404, ["error": "not found"]) }
            return answer(200, ["items": FixturePlan.deleted(in: tables)])
        case ("GET", "/app/v1/audit"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            return answer(200, ["rows": auditLocked(), "more": false])
        case ("POST", "/app/v1/actions"):
            guard authorisedLocked(request) else { return answer(401, ["error": "unauthorised"]) }
            actionRequests += 1
            let actions = json["actions"] as? [[String: Any]] ?? []
            var results: [[String: Any]] = []
            for action in actions {
                results.append(actLocked(action))
            }
            return answer(200, ["results": results])
        default:
            return answer(404, ["error": "not found"])
        }
    }

    private func answer(_ status: Int, _ object: [String: Any]) -> Answer {
        var body = object
        body["server_time"] = stamp()
        let data = (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
        return .response(status: status, body: data)
    }

    private func authorisedLocked(_ request: URLRequest) -> Bool {
        guard let header = request.value(forHTTPHeaderField: "Authorization"),
              header.hasPrefix("Bearer ") else { return false }
        return tokens.contains(String(header.dropFirst("Bearer ".count)))
    }

    private func pairLocked(_ json: [String: Any]) -> Answer {
        guard pairTriesLeft > 0, (json["code"] as? String) == FixtureServer.pairingCode else {
            pairTriesLeft = max(0, pairTriesLeft - 1)
            return answer(403, ["error": "pairing refused"])
        }
        issued += 1
        let token = "fixture-token-\(issued)"
        tokens.insert(token)
        return answer(200, ["device_id": "fixture-device-\(issued)", "token": token])
    }

    // MARK: - Sync

    private func timerLocked() -> Any {
        if let timer = FixtureTimer.shown(sessions: tables["timer_sessions"] ?? [], blocks: tables["blocks"] ?? []) { return timer }
        return NSNull()
    }

    /// The laptop's next press, once its time has come. One for each request, so a slow simulator sees them all.
    private func playLaptopLocked() {
        guard laptopTimer, let from = laptopFrom, laptopDone < FixtureTimer.laptopPlay.count else { return }
        let next = FixtureTimer.laptopPlay[laptopDone]
        guard clock().timeIntervalSince(from) >= next.at,
              let block = todayBlocksLocked().first(where: { $0["title"] as? String == FixtureTimer.laptopBlock })?["id"] as? String
        else { return }
        laptopDone += 1
        func press(_ type: String, _ data: [String: Any]) {
            _ = actLocked(["id": UUID().uuidString.lowercased(), "type": type, "data": data])
        }
        if next.type == "start_timer" { press("start_block", ["block_id": block]) }
        press(next.type, next.type == "stop_timer" ? ["timer_id": FixtureTimer.laptopId] : ["id": FixtureTimer.laptopId, "block_id": block])
    }

    private func syncLocked(since: Int, includeTasks: Bool, includeDayTimes: Bool, includePlan: Bool, includeTimer: Bool) -> [String: Any] {
        let full = since <= 0 || since > seq
        let names = FixtureServer.tableNames + (includeTasks ? ["tasks"] : []) + (includeDayTimes ? ["day_settings"] : [])
            + (includePlan ? FixturePlan.tables : [])
        var changed: [String: Any] = [:]
        var gone: [String: Any] = [:]
        if full {
            for name in names {
                changed[name] = tables[name] ?? []
            }
        } else {
            for name in names {
                var ids: [String] = []
                for entry in log where entry.seq > since && entry.table == name {
                    if !ids.contains(entry.id) { ids.append(entry.id) }
                }
                var rows: [[String: Any]] = []
                var missing: [String] = []
                for id in ids {
                    if let found = row(in: name, id: id) {
                        rows.append(found)
                    } else {
                        missing.append(id)
                    }
                }
                // The planner's tables are always there, empty or not: that is how the phone knows of them.
                if !rows.isEmpty || FixturePlan.tables.contains(name) { changed[name] = rows }
                if !missing.isEmpty { gone[name] = missing }
            }
        }
        let lockState: [String: Any] = [:]
        var settings: [String: Any] = ["night_lock": settingValueLocked("night_lock") ?? "off"]
        if includeDayTimes {
            settings["rhythm_wake"] = FixtureServer.usualWake
            settings["rhythm_sleep"] = FixtureServer.usualSleep
        }
        let can: [String] = (includePlan ? ["missed_day"] : []) + (includeTimer ? ["timer"] : [])
        var out: [String: Any] = [
            "can": can,
            "since": since, "marker": seq, "full": full,
            "changed": changed, "gone": gone, "lock": lockState,
            "night": nightLocked(),
            "gym": gymState.payload(today: today),
            "routines": routinesLocked(),
            "meals": mealsLocked(),
            "week": week.payload(today: today),
            "settings": settings,
            "restart": restartLocked(),
            // Fixture-only feed: the real server does not send deadlines yet.
            "deadlines": deadlines,
        ]
        if includeTimer { out["timer"] = timerLocked() }
        return out
    }

    /// The welcome back, until something is started or ticked today; null when there is none.
    private func restartLocked() -> Any {
        let used = (tables["blocks"] ?? []).contains {
            ($0["day"] as? String) == today && ["started", "done"].contains($0["state"] as? String ?? "")
        }
        if !away || used { return NSNull() }
        let items: [[String: Any]] = zip(FixtureServer.nightChunks, [9, 20]).map { chunk, days in
            ["chunk_id": chunk["id"] ?? "", "title": chunk["title"] ?? "", "deadline": chunk["board"] ?? "",
             "due_day": DayKey.key(today, addingDays: days), "first_step": chunk["first"] ?? "", "block_id": NSNull()]
        }
        return ["days": 3, "items": items] as [String: Any]
    }

    // MARK: - Routines (night 11, invented)

    /// Steps ticked on the fixture server for a routine on a day (tests).
    func routineStepsTicked(routine: String, day: String) -> [Int] {
        locked { routineSteps.filter { $0.value && $0.key.hasPrefix("\(routine)|\(day)|") }
            .compactMap { Int($0.key.split(separator: "|").last ?? "") }.sorted() }
    }

    /// The routines object: the fixture day's routine block links "Evening reset"; one more
    /// routine is still new, so a new routine is not offered yet.
    private func routinesLocked() -> [String: Any] {
        let steps = ["Put the dark wash on", "Wipe the kitchen side", "Clear the desk"]
        var runs: [[String: Any]] = []
        let ticked = routineSteps.filter { $0.key.hasPrefix("Evening reset|\(today)|") }
        if !ticked.isEmpty {
            let stepRows: [[String: Any]] = ticked.compactMap { entry -> [String: Any]? in
                guard let n = Int(entry.key.split(separator: "|").last ?? "") else { return nil }
                return ["step": n, "done": entry.value]
            }.sorted { ($0["step"] as? Int ?? 0) < ($1["step"] as? Int ?? 0) }
            let run: [String: Any] = ["routine": "Evening reset", "day": today, "done": false, "steps": stepRows]
            runs.append(run)
        }
        let everyDay = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        let eveningRate: [String: Any] = ["history_days": 20, "due": 14, "done": 12, "percent": 85, "held": true]
        let morningRate: [String: Any] = ["history_days": 6, "due": 6, "done": 5, "percent": 83, "held": false,
                                          "short": "6 of 14 days so far"]
        let evening: [String: Any] = ["name": "Evening reset", "status": "active", "anchor": "after Gym", "length": 30,
                                      "days": everyDay, "steps": steps, "rate": eveningRate]
        let morning: [String: Any] = ["name": "Morning", "status": "active", "anchor": "after wake", "length": 15,
                                      "days": everyDay, "steps": ["Glass of water", "Brush teeth"], "rate": morningRate]
        let short: [[String: Any]] = [["name": "Morning", "reason": "6 of 14 days so far"]]
        var routines: [[String: Any]] = [evening, morning]
        // Ordinary blocks with steps (6 Dec): the study chunk's card and the meal's recipe, each
        // named "block:<id>" and ending with the Done step (on the meal, "Eat it" logs it).
        let ownSteps: [String: [String]] = [
            "Module A: read chapter 2": ["Open the book at page 31 (2 min)", "Read to the end of 2.1",
                                          "Write three questions in the margin", "All done: ticking this ticks the block off"],
            "Rice and beans": ["Rinse 75 g rice", "Simmer the rice in 150 ml water for 12 minutes",
                               "Warm 200 g beans", "Eat it: ticking this logs it to your Food log"],
        ]
        for block in (tables["blocks"] ?? []) where (block["day"] as? String) == today {
            guard let id = block["id"] as? String, let title = block["title"] as? String,
                  let steps = ownSteps[title] else { continue }
            let key = "block:\(id)"
            routines.append(["name": key, "status": "block", "title": title, "block": id, "day": today,
                             "steps": steps, "done_step": steps.count, "days": [String]()])
            let ticks = routineSteps.filter { $0.key.hasPrefix("\(key)|\(today)|") }
            if !ticks.isEmpty {
                let rows: [[String: Any]] = ticks.compactMap { entry -> [String: Any]? in
                    guard let n = Int(entry.key.split(separator: "|").last ?? "") else { return nil }
                    return ["step": n, "done": entry.value]
                }.sorted { ($0["step"] as? Int ?? 0) < ($1["step"] as? Int ?? 0) }
                runs.append(["routine": key, "day": today, "done": false, "steps": rows])
            }
        }
        return ["routines": routines, "can_add": false, "short": short, "runs": runs]
    }

    // MARK: - Meals (night 12, invented)

    /// A meal's state on the fixture server (tests): planned, ate or skipped.
    func mealState(_ id: String) -> String { locked { mealStates[id] ?? "planned" } }
    /// The recipe a meal was swapped to on the fixture server (tests).
    func mealSwap(_ id: String) -> String? { locked { mealSwaps[id] } }

    /// The meals object: today's breakfast already eaten, a batch of lentil soup tonight whose
    /// leftover is tomorrow's lunch, and the porridge the pantry can make.
    static let mealProtein: [String: Double] = ["Porridge": 12, "Rice and beans": 18, "Lentil soup": 20]

    private func mealsLocked() -> [String: Any] {
        let tomorrow = DayKey.key(today, addingDays: 1)
        let plan: [(String, String, String, String, String, Double)] = [
            (today, "breakfast", "07:00", "Porridge", "cook", 12),
            (today, "lunch", "15:15", "Rice and beans", "cook", 18),
            (today, "dinner", "18:30", "Lentil soup", "cook", 20),
            (tomorrow, "breakfast", "08:30", "Porridge", "cook", 12),
            (tomorrow, "lunch", "12:30", "Lentil soup", "leftover", 20),
            (tomorrow, "dinner", "18:30", "Rice and beans", "cook", 18),
        ]
        var byDay: [String: [[String: Any]]] = [:]
        var ordered: [[String: Any]] = []
        for (day, slot, at, recipe, source, protein) in plan {
            let id = "\(day)|\(slot)"
            var state = mealStates[id] ?? "planned"
            if id == "\(today)|breakfast" && mealStates[id] == nil { state = "ate" }
            let swapped = mealSwaps[id]
            // A swapped meal carries the new recipe's protein, as the real server's swap does.
            let row: [String: Any] = ["id": id, "day": day, "slot": slot, "at": at, "recipe": swapped ?? recipe,
                                      "source": swapped == nil ? source : "swap",
                                      "protein_g": swapped.flatMap { FixtureServer.mealProtein[$0] } ?? protein,
                                      "kcal": 450, "cost_gbp": 1.2, "cost_partial": false, "state": state]
            byDay[day, default: []].append(row)
            ordered.append(row)
        }
        let nowClock = TimelineLayout.clock(clock())
        let next = ordered.first { row in
            guard (row["state"] as? String) == "planned" else { return false }
            if (row["day"] as? String) != today { return true }
            let at = row["at"] as? String ?? "00:00"
            let parts = at.split(separator: ":").compactMap { Int($0) }
            let late = (parts.first ?? 0) * 60 + (parts.last ?? 0) + 90
            let nowParts = nowClock.split(separator: ":").compactMap { Int($0) }
            return late >= (nowParts.first ?? 0) * 60 + (nowParts.last ?? 0)
        }
        let days: [[String: Any]] = [today, tomorrow].map { ["day": $0, "meals": byDay[$0] ?? []] }
        let options: [String: Any] = ["breakfast": ["Porridge"], "lunch": [String](), "dinner": ["Lentil soup", "Rice and beans"]]
        let pantry: [[String: Any]] = [["recipe": "Porridge", "servings": 4, "protein_g": 12]]
        var out: [String: Any] = ["week": today, "days": days, "protein_target": 120, "budget_gbp": NSNull(),
                                  "relaxed": ["Breakfast repeats a recipe within 3 days on 6 days: only 1 breakfast recipe to choose from."],
                                  "stuck": [[String: Any]](), "options": options, "from_pantry": pantry]
        out["next"] = next ?? NSNull()
        return out
    }

    // MARK: - Actions

    private func actLocked(_ action: [String: Any]) -> [String: Any] {
        guard let id = action["id"] as? String, let type = action["type"] as? String else {
            return ["id": action["id"] as? String ?? "", "result": "error", "reason": "bad action"]
        }
        if seenActionIds.contains(id) { return ["id": id, "result": "duplicate"] }
        if failActions { return ["id": id, "result": "error", "reason": "try again"] }
        let data = action["data"] as? [String: Any] ?? [:]

        if supportsPlan, type == "undo", undoDayLocked(data) {
            seenActionIds.insert(id)
            applied += 1
            return ["id": id, "result": "applied"]
        }
        if supportsPlan, FixturePlan.table(of: type) != nil {
            seenActionIds.insert(id)
            return planLocked(type, data, id: id, at: action["at"] as? String ?? stamp())
        }

        // Returns nil when applied, or the reason it was dropped.
        let dropped: String?
        switch type {
        case "tick_block": dropped = setBlockState(data, to: "done")
        case "untick_block": dropped = setBlockState(data, to: "planned")
        case "not_needed_block": dropped = setBlockState(data, to: "not_needed")
        case "start_block": dropped = setBlockState(data, to: "started")
        case "replan_from_now":
            _ = replacePlanLocked(day: data["day"] as? String ?? today)
            dropped = nil
        case "replan_blocks":
            dropped = replanBlocksLocked(data)
        case "move_block":
            dropped = moveBlockLocked(data, actionId: id)
        case "set_day_times":
            dropped = setDayTimesLocked(data)
        case "missed_tomorrow":
            dropped = missedTomorrowLocked(data, actionId: id)
        case "place_task":
            dropped = placeTaskLocked(data, actionId: id)
        case "place_chunks":
            dropped = placeChunksLocked(data)
        case "undo":
            dropped = undoLocked(data)
        case "add_small_task":
            if let taskId = data["id"] as? String {
                if row(in: "small_tasks", id: taskId) == nil {
                    var task: [String: Any] = [
                        "id": taskId, "title": data["title"] as? String ?? "",
                        "area": data["area"] as? String ?? "Free time", "created_day": today,
                        "state": "open", "carried_days": 0, "source": "app",
                    ]
                    if let module = data["module"] as? String { task["module"] = module }
                    put(task, in: "small_tasks")
                }
                dropped = nil
            } else {
                dropped = "no task id"
            }
        case "tick_small_task": dropped = setSmallTaskState(data, to: "done")
        case "drop_small_task": dropped = setSmallTaskState(data, to: "dropped")
        case "add_task", "tick_task", "untick_task", "delete_task":
            dropped = plannerTaskAction(type, data: data, at: action["at"] as? String ?? stamp())
        case "tick_deadline": dropped = setDeadline(data, ticked: true)
        case "untick_deadline": dropped = setDeadline(data, ticked: false)
        case "tick_note_task": dropped = searchFixture.tickNoteTask(data)
        case "read_progress", "set_book_pct": dropped = nil
        case "set_setting":
            dropped = setSettingLocked(data)
        case "start_timer":
            if let timerId = data["id"] as? String {
                // One at a time, as on the real server.
                for var other in tables["timer_sessions"] ?? [] where supportsTimer && other["ended_at"] == nil {
                    other["ended_at"] = stamp()
                    other["state"] = "stopped"
                    put(other, in: "timer_sessions")
                }
                var timer: [String: Any] = [
                    "id": timerId, "started_at": stamp(), "extended_minutes": 0, "state": "running",
                ]
                if let blockId = data["block_id"] as? String { timer["block_id"] = blockId }
                if let minutes = data["minutes"] as? Int { timer["minutes"] = minutes }
                put(timer, in: "timer_sessions")
                dropped = nil
            } else {
                dropped = "no timer id"
            }
        case "extend_timer":
            if let timerId = data["timer_id"] as? String, var timer = row(in: "timer_sessions", id: timerId) {
                let extra = data["minutes"] as? Int ?? 0
                timer["extended_minutes"] = (timer["extended_minutes"] as? Int ?? 0) + extra
                put(timer, in: "timer_sessions")
                dropped = nil
            } else {
                dropped = "timer not found"
            }
        case "stop_timer":
            if let timerId = data["timer_id"] as? String, var timer = row(in: "timer_sessions", id: timerId) {
                timer["ended_at"] = stamp()
                timer["state"] = data["outcome"] as? String ?? "stopped"
                put(timer, in: "timer_sessions")
                dropped = nil
            } else {
                dropped = "timer not found"
            }
        case "add_pick": dropped = addPickLocked(data)
        case "remove_pick":
            if let pickId = data["pick_id"] as? String, var pick = row(in: "inbox_picks", id: pickId) {
                if pick["removed_at"] == nil {
                    pick["removed_at"] = stamp()
                    put(pick, in: "inbox_picks")
                }
                dropped = nil
            } else {
                dropped = "no such pick"
            }
        case "send_inbox":
            if let day = data["day"] as? String, !day.isEmpty {
                put(["key": "inbox_sent:" + day, "value": stamp()], in: "settings")
                inboxSends += 1
                placePicksLocked(day: day)
                dropped = nil
            } else {
                dropped = "bad day"
            }
        case "skip_plan":
            let reason = (data["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let day = data["day"] as? String, reason.count >= 3 {
                put(["id": "skip:" + day, "day": day, "reason": reason, "at": stamp()], in: "plan_skips")
                dropped = nil
            } else {
                dropped = "reason too short"
            }
        case "week_decide", "week_pick_chunk", "week_done":
            dropped = week.apply(type: type, data: data, today: today)
        case "tick_routine_step":
            if let routine = data["routine"] as? String, let day = data["day"] as? String,
               let step = data["step"] as? Int, let done = data["done"] as? Bool, step >= 1 {
                routineSteps["\(routine)|\(day)|\(step)"] = done
                dropped = nil
            } else {
                dropped = "bad step"
            }
        case "clear_stuck":
            dropped = searchFixture.clear(data)
        case "ate", "skip_meal":
            if let meal = data["id"] as? String {
                let undo = (data["done"] as? Bool) == false
                mealStates[meal] = undo ? "planned" : (type == "ate" ? "ate" : "skipped")
                dropped = nil
            } else {
                dropped = "bad id"
            }
        case "swap_meal":
            if let meal = data["id"] as? String, let recipe = data["recipe"] as? String {
                mealSwaps[meal] = recipe
                dropped = nil
            } else {
                dropped = "missing recipe"
            }
        case "add_capture", "undo_capture", "review_capture", "approve_draft", "resolve_review":
            let outcome = captureActionLocked(type, data)
            seenActionIds.insert(id)
            if let reason = outcome.dropped { return ["id": id, "result": "dropped", "reason": reason] }
            applied += 1
            var answer: [String: Any] = ["id": id, "result": "applied"]
            for (key, value) in outcome.extra { answer[key] = value }
            return answer
        default:
            if let result = gymState.act(type: type, data: data, at: stamp()) {
                dropped = result
            } else {
                dropped = "unknown action"
            }
        }

        // Applied or dropped, the answer is final: the same id again is a duplicate.
        seenActionIds.insert(id)
        if let reason = dropped {
            return ["id": id, "result": "dropped", "reason": reason]
        }
        applied += 1
        var answer: [String: Any] = ["id": id, "result": "applied"]
        // As the server does: the next change to this to-do has to name it.
        if type.hasSuffix("_task"), let key = data["id"] as? String, let task = row(in: "tasks", id: key) {
            answer["version"] = task["version"]
        }
        return answer
    }

    /// A change to an event, a deadline, a card or a step (or a to-do's words), checked by version as the
    /// server does.
    private func planLocked(_ type: String, _ data: [String: Any], id: String, at: String) -> [String: Any] {
        guard let table = FixturePlan.table(of: type), let key = data["id"] as? String else {
            return ["id": id, "result": "dropped", "reason": "missing id"]
        }
        let before = row(in: table, id: key)
        switch FixturePlan.apply(type, data, to: before, at: at) {
        case .refused(let reason):
            var answer: [String: Any] = ["id": id, "result": "dropped", "reason": reason]
            if reason == "stale" { answer["row"] = before }
            return answer
        case .applied(let next, let new):
            put(next, in: table)
            applied += 1
            var answer: [String: Any] = ["id": id, "result": "applied"]
            answer["version"] = next["version"]
            if let new, let newId = new["id"] as? String {
                put(new, in: table)
                answer["new_version"] = 1
                changedDays[id] = (key, data["day"] as? String ?? "", newId)
            }
            return answer
        }
    }

    /// Takes a change_event_day back ("<action id>#1"). False when it was not one.
    private func undoDayLocked(_ data: [String: Any]) -> Bool {
        guard let audit = data["audit_id"] as? String, audit.hasSuffix("#1"),
              let change = changedDays.removeValue(forKey: String(audit.dropLast(2))),
              var event = row(in: "events", id: change.event) else { return false }
        event["skip_days"] = (event["skip_days"] as? String ?? "").split(separator: " ").filter { $0 != change.day }.joined(separator: " ")
        event["version"] = (event["version"] as? Int ?? 1) + 1
        put(event, in: "events")
        remove(id: change.new, from: "events")
        return true
    }

    /// A row of a table as it is now (tests).
    func planRow(_ table: String, _ id: String) -> [String: Any]? { locked { row(in: table, id: id) } }
    /// Changes a row as the laptop would, one version on (tests).
    func changeElsewhere(_ table: String, _ id: String, _ fields: [String: Any]) {
        locked {
            guard var next = row(in: table, id: id) else { return }
            next.merge(fields) { _, new in new }
            next["version"] = (next["version"] as? Int ?? 1) + 1
            put(next, in: table)
        }
    }

    private func plannerTaskAction(_ type: String, data: [String: Any], at: String) -> String? {
        guard supportsPlannerTasks else { return "unknown action" }
        guard let id = data["id"] as? String, !id.isEmpty else { return "missing id" }
        if type == "add_task" {
            guard let list = data["list"] as? String, PlannerTaskList(rawValue: list) != nil else { return "bad list" }
            guard let text = data["title"] as? String else { return "bad title" }
            let title = SmallTaskRules.cleanTitle(text)
            guard !title.isEmpty else { return "bad title" }
            if row(in: "tasks", id: id) != nil { return nil }
            let lastRank = tables["tasks"]?.filter { $0["list"] as? String == list }
                .compactMap { $0["sort_rank"] as? String }.max() ?? ""
            var task: [String: Any] = ["id": id, "list": list, "title": title, "sort_rank": lastRank + "i",
                                        "version": 1, "created_at": at]
            task["area"] = data["area"]
            task["module"] = data["module"]
            task["due_day"] = data["due_day"]
            put(task, in: "tasks")
        } else {
            guard var task = row(in: "tasks", id: id) else { return "no such task" }
            if type == "delete_task", supportsPlan {
                task["deleted_at"] = at
                task["version"] = (task["version"] as? Int ?? 1) + 1
                put(task, in: "tasks")
            } else if type == "delete_task" {
                remove(id: id, from: "tasks")
            } else {
                // As the server does: nothing to do, or a later tick or untick elsewhere (`ticked_last`) stands.
                if (task["done_at"] is String) == (type == "tick_task") { return nil }
                if let last = task["ticked_last"] as? String, at < last { return "older than current state" }
                task["done_at"] = type == "tick_task" ? at : nil
                task["version"] = (task["version"] as? Int ?? 1) + 1
                put(task, in: "tasks")
            }
        }
        return nil
    }

    private func addPickLocked(_ data: [String: Any]) -> String? {
        guard let pickId = data["id"] as? String, !pickId.isEmpty else { return "missing id" }
        guard let day = data["day"] as? String, !day.isEmpty else { return "bad day" }
        guard let type = data["type"] as? String, ["chunk", "meal", "gym", "wish"].contains(type) else {
            return "bad type"
        }
        if type == "wish", (data["text"] as? String ?? "").isEmpty { return "missing text" }
        if type != "wish", (data["ref"] as? String ?? "").isEmpty { return "missing ref" }
        if row(in: "inbox_picks", id: pickId) != nil { return nil }
        var pick: [String: Any] = ["id": pickId, "day": day, "type": type, "at": stamp()]
        for key in ["ref", "text", "slot_start"] {
            if let value = data[key] as? String { pick[key] = value }
        }
        if let minutes = data["slot_min"] as? Int { pick["slot_min"] = minutes }
        put(pick, in: "inbox_picks")
        return nil
    }

    // MARK: - Night (invented)

    /// The next chunk per invented board (version C).
    static let nightChunks: [[String: Any]] = [
        ["id": "cmoda-03", "board": "Module A", "code": "MODA", "title": "Module A: practice set 3",
         "min": 90, "first": "Do question 1 on paper", "kind": "study"],
        ["id": "cmodb-01", "board": "Module B", "code": "MODB", "title": "Module B: lab write-up intro",
         "min": 30, "first": "Open the lab sheet", "kind": "study"],
        ["id": "guitar-02", "board": "Guitar", "code": "GTR", "title": "Guitar: second chord shape",
         "min": 45, "first": "Tune the guitar", "kind": "life"],
    ]
    static let nightMeals = ["Lentil soup", "Rice and beans", "Porridge"]
    static let nightSplits: [[String: Any]] = [
        ["id": "upper-a", "name": "Upper body A"],
        ["id": "lower-a", "name": "Lower body A"],
    ]

    private func nightLocked() -> [String: Any] {
        let day = DayKey.key(today, addingDays: 1)
        let todays = todayBlocksLocked()
        func items(_ state: String) -> [[String: Any]] {
            todays.filter { ($0["state"] as? String) == state }
                .map { ["id": $0["id"] as? String ?? "", "title": $0["title"] as? String ?? ""] }
        }
        let carried = (tables["small_tasks"] ?? []).filter {
            ($0["state"] as? String) == "open" && ($0["carried_days"] as? Int ?? 0) > 0
        }.map { ["id": $0["id"] as? String ?? "", "title": $0["title"] as? String ?? ""] }

        // The review inbox (N6), as the real server sends it: kind, line and choices per item.
        let inbox = reviewRows

        let plan: [String: Any] = ["state": plannedDays.contains(day) ? "accepted" : "none",
                                   "reasons": [String](), "inbox_version": inboxSends]
        // A chunk with a block that still counts is no board's next one.
        let taken = Set((tables["blocks"] ?? []).filter { ($0["state"] as? String) != "not_needed" }
            .compactMap { $0["chunk_id"] as? String })
        let chunks = FixtureServer.nightChunks.filter { !taken.contains($0["id"] as? String ?? "") }
        return [
            "day": day,
            "review": ["done": items("done"), "not_needed": items("not_needed"), "carried": carried],
            "chunks": chunks,
            "meals": FixtureServer.nightMeals,
            "gym_splits": FixtureServer.nightSplits,
            "special_dates": [["date": today, "title": "A friend's birthday"]],
            "inbox": inbox,
            "sorted": sortedRows,
            "plan": plan,
            "events": [["start": "14:00", "end": "15:00", "title": "Module B lab", "end_given": true]],
            "gaps": [
                ["start": "08:00", "end": "10:00", "min": 120],
                ["start": "11:30", "end": "14:00", "min": 150],
                ["start": "15:00", "end": "23:00", "min": 480],
            ],
        ]
    }

    // MARK: - Capture and the review inbox (N6, invented)

    static let captureChoices = ["event", "task", "thought", "quote", "summary", "bin"]

    static let seedReview: [[String: Any]] = [
        ["id": "rvc-cap-seed-1", "kind": "capture", "title": "Screenshot of a timetable change",
         "line": "No clear date and time", "choices": captureChoices, "capture_id": "cap-seed-1"],
        ["id": "draft-cmoda-04", "kind": "draft", "title": "Module A: write up practice set 3",
         "line": "Module A draft, 50 min", "choices": ["approve", "edit", "bin"],
         "first": "Open your marked answers (5 min)"],
        ["id": "rv-seed-ns", "kind": "next_step", "title": "Sort the loft", "line": "Next step with no area",
         "choices": ["task", "bin"]],
    ]

    /// N7: a summarised link waiting in the review inbox (invented).
    static let seedSummarised: [String: Any] = [
        "id": "rvc-cap-seed-3", "kind": "capture", "title": "https://example.com/watch/demo-chords",
        "line": "Summarised: suggests Small tasks (Free time)",
        "choices": ["task", "thought", "quote", "event", "keep", "bin"], "capture_id": "cap-seed-3",
        "suggestion": "task", "area": "Free time", "summary_title": "Demo chord video", "summary_read": "full",
        "summary": "## What it is\nAn invented video about three guitar chords.\n\n## Five most useful points\n"
            + "1. Start with G, C and D.\n2. Keep the thumb behind the neck.\n3. Strum down on each beat.\n"
            + "4. Switch chords slowly first.\n5. Practise five minutes a day.\n\n## Dated\nNothing dated.\n\n"
            + "## Suggested route\nA Small task in Free time: practise the three chords.",
    ]

    /// N7 task 7: nine more summarised captures for the AI testers' build only (ten in all), so a
    /// persona can review ten. Invented; the UI tests never see them.
    static var testerSummaries: [[String: Any]] {
        #if TESTERS
        let items: [(String, String, String, String?, String, String)] = [
            ("https://example.org/articles/spaced-repetition", "Spaced repetition, explained", "source", nil, "full",
             "## What it is\nAn invented article on spacing study sessions.\n\n## Five most useful points\n1. Review after one day.\n2. Then after three days.\n3. Then after a week.\n4. Test yourself rather than reread.\n5. Keep sessions short.\n\n## Dated\nNothing dated.\n\n## Suggested route\nSources, for study method notes."),
            ("https://example.com/repo/demo-planner", "demo-planner: a tiny CLI planner", "keep", nil, "full",
             "## What it is\nAn invented code repository for planning days in a terminal.\n\n## Five most useful points\n1. Written in an invented language.\n2. MIT licence.\n3. One command adds a task.\n4. Another lists today.\nNo more.\n\n## Dated\nNothing dated.\n\n## Suggested route\nKeep, as a reference."),
            ("https://example.com/watch/demo-lecture", "Demo lecture on beams", "board", "Education", "full",
             "## What it is\nFrom the video's description; the video itself was not read. An invented lecture on beam bending.\n\n## Five most useful points\n1. Covers simply supported beams.\n2. Shows a shear force diagram.\n3. Works one example.\nNo more.\n\n## Dated\nNothing dated.\n\n## Suggested route\nThe Module A board."),
            ("https://example.com/clip/demo-dance", "Video (could not read it)", "keep", nil, "title only",
             "## What it is\nCould not read the video.\n\n## Five most useful points\nNo more.\n\n## Dated\nNothing dated.\n\n## Suggested route\nKeep it until you open it yourself."),
            ("Screenshot", "Gym class timetable", "task", "Free time", "full",
             "## What it is\nAn invented screenshot of a gym's class list.\n\n## Five most useful points\n1. Spin on Tuesdays.\n2. Yoga on Thursdays.\n3. Booking opens 48 hours before.\nNo more.\n\n## Dated\nBooking closes Sun 13 Dec.\n\n## Suggested route\nA Small task: book one class."),
            ("https://example.org/offers/demo-sale", "An invented sale page", "bin", nil, "full",
             "## What it is\nAn advert for an invented shop.\n\n## Five most useful points\n1. Ten percent off.\nNo more.\n\n## Dated\nEnds Fri 11 Dec.\n\n## Suggested route\nBin: an advert."),
            ("https://example.org/essays/attention", "An essay on attention", "thought", nil, "full",
             "## What it is\nAn invented essay about noticing where attention goes.\n\n## Five most useful points\n1. Attention is a budget.\n2. Notice switches.\n3. Fewer open tabs.\n4. One thing at a time.\n5. Rest counts.\n\n## Dated\nNothing dated.\n\n## Suggested route\nFleeting, as a thought."),
            ("https://example.com/events/demo-careers-fair", "Demo careers fair", "task", "Education", "full",
             "## What it is\nAn invented careers fair page.\n\n## Five most useful points\n1. Twenty invented employers.\n2. Free to attend.\n3. Bring a CV.\nNo more.\n\n## Dated\nWed 16 Dec, 13:00 to 17:00.\n\n## Suggested route\nA Small task: register."),
            ("https://example.org/recipes/demo-soup", "Demo lentil soup", "source", nil, "full",
             "## What it is\nAn invented recipe page.\n\n## Five most useful points\n1. Serves four.\n2. Thirty minutes.\n3. Freezes well.\nNo more.\n\n## Dated\nNothing dated.\n\n## Suggested route\nSources, for the recipe list."),
        ]
        let where_: [String: String] = ["board": "a board", "task": "Small tasks", "thought": "Fleeting", "source": "Sources", "bin": "the bin", "keep": "keep it"]
        return items.enumerated().map { index, item in
            let id = "cap-tester-\(index + 1)"
            var line = "Summarised: suggests \(where_[item.2] ?? item.2)" + (item.3.map { " (\($0))" } ?? "")
            if item.4 == "title only" { line += "; could not read it, title only" }
            var row: [String: Any] = ["id": "rvc-" + id, "kind": "capture", "title": item.0, "line": line,
                                      "choices": ["task", "thought", "quote", "event", "keep", "bin"], "capture_id": id,
                                      "suggestion": item.2, "summary_title": item.1, "summary_read": item.4, "summary": item.5]
            if let area = item.3 { row["area"] = area }
            return row
        }
        #else
        return []
        #endif
    }

    /// N7: the audit log, newest first (invented). The capture filing can be undone.
    private func auditLocked() -> [[String: Any]] {
        var rows: [[String: Any]] = []
        let seedUndone = captureRows["cap-seed-2"]?["route"] as? String == "review"
        if seedUndone {
            rows.append(["id": "audit-undo-seed-2", "at": "2026-12-07T09:05:00.000Z", "who": "You",
                         "line": "Capture undone", "detail": "Shift at Example Cafe, Sat 10:00"])
        }
        rows.append(["id": "audit-seed-3", "at": "2026-12-07T09:02:00.000Z", "who": "Invictus",
                     "line": "Capture summarised", "detail": "Demo chord video"])
        var filed: [String: Any] = ["id": "audit-seed-2", "at": "2026-12-07T09:01:00.000Z", "who": "Invictus",
                                    "line": "Added to Events, 2026-12-12 10:00", "detail": "Shift at Example Cafe, Sat 10:00"]
        if !seedUndone { filed["undo"] = ["type": "undo_capture", "data": ["capture_id": "cap-seed-2"]] }
        rows.append(filed)
        rows.append(["id": "audit-seed-1", "at": "2026-12-06T22:10:00.000Z", "who": "You",
                     "line": "Replanned from now", "detail": NSNull()])
        return rows
    }

    static let seedSorted: [[String: Any]] = [
        ["id": "cap-seed-2", "title": "Shift at Example Cafe, Sat 10:00", "route": "event", "state": "routed"],
    ]

    /// How many images were uploaded.
    var uploadsReceived: Int { locked { uploadCount } }
    /// A capture as the fixture filed it: type, title, route, state.
    func capture(id: String) -> [String: Any]? { locked { captureRows[id] } }
    /// The review inbox item ids.
    var reviewIds: [String] { locked { reviewRows.compactMap { $0["id"] as? String } } }

    private static func routeLine(_ route: String, area: String? = nil) -> String {
        switch route {
        case "thought": return "Saved as a thought"
        case "task": return "Added to Small tasks" + (area.map { " (\($0))" } ?? "")
        case "summary": return "Waiting for a summary"
        case "event": return "Added to Events"
        case "quote": return "Saved to Sources"
        case "bin": return "Binned"
        default: return "In the review inbox"
        }
    }

    /// A short version of the real router: thoughts, tasks with an area and links file themselves;
    /// the rest waits in the review inbox. Returns nil-or-reason and the answer's extra fields.
    private func captureActionLocked(_ type: String, _ data: [String: Any]) -> (dropped: String?, extra: [String: Any]) {
        let areas = ["Faith", "Education", "Interests", "Free time"]
        switch type {
        case "add_capture":
            guard let id = data["id"] as? String, !id.isEmpty else { return ("missing id", [:]) }
            if let row = captureRows[id] { return (nil, ["existing": true, "capture_id": id, "route": row["route"] ?? ""]) }
            let kind = data["type"] as? String ?? ""
            let text = (data["text"] as? String) ?? (data["url"] as? String) ?? ""
            guard !text.isEmpty || data["upload_name"] != nil else { return ("empty capture", [:]) }
            let title = text.isEmpty ? (kind == "photo" ? "Photo" : "Screenshot") : String(text.prefix(80))
            let area = data["area"] as? String
            let route: String
            switch kind {
            case "thought": route = "thought"
            case "link": route = "summary"
            case "task": route = (area.map { areas.contains($0) } ?? false) ? "task" : "review"
            default: route = "review"
            }
            fileCaptureLocked(id: id, kind: kind, title: title, route: route, area: area)
            return (nil, ["capture_id": id, "route": route, "line": FixtureServer.routeLine(route, area: area),
                          "undoable": route != "review", "state": route == "review" ? "in_review" : "routed"])
        case "undo_capture":
            guard let id = data["capture_id"] as? String, var row = captureRows[id] else { return ("no such capture", [:]) }
            guard let route = row["route"] as? String, route != "review" else { return ("nothing to undo", [:]) }
            if route == "task" { remove(id: "cap-" + id, from: "small_tasks") }
            row["route"] = "review"
            row["state"] = "in_review"
            captureRows[id] = row
            sortedRows.removeAll { ($0["id"] as? String) == id }
            if let was = settledReview.removeValue(forKey: id) {
                // It was in the inbox before he filed it: it comes back as it was (its summary and
                // suggestion too) and where it was, as the real server's item does.
                reviewRows.insert(was.row, at: min(was.index, reviewRows.count))
            } else {
                reviewRows.append(["id": "rvc-" + id, "kind": "capture", "title": row["title"] ?? "",
                                   "line": "Undone", "choices": FixtureServer.captureChoices, "capture_id": id])
            }
            return (nil, ["capture_id": id, "state": "in_review"])
        case "review_capture":
            guard let id = data["capture_id"] as? String else { return ("missing capture_id", [:]) }
            guard let choice = data["choice"] as? String, (FixtureServer.captureChoices + ["keep"]).contains(choice) else {
                return ("bad choice", [:])
            }
            guard reviewRows.contains(where: { ($0["capture_id"] as? String) == id }) else { return ("already sorted", [:]) }
            let area = data["area"] as? String
            if choice == "task", !(area.map { areas.contains($0) } ?? false) { return ("bad area", [:]) }
            let title = (data["title"] as? String) ?? (reviewRows.first { ($0["capture_id"] as? String) == id }?["title"] as? String) ?? ""
            if let index = reviewRows.firstIndex(where: { ($0["capture_id"] as? String) == id }) {
                settledReview[id] = (index, reviewRows[index])
            }
            reviewRows.removeAll { ($0["capture_id"] as? String) == id }
            fileCaptureLocked(id: id, kind: captureRows[id]?["type"] as? String ?? "text", title: title, route: choice, area: area)
            return (nil, ["capture_id": id, "route": choice, "line": FixtureServer.routeLine(choice, area: area),
                          "undoable": true])
        case "approve_draft", "resolve_review":
            guard let id = data["item_id"] as? String, reviewRows.contains(where: { ($0["id"] as? String) == id }) else {
                return ("no such item", [:])
            }
            let choice = data["choice"] as? String ?? ""
            if type == "resolve_review", choice == "task" {
                guard let area = data["area"] as? String, areas.contains(area) else { return ("bad area", [:]) }
                let title = reviewRows.first { ($0["id"] as? String) == id }?["title"] as? String ?? ""
                put(["id": "rv-task-" + id, "title": title, "area": area, "created_day": today, "state": "open",
                     "carried_days": 0, "source": "next_steps"], in: "small_tasks")
            }
            if type == "approve_draft", choice == "edit", (data["title"] as? String ?? "").isEmpty { return ("missing title", [:]) }
            reviewRows.removeAll { ($0["id"] as? String) == id }
            return (nil, ["item_id": id, "choice": choice])
        default:
            return ("unknown action", [:])
        }
    }

    private func fileCaptureLocked(id: String, kind: String, title: String, route: String, area: String?) {
        captureRows[id] = ["type": kind, "title": title, "route": route,
                           "state": route == "review" ? "in_review" : (route == "bin" ? "binned" : "routed")]
        switch route {
        case "review":
            reviewRows.append(["id": "rvc-" + id, "kind": "capture", "title": title, "line": "Needs you",
                               "choices": FixtureServer.captureChoices, "capture_id": id])
        case "task":
            put(["id": "cap-" + id, "title": title, "area": area ?? "Free time", "created_day": today, "state": "open",
                 "carried_days": 0, "source": "capture"], in: "small_tasks")
            sortedRows.insert(["id": id, "title": title, "route": route, "state": "routed"], at: 0)
        case "bin":
            break
        default:
            sortedRows.insert(["id": id, "title": title, "route": route, "state": "routed"], at: 0)
        }
        // The night changes with every capture: a sync must see it even when no table row moved.
        seq += 1
        log.append((seq: seq, table: "captures", id: id))
    }

    private func setBlockState(_ data: [String: Any], to state: String) -> String? {
        guard let id = data["block_id"] as? String, var block = row(in: "blocks", id: id) else {
            return "block replaced"
        }
        block["state"] = state
        put(block, in: "blocks")
        return nil
    }

    /// Only the keys the real server takes from the app, and the day he opens by its own rule.
    private func setSettingLocked(_ data: [String: Any]) -> String? {
        let keys = ["offset", "pending_ticks", "auto_sort", "write_cap", "meal_window", "night_lock", OpenDay.settingKey]
        guard let key = data["key"] as? String,
              keys.contains(key) || AutonomyType.all.contains(where: { $0.settingKey == key }) else { return "setting not allowed" }
        guard let value = data["value"] as? String else { return "bad value" }
        if key == "night_lock", !["on", "off"].contains(value) { return "bad value" }
        if key == OpenDay.settingKey {
            let now = clock()
            // A day key and nothing else comes back from the day's own noon.
            guard let noon = DayKey.date(day: value, hour: 12, minute: 0), DayKey.key(for: noon) == value else { return "bad day" }
            // Going back to the clock's own day is allowed (Undo after "Start new day").
            if value < DayKey.key(for: now) { return "day is past" }
            if value > DayKey.key(DayKey.key(for: now), addingDays: 1) { return "day is too far ahead" }
        }
        put(["key": key, "value": value], in: "settings")
        return nil
    }

    // The planner's day actions, with the real server's main checks (its own tests cover the rest).

    /// A block may move onto a ticked one, but a new block may not (`overDone` false), as on the server.
    private func overlapsLocked(day: String, start: String, end: String, except: String? = nil, overDone: Bool = true) -> Bool {
        guard let from = ISOTime.parse(start), let to = ISOTime.parse(end) else { return true }
        return (tables["blocks"] ?? []).contains { block in
            guard (block["day"] as? String) == day, (block["id"] as? String) != except,
                  (block["state"] as? String) != "not_needed", !(overDone && (block["state"] as? String) == "done"),
                  let a = ISOTime.parse(block["start_at"] as? String ?? ""),
                  let b = ISOTime.parse(block["end_at"] as? String ?? "") else { return false }
            return a < to && b > from
        }
    }

    /// Whether a block lies inside a day, 04:00 to 04:00.
    private func isOnDay(_ day: String, from: Date, to: Date) -> Bool {
        guard let start = DayKey.date(day: day, hour: 4, minute: 0) else { return false }
        return from >= start && to <= QuickWhen.end(of: day, after: start)
    }

    private func addBlockLocked(id: String, day: String, start: String, minutes: Int, title: String, kind: String,
                                extra: [String: Any] = [:]) -> String? {
        guard let from = ISOTime.parse(start) else { return "bad start_at" }
        if day < DayKey.key(for: clock()) { return "day is past" }
        if row(in: "blocks", id: id) != nil { return "id taken" }
        let ends = from.addingTimeInterval(TimeInterval(minutes) * 60)
        guard isOnDay(day, from: from, to: ends) else { return "not on that day" }
        let end = ISOTime.string(from: ends)
        if overlapsLocked(day: day, start: start, end: end, overDone: false) { return "overlap" }
        var block: [String: Any] = ["id": id, "plan_id": "planner", "day": day, "start_at": start, "end_at": end,
                                    "title": title, "kind": kind, "link_type": "none", "state": "planned"]
        block.merge(extra) { _, new in new }
        put(block, in: "blocks")
        return nil
    }

    private func moveBlockLocked(_ data: [String: Any], actionId: String) -> String? {
        guard let id = data["block_id"] as? String, var block = row(in: "blocks", id: id) else { return "no such block" }
        guard (block["kind"] as? String) != "fixed" else { return "fixed block" }
        guard (block["state"] as? String) == "planned" else { return "not planned" }
        guard let start = data["start_at"] as? String, let end = data["end_at"] as? String,
              let from = ISOTime.parse(start), let to = ISOTime.parse(end) else { return "bad slot" }
        let day = block["day"] as? String ?? ""
        if day < DayKey.key(for: clock()) { return "day is past" }
        if to <= from || to.timeIntervalSince(from) > 12 * 3600 { return "bad length" }
        guard isOnDay(day, from: from, to: to) else { return "not on that day" }
        if from < clock() { return "slot in the past" }
        if overlapsLocked(day: day, start: start, end: end, except: id) { return "overlap" }
        undoRows[actionId] = [(table: "blocks", id: id, before: block)]
        block["start_at"] = start
        block["end_at"] = end
        put(block, in: "blocks")
        return nil
    }

    /// The Rhythm note's usual times (invented).
    static let usualWake = "08:00"
    static let usualSleep = "00:00"

    /// The times he set for a day, as stored: nil when there is no row.
    func dayTimes(_ day: String) -> (wake: String?, sleep: String?)? {
        locked { row(in: "day_settings", id: day).map { ($0["wake_time"] as? String, $0["sleep_time"] as? String) } }
    }

    /// Keeps the times and, on a new wake time, moves the planned blocks by the same amount (the
    /// server's rule K4b): never before now, and past anything in the way.
    private func setDayTimesLocked(_ data: [String: Any]) -> String? {
        guard supportsDayTimes else { return "unknown action type" }
        guard let day = data["day"] as? String, !day.isEmpty else { return "bad day" }
        if day < DayKey.key(for: clock()) { return "day is past" }
        let fields = ["wake_time", "sleep_time"].filter { data[$0] != nil }
        if fields.isEmpty { return "missing day times" }
        for field in fields where !(data[field] is NSNull) && DayTimes.minutes(data[field] as? String) == nil {
            return "bad " + field
        }
        var times = row(in: "day_settings", id: day) ?? ["day": day]
        let before = times["wake_time"] as? String ?? FixtureServer.usualWake
        for field in fields { times[field] = data[field] as? String }
        // As the server does: minutes since 04:00, and the day has to end by the next one.
        let up = ((DayTimes.minutes(times["wake_time"] as? String ?? FixtureServer.usualWake) ?? 0) + 1200) % 1440
        let bed = ((DayTimes.minutes(times["sleep_time"] as? String ?? FixtureServer.usualSleep) ?? 0) + 1200) % 1440
        if bed != 0 && bed <= up { return "sleep must be after wake and by 04:00" }
        times["version"] = (times["version"] as? Int ?? 0) + 1
        put(times, in: "day_settings")
        let after = times["wake_time"] as? String ?? FixtureServer.usualWake
        if let old = DayTimes.minutes(before), let new = DayTimes.minutes(after), old != new {
            shiftDayLocked(day, by: TimeInterval((new - old) * 60))
        }
        return nil
    }

    private func shiftDayLocked(_ day: String, by shift: TimeInterval) {
        guard let dayEnd = DayKey.date(day: DayKey.key(day, addingDays: 1), hour: 4, minute: 0) else { return }
        var busy: [DayMoves.Span] = []
        var moving: [(row: [String: Any], start: Date, end: Date)] = []
        for block in tables["blocks"] ?? [] where (block["day"] as? String) == day {
            guard let start = ISOTime.parse(block["start_at"] as? String ?? ""),
                  let end = ISOTime.parse(block["end_at"] as? String ?? "") else { continue }
            let state = block["state"] as? String ?? ""
            if state == "planned", (block["kind"] as? String) != "fixed" {
                moving.append((block, start, end))
            } else if state != "not_needed" {
                busy.append((start, end))
            }
        }
        for item in moving.sorted(by: { $0.start < $1.start }) {
            let length = item.end.timeIntervalSince(item.start)
            let wanted = max(item.start.addingTimeInterval(shift), clock())
            guard let start = DayMoves.nextFree(length: length, from: wanted, busy: busy, latest: dayEnd) else {
                busy.append((item.start, item.end))
                continue
            }
            busy.append((start, start.addingTimeInterval(length)))
            if start == item.start { continue }
            var block = item.row
            block["start_at"] = ISOTime.string(from: start)
            block["end_at"] = ISOTime.string(from: start.addingTimeInterval(length))
            put(block, in: "blocks")
        }
    }

    private func missedTomorrowLocked(_ data: [String: Any], actionId: String) -> String? {
        guard let id = data["block_id"] as? String, let newId = data["new_block_id"] as? String,
              var block = row(in: "blocks", id: id) else { return "no such block" }
        guard (block["kind"] as? String) != "fixed" else { return "fixed block" }
        guard (block["state"] as? String) == "planned" else { return "not planned" }
        guard let from = ISOTime.parse(block["start_at"] as? String ?? ""),
              let to = ISOTime.parse(block["end_at"] as? String ?? "") else { return "bad slot" }
        // Carrying one block over does not plan the day, on the real server either.
        let own = block["day"] as? String ?? today
        let asked = supportsPlan ? data["day"] as? String : nil
        let day = asked ?? DayKey.key(own, addingDays: 1)
        guard day > own else { return "bad day" }
        let minutes = Int(to.timeIntervalSince(from) / 60)
        let wanted = asked == nil ? nil : ISOTime.parse(data["start_at"] as? String ?? "")
        guard let start = wanted ?? firstGapLocked(day: day, minutes: minutes) else { return "no room" }
        let dropped = addBlockLocked(id: newId, day: day, start: ISOTime.string(from: start),
                                     minutes: minutes,
                                     title: block["title"] as? String ?? "", kind: block["kind"] as? String ?? "life")
        if dropped != nil { return dropped }
        undoRows[actionId] = [(table: "blocks", id: newId, before: nil), (table: "blocks", id: id, before: block)]
        block["state"] = "not_needed"
        put(block, in: "blocks")
        return nil
    }

    /// The first time on a day long enough, from 08:00.
    private func firstGapLocked(day: String, minutes: Int) -> Date? {
        guard let from = DayKey.date(day: day, hour: 8, minute: 0), let latest = DayKey.date(day: day, hour: 23, minute: 0) else { return nil }
        let busy = (tables["blocks"] ?? []).compactMap { block -> DayMoves.Span? in
            guard (block["day"] as? String) == day, (block["state"] as? String) != "not_needed",
                  let start = ISOTime.parse(block["start_at"] as? String ?? ""),
                  let end = ISOTime.parse(block["end_at"] as? String ?? "") else { return nil }
            return (start, end)
        }
        return DayMoves.nextFree(length: TimeInterval(minutes * 60), from: from, busy: busy, latest: latest)
    }

    /// Tomorrow's fixed event as a block, unless it is there.
    private func addLabLocked(day: String) {
        let id = "fixed:\(day):14:00:Module B lab"
        guard row(in: "blocks", id: id) == nil, let start = DayKey.date(day: day, hour: 14, minute: 0) else { return }
        _ = addBlockLocked(id: id, day: day, start: ISOTime.string(from: start), minutes: 60, title: "Module B lab", kind: "fixed")
    }

    /// Tomorrow as the server makes it a day early: the routines and the fixed event.
    private func seedTomorrow() {
        let day = DayKey.key(today, addingDays: 1)
        let routines: [(id: String, hour: Int, minute: Int, length: Int, title: String)] = [
            ("tomorrow-morning", 8, 0, 15, "Morning"), ("tomorrow-evening", 18, 30, 30, "Evening reset"),
        ]
        for routine in routines {
            guard let start = DayKey.date(day: day, hour: routine.hour, minute: routine.minute) else { continue }
            _ = addBlockLocked(id: routine.id, day: day, start: ISOTime.string(from: start), minutes: routine.length,
                               title: routine.title, kind: "health", extra: ["link_type": "routine", "link": routine.title])
        }
        addLabLocked(day: day)
    }

    /// send_inbox: the chunk picks of a day become blocks, each at its own time or the first gap.
    private func placePicksLocked(day: String) {
        plannedDays.insert(day)
        addLabLocked(day: day)
        for pick in tables["inbox_picks"] ?? [] {
            guard (pick["day"] as? String) == day, pick["removed_at"] == nil, (pick["type"] as? String) == "chunk",
                  let pickId = pick["id"] as? String, row(in: "blocks", id: "pick:" + pickId) == nil,
                  let chunk = FixtureServer.nightChunks.first(where: { ($0["id"] as? String) == (pick["ref"] as? String) }) else { continue }
            let minutes = pick["slot_min"] as? Int ?? chunk["min"] as? Int ?? 30
            let slot = (pick["slot_start"] as? String ?? "").split(separator: ":").compactMap { Int($0) }
            let chosen = slot.count == 2 ? DayKey.date(day: day, hour: slot[0], minute: slot[1]) : nil
            guard let start = chosen ?? firstGapLocked(day: day, minutes: minutes) else { continue }
            _ = addBlockLocked(id: "pick:" + pickId, day: day, start: ISOTime.string(from: start), minutes: minutes,
                               title: chunk["title"] as? String ?? "", kind: chunk["kind"] as? String ?? "life",
                               extra: ["chunk_id": chunk["id"] ?? "", "first_step": chunk["first"] ?? ""])
        }
    }

    /// Takes back a place_task or a move_block, named "<action id>#undo": its rows are as they were.
    private func undoLocked(_ data: [String: Any]) -> String? {
        guard let audit = data["audit_id"] as? String, audit.hasSuffix("#undo"),
              let rows = undoRows.removeValue(forKey: String(audit.dropLast("#undo".count))) else { return "no such change" }
        for change in rows {
            guard var before = change.before else {
                remove(id: change.id, from: change.table)
                continue
            }
            if change.table == "tasks" {
                before["version"] = (row(in: "tasks", id: change.id)?["version"] as? Int ?? 1) + 1
            }
            put(before, in: change.table)
        }
        return nil
    }

    private func placeTaskLocked(_ data: [String: Any], actionId: String) -> String? {
        guard let taskId = data["task_id"] as? String, let task = row(in: "tasks", id: taskId) else { return "no such task" }
        guard let id = data["block_id"] as? String, let day = data["day"] as? String,
              let start = data["start_at"] as? String, let minutes = data["minutes"] as? Int else { return "bad minutes" }
        // It has a time already.
        guard task["anchor"] == nil else { return "job already placed" }
        let title = task["title"] as? String ?? ""
        let onDay = (tables["blocks"] ?? []).contains {
            ($0["day"] as? String) == day && ($0["link_type"] as? String) == "routine" && ($0["link"] as? String) == title
        }
        if onDay { return "job already placed" }
        let dropped = addBlockLocked(id: id, day: day, start: start, minutes: minutes, title: title, kind: "health",
                                     extra: ["link_type": "routine", "link": title])
        if dropped != nil { return dropped }
        // It is a job for that day now, so the to-do list leaves it to the timeline.
        var placed = task
        placed["due_day"] = day
        placed["anchor"] = ISOTime.parse(start).map { TimelineLayout.clock($0) }
        placed["length_min"] = minutes
        placed["version"] = (task["version"] as? Int ?? 1) + 1
        put(placed, in: "tasks")
        undoRows[actionId] = [(table: "blocks", id: id, before: nil), (table: "tasks", id: taskId, before: task)]
        return nil
    }

    private func placeChunksLocked(_ data: [String: Any]) -> String? {
        guard let day = data["day"] as? String, let items = data["items"] as? [[String: Any]], !items.isEmpty else {
            return "no items"
        }
        plannedDays.insert(day)
        for item in items {
            guard let ref = item["chunk"] as? String, let id = item["block_id"] as? String,
                  let start = item["start_at"] as? String,
                  let chunk = FixtureServer.nightChunks.first(where: { ($0["id"] as? String) == ref }) else {
                return "no such chunk"
            }
            let dropped = addBlockLocked(id: id, day: day, start: start,
                                         minutes: item["minutes"] as? Int ?? chunk["min"] as? Int ?? 30,
                                         title: chunk["title"] as? String ?? "", kind: chunk["kind"] as? String ?? "life",
                                         extra: ["chunk_id": ref, "first_step": chunk["first"] as? String ?? ""])
            if dropped != nil { return dropped }
        }
        return nil
    }

    private func setSmallTaskState(_ data: [String: Any], to state: String) -> String? {
        guard let id = data["task_id"] as? String, var task = row(in: "small_tasks", id: id) else {
            return "task not found"
        }
        task["state"] = state
        put(task, in: "small_tasks")
        return nil
    }

    private func setDeadline(_ data: [String: Any], ticked: Bool) -> String? {
        guard let key = data["deadline_key"] as? String,
              let index = deadlines.firstIndex(where: { ($0["key"] as? String) == key }) else {
            return "deadline not found"
        }
        deadlines[index]["ticked"] = ticked
        var tick = row(in: "deadline_ticks", id: key) ?? ["deadline_key": key]
        tick[ticked ? "ticked_at" : "unticked_at"] = stamp()
        put(tick, in: "deadline_ticks")
        return nil
    }

    // MARK: - Tables and the change log

    private static func idKey(for table: String) -> String {
        switch table {
        case "settings": return "key"
        case "deadline_ticks": return "deadline_key"
        case "day_settings": return "day"
        default: return "id"
        }
    }

    private func row(in table: String, id: String) -> [String: Any]? {
        let key = FixtureServer.idKey(for: table)
        return tables[table]?.first { ($0[key] as? String) == id }
    }

    /// Inserts or replaces a row and records the change under a new marker.
    private func put(_ row: [String: Any], in table: String) {
        let key = FixtureServer.idKey(for: table)
        guard let id = row[key] as? String else { return }
        var stamped = row
        if table != "deadline_ticks" { stamped["changed_at"] = stamp() }
        var rows = tables[table] ?? []
        if let index = rows.firstIndex(where: { ($0[key] as? String) == id }) {
            rows[index] = stamped
        } else {
            rows.append(stamped)
        }
        tables[table] = rows
        seq += 1
        log.append((seq: seq, table: table, id: id))
    }

    private func remove(id: String, from table: String) {
        let key = FixtureServer.idKey(for: table)
        var rows = tables[table] ?? []
        rows.removeAll { ($0[key] as? String) == id }
        tables[table] = rows
        seq += 1
        log.append((seq: seq, table: table, id: id))
    }

    /// The real server's replan_blocks, checked only for what the phone saw (the server's own
    /// tests cover the rest): all of it or none.
    private func replanBlocksLocked(_ data: [String: Any]) -> String? {
        guard let moves = data["moves"] as? [[String: Any]], !moves.isEmpty else { return "no moves" }
        for move in moves {
            guard let id = move["block_id"] as? String, let block = row(in: "blocks", id: id) else { return "stale" }
            if (block["state"] as? String) != "planned" { return "stale" }
            if (block["start_at"] as? String) != (move["seen_start_at"] as? String)
                || (block["end_at"] as? String) != (move["seen_end_at"] as? String) { return "stale" }
        }
        for move in moves {
            guard let id = move["block_id"] as? String, var block = row(in: "blocks", id: id) else { continue }
            switch move["choice"] as? String {
            case "now":
                block["start_at"] = move["start_at"]
                block["end_at"] = move["end_at"]
            case "later":
                block["state"] = "not_needed"
            default:
                continue
            }
            put(block, in: "blocks")
        }
        return nil
    }

    private func todayBlocksLocked() -> [[String: Any]] {
        let rows = (tables["blocks"] ?? []).filter { ($0["day"] as? String) == today }
        return rows.sorted { ($0["start_at"] as? String ?? "") < ($1["start_at"] as? String ?? "") }
    }

    private func stamp() -> String {
        ISOTime.string(from: clock())
    }

    private func locked<T>(_ work: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }

    // MARK: - Invented data

    private struct SeedBlock {
        let start: (Int, Int)
        let end: (Int, Int)
        let title: String
        let kind: String
        let state: String
        var chunkId: String? = nil
        var linkType: String = "none"
        var link: String? = nil
        var firstStep: String? = nil
    }

    /// An invented day, the same shape as Fixtures/day.json, placed on today's date.
    private static let seedBlocks: [SeedBlock] = [
        SeedBlock(start: (7, 0), end: (7, 30), title: "Porridge", kind: "health", state: "done",
                  linkType: "recipe", link: "Porridge"),
        SeedBlock(start: (8, 0), end: (9, 30), title: "Module A: read chapter 2", kind: "study", state: "planned",
                  chunkId: "a-02", firstStep: "Open the book at page 31 and read the first heading"),
        SeedBlock(start: (10, 0), end: (15, 0), title: "Shift at Example Cafe", kind: "fixed", state: "planned"),
        SeedBlock(start: (15, 15), end: (15, 45), title: "Rice and beans", kind: "health", state: "planned",
                  linkType: "recipe", link: "Rice and beans"),
        SeedBlock(start: (17, 0), end: (18, 0), title: "Gym: upper body", kind: "health", state: "planned",
                  linkType: "split", link: "Upper body A"),
        SeedBlock(start: (18, 30), end: (19, 0), title: "Laundry and tidy up", kind: "life", state: "planned",
                  linkType: "routine", link: "Evening reset", firstStep: "Put the dark wash on"),
        SeedBlock(start: (20, 0), end: (21, 30), title: "Free evening", kind: "free", state: "planned"),
    ]

    private func seed() {
        today = DayKey.key(for: clock())
        _ = addPlan(day: today, keepStates: [:])

        put(["id": "5d1f7c3e-8a2b-4c6d-9e0f-000000000101", "title": "Return the library book",
             "area": "Education", "created_day": DayKey.key(today, addingDays: -5), "state": "open",
             "carried_days": 5, "source": "app"], in: "small_tasks")
        put(["id": "5d1f7c3e-8a2b-4c6d-9e0f-000000000102", "title": "Restring the old guitar",
             "area": "Interests", "created_day": today, "state": "open",
             "carried_days": 0, "source": "app"], in: "small_tasks")

        if supportsPlannerTasks {
            put(["id": "planner-book", "list": "todo", "title": "Return the library book", "area": "Education",
                 "module": "Module A", "due_day": today, "sort_rank": "i", "version": 1], in: "tasks")
            put(["id": "planner-job", "list": "todo", "title": "Laundry and tidy up", "area": "Free time",
                 "due_day": today, "anchor": "18:30", "sort_rank": "j", "version": 1], in: "tasks")
            put(["id": "planner-milk", "list": "shopping", "title": "Oat milk", "sort_rank": "i",
                 "version": 1], in: "tasks")
            put(["id": "planner-email", "list": "contact", "title": "Email the module lead", "sort_rank": "i",
                 "version": 1], in: "tasks")
        }

        // One chunk picked for tomorrow before the screen placed things at once: opening Plan
        // tomorrow puts it on the day at 10:00.
        put(["id": "5d1f7c3e-8a2b-4c6d-9e0f-000000000201", "day": DayKey.key(today, addingDays: 1),
             "type": "chunk", "ref": "cmoda-03", "at": stamp(), "slot_start": "10:00", "slot_min": 90],
            in: "inbox_picks")

        deadlines = [
            ["key": "module-a-cw1", "title": "Module A coursework 1",
             "due": DayKey.key(today, addingDays: 2), "ticked": false],
            ["key": "module-b-quiz", "title": "Module B quiz",
             "due": DayKey.key(today, addingDays: 9), "ticked": false],
        ]
    }

    /// Adds a plan for the day with fresh block ids. `keepStates` maps a title to the state to carry over.
    private func addPlan(day: String, keepStates: [String: String]) -> [String] {
        let planId = UUID().uuidString.lowercased()
        put(["id": planId, "day": day, "source_file": "fixture", "state": "active",
             "reasons": "", "received_at": stamp()], in: "plans")
        var ids: [String] = []
        for seedBlock in FixtureServer.seedBlocks {
            let id = UUID().uuidString.lowercased()
            let start = DayKey.date(day: day, hour: seedBlock.start.0, minute: seedBlock.start.1) ?? clock()
            let end = DayKey.date(day: day, hour: seedBlock.end.0, minute: seedBlock.end.1) ?? clock()
            var block: [String: Any] = [
                "id": id, "plan_id": planId, "day": day,
                "start_at": ISOTime.string(from: start), "end_at": ISOTime.string(from: end),
                "title": seedBlock.title, "kind": seedBlock.kind, "link_type": seedBlock.linkType,
                "state": keepStates[seedBlock.title] ?? (away ? "planned" : seedBlock.state),
            ]
            if let chunkId = seedBlock.chunkId {
                block["chunk_id"] = chunkId
                block["board"] = "education"
                block["lane"] = "Module A"
            }
            if let link = seedBlock.link { block["link"] = link }
            if let firstStep = seedBlock.firstStep { block["first_step"] = firstStep }
            put(block, in: "blocks")
            ids.append(id)
        }
        return ids
    }

    private func replacePlanLocked(day: String) -> [String] {
        var keep: [String: String] = [:]
        let old = (tables["blocks"] ?? []).filter { ($0["day"] as? String) == day }
        for block in old {
            guard let id = block["id"] as? String else { continue }
            if let title = block["title"] as? String, (block["state"] as? String) == "done" {
                keep[title] = "done"
            } else if let title = block["title"] as? String {
                keep[title] = "planned"
            }
            remove(id: id, from: "blocks")
        }
        for plan in (tables["plans"] ?? []) where (plan["day"] as? String) == day {
            var replaced = plan
            replaced["state"] = "replaced"
            put(replaced, in: "plans")
        }
        return addPlan(day: day, keepStates: keep)
    }
}

/// Routes a session's requests to the fixture server whose host they name.
final class FixtureURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host,
              let server = FixtureServer.server(forHost: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch server.handle(request, body: FixtureURLProtocol.body(of: request)) {
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .response(let status, let body):
            let headers = ["Content-Type": "application/json"]
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                                 headerFields: headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    /// A session hands the body to a URLProtocol as a stream, not as `httpBody`.
    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data
    }
}
