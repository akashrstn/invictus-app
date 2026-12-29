import Foundation
import Observation

/// The planner's rows for the Calendar, Deadlines and Boards pages: what the server last sent, with his
/// changes that are still waiting laid over it, so a change shows at once and without a signal. The action
/// queue owns it: it knows what waits, and it needs the version the phone last saw of a row when it sends.
@MainActor
@Observable
final class PlannerStore {
    /// The rows as he sees them.
    private(set) var rows: PlannerRows
    /// The server sends these tables, so the pages can be offered. False on an older server.
    private(set) var isLoaded: Bool
    /// As the server has them.
    @ObservationIgnored private(set) var server: PlannerRows

    init(cached: Data?, waiting: [QueuedAction]) {
        let saved = cached.flatMap { try? JSONDecoder().decode(PlannerRows.self, from: $0) }
        server = saved ?? PlannerRows()
        rows = server
        isLoaded = saved != nil
        show(waiting)
    }

    /// Lays the waiting changes over the server's rows, oldest first.
    func show(_ waiting: [QueuedAction]) {
        var next = server
        for action in waiting {
            let data = action.dataObject
            if PlannerRows.covers(type: action.type, data: data) { next.apply(type: action.type, data: data, at: action.atISO) }
        }
        if next != rows { rows = next }
    }

    /// The server's rows are these now; nil when it does not send them any more.
    func take(_ fresh: PlannerRows?, waiting: [QueuedAction]) {
        server = fresh ?? PlannerRows()
        if isLoaded != (fresh != nil) { isLoaded = fresh != nil }
        show(waiting)
    }

    static func cacheData(_ rows: PlannerRows) -> Data? { try? JSONEncoder().encode(rows) }
}
