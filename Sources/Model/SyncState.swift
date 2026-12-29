import Foundation
import SwiftData

/// One row: where the cache stands against the server. The device token is never kept here;
/// it belongs in the Keychain.
@Model
final class SyncState {
    @Attribute(.unique) var id: String
    /// The server's change marker from the last sync; sent back as `since`.
    var marker: Int
    /// The id of the database that marker belongs to; sent back as `db`. Optional for older stores.
    var databaseId: String?
    var lastSyncedAt: Date?
    var serverURL: String?
    var deviceId: String?
    /// True once a sync has advertised the planner task feed. Optional for older stores.
    var plannerTasksEnabled: Bool?
    /// True once the whole `day_settings` list has come (DaySetting). Optional for older stores.
    var dayTimesLoaded: Bool?
    /// The newest time an action carried, by what it was about (ActionQueue), as JSON, so the order holds
    /// across launches. Optional for older stores.
    var actionTimesJSON: Data?
    /// The last `night` object from the server, as JSON (NightPayload's cache form). Optional,
    /// so an older store migrates by itself.
    var nightJSON: Data?
    /// The last `gym` object from the server, as JSON (GymPayload's cache form). Optional too.
    var gymJSON: Data?
    /// The gym session being logged on this phone (LocalGymSession as JSON), kept across launches.
    var gymLocalJSON: Data?
    /// The last `routines` object from the server (RoutinesPayload's cache form, N11). Optional too.
    var routinesJSON: Data?
    /// The last `meals` object from the server (MealsPayload's cache form, N12). Optional too.
    var mealsJSON: Data?
    /// The last `week` object from the server (WeekPayload's cache form, N9). Optional too.
    var weekJSON: Data?
    /// The last `restart` object from the server (RestartPayload's cache form); nil when there is none.
    var restartJSON: Data?
    /// The planner's boards, cards, steps, events and deadlines (PlannerRows); nil while the server
    /// does not send them. Optional for older stores.
    var plannerJSON: Data?
    /// What the server said it can do, with commas between (SyncResponse.can). Optional for older stores.
    var can: String?

    init(marker: Int = 0, lastSyncedAt: Date? = nil, serverURL: String? = nil, deviceId: String? = nil) {
        self.id = SyncState.singleId
        self.marker = marker
        self.lastSyncedAt = lastSyncedAt
        self.serverURL = serverURL
        self.deviceId = deviceId
    }
}

extension SyncState {
    static let singleId = "sync"

    /// The single row, made on first use.
    static func current(in context: ModelContext) throws -> SyncState {
        if let found = try context.fetch(FetchDescriptor<SyncState>()).first { return found }
        let made = SyncState()
        context.insert(made)
        return made
    }
}
