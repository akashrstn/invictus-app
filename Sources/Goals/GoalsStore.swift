import Foundation
import Observation

/// The goals on the You page: the last answer from GET /app/v1/goals and when it came, kept on the
/// phone so the page shows it with no signal.
@MainActor
@Observable
final class GoalsStore {
    struct Cached: Codable, Equatable {
        var payload: GoalsPayload
        var fetchedAt: Date
    }

    private(set) var cached: Cached?
    /// The last fetch failed; the cached figures (if any) still show, with their age.
    private(set) var lastFailed = false

    /// Fetches the goals; nil until paired.
    @ObservationIgnored var fetch: (() async throws -> GoalsPayload)? {
        didSet {
            // A request can finish after unpairing, even after the next pairing.
            // Let the new connection refresh without waiting for the previous one.
            connection &+= 1
            inFlight = false
            if fetch == nil { lastFailed = false }
        }
    }
    @ObservationIgnored private var connection: UInt64 = 0
    @ObservationIgnored private let cacheURL: URL?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var inFlight = false
    /// A refresh within this many seconds of the last good one waits (each sync asks). Short, so a
    /// block ticked on Today has moved its goal by the time he looks.
    static let minimumGap: TimeInterval = 10

    var payload: GoalsPayload? { cached?.payload }
    var fetchedAt: Date? { cached?.fetchedAt }

    init(cacheURL: URL?, now: @escaping () -> Date = { AppClock.now() }) {
        self.cacheURL = cacheURL
        self.now = now
        if let cacheURL, let data = try? Data(contentsOf: cacheURL) {
            cached = try? GoalsStore.decoder.decode(Cached.self, from: data)
        }
    }

    /// Application Support/goals.json (excluded from backup like the rest of the cache).
    static var defaultCacheURL: URL? {
        guard let folder = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true) else { return nil }
        return folder.appendingPathComponent("goals.json")
    }

    /// Asks the server for fresh minutes unless the last good answer is a few seconds old.
    func refresh(force: Bool = false) async {
        guard let fetch, !inFlight else { return }
        if !force, let at = cached?.fetchedAt, now().timeIntervalSince(at) < GoalsStore.minimumGap, !lastFailed { return }
        let startedOn = connection
        inFlight = true
        defer { if startedOn == connection { inFlight = false } }
        do {
            // Its own task: the screen's task starts again after every sync, and cancelling the
            // request with it would count as a failed fetch.
            let fresh = try await Task { try await fetch() }.value
            guard startedOn == connection else { return }
            set(Cached(payload: fresh, fetchedAt: now()))
            lastFailed = false
        } catch {
            guard startedOn == connection else { return }
            lastFailed = true
        }
    }

    /// Refreshes now, or once the last answer is old enough, so the change behind the latest sync
    /// is never left out. Cancelled when the next sync asks again.
    func refreshWhenDue() async {
        let startedOn = connection
        while inFlight, startedOn == connection, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard startedOn == connection, !Task.isCancelled else { return }
        if let at = cached?.fetchedAt, !lastFailed {
            let left = GoalsStore.minimumGap - now().timeIntervalSince(at)
            if left > 0 { try? await Task.sleep(for: .seconds(min(left, GoalsStore.minimumGap))) }
        }
        guard startedOn == connection, !Task.isCancelled else { return }
        await refresh(force: true)
    }

    /// Puts figures in place directly (snapshots and tests).
    func set(_ value: Cached?) {
        cached = value
        guard let cacheURL else { return }
        if let value, let data = try? GoalsStore.encoder.encode(value) {
            try? data.write(to: cacheURL, options: [.atomic, .completeFileProtection])
        } else if value == nil {
            try? FileManager.default.removeItem(at: cacheURL)
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
