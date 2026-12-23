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
    @ObservationIgnored var fetch: (() async throws -> GoalsPayload)?
    @ObservationIgnored private let cacheURL: URL?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var inFlight = false
    /// A refresh within this many seconds of the last good one is skipped (each sync asks).
    static let minimumGap: TimeInterval = 60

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

    /// Asks the server for fresh minutes unless the last good answer is under a minute old.
    func refresh(force: Bool = false) async {
        guard let fetch, !inFlight else { return }
        if !force, let at = cached?.fetchedAt, now().timeIntervalSince(at) < GoalsStore.minimumGap, !lastFailed { return }
        inFlight = true
        defer { inFlight = false }
        do {
            let fresh = try await fetch()
            set(Cached(payload: fresh, fetchedAt: now()))
            lastFailed = false
        } catch {
            lastFailed = true
        }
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
