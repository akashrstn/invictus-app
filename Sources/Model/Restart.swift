import Foundation

/// The server's welcome back after a gap (`restart` in the sync answer): sent only after two quiet
/// days or more, and only until he does something. At most three pieces of dated work, soonest first.
struct RestartPayload: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        let chunkId: String
        let title: String
        var dueDay: String?
        var firstStep: String?
        /// Its block on that day, when it is on it already.
        var blockId: String?

        var id: String { chunkId }
        /// What to do first; the card's own name when it has no steps.
        var opens: String { firstStep.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    }

    var items: [Item]
    /// The day it was for, set as it arrives: kept offline, it is never shown on a later day.
    var day: String?

    func cacheData() -> Data? { try? JSONEncoder().encode(self) }

    static func fromCache(_ data: Data?) -> RestartPayload? {
        data.flatMap { try? JSONDecoder().decode(RestartPayload.self, from: $0) }
    }
}
