import Foundation
import Observation

/// The Money tab's figures: the last totals from GET /app/v1/money and when they came, kept on the
/// phone so the tab shows them with no signal. Totals only, like the call itself.
@MainActor
@Observable
final class MoneyStore {
    struct Cached: Codable, Equatable {
        var payload: MoneyPayload
        var fetchedAt: Date
    }

    private(set) var cached: Cached?
    /// The last fetch failed; the cached figures (if any) still show, with their age.
    private(set) var lastFailed = false

    /// Fetches the totals; nil until paired.
    @ObservationIgnored var fetch: (() async throws -> MoneyPayload)? {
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
    /// A refresh within this many seconds of the last good one is skipped (each sync asks).
    static let minimumGap: TimeInterval = 60

    var payload: MoneyPayload? { cached?.payload }
    var fetchedAt: Date? { cached?.fetchedAt }

    init(cacheURL: URL?, now: @escaping () -> Date = { AppClock.now() }) {
        self.cacheURL = cacheURL
        self.now = now
        if let cacheURL, let data = try? Data(contentsOf: cacheURL) {
            cached = try? MoneyStore.decoder.decode(Cached.self, from: data)
        }
    }

    /// Application Support/money.json (totals only, excluded from backup like the rest of the cache).
    static var defaultCacheURL: URL? {
        guard let folder = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true) else { return nil }
        return folder.appendingPathComponent("money.json")
    }

    /// Asks the server for fresh totals unless the last good answer is under a minute old.
    func refresh(force: Bool = false) async {
        guard let fetch, !inFlight else { return }
        if !force, let at = cached?.fetchedAt, now().timeIntervalSince(at) < MoneyStore.minimumGap, !lastFailed { return }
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
            let left = MoneyStore.minimumGap - now().timeIntervalSince(at)
            if left > 0 { try? await Task.sleep(for: .seconds(min(left, MoneyStore.minimumGap))) }
        }
        guard startedOn == connection, !Task.isCancelled else { return }
        await refresh(force: true)
    }

    /// Puts figures in place directly (snapshots and tests).
    func set(_ value: Cached?) {
        cached = value
        guard let cacheURL else { return }
        if let value, let data = try? MoneyStore.encoder.encode(value) {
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
