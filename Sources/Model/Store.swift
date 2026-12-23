import Foundation
import SwiftData

/// Every model in the local cache, and the containers built from them.
enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        Block.self, Deadline.self, SmallTask.self, PlannerTask.self, Pick.self, Setting.self,
        QueuedAction.self, SyncState.self, LockCache.self, DaySetting.self,
    ]

    /// The app's container: on disk in the default place, or in memory (tests, previews).
    static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        let schema = Schema(models)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory,
                                               cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// A container on a given store file. Opening the same file again finds what was saved.
    static func makeContainer(url: URL) throws -> ModelContainer {
        let schema = Schema(models)
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}

/// The factory the app and the tests call.
func makeContainer(inMemory: Bool) throws -> ModelContainer {
    try AppSchema.makeContainer(inMemory: inMemory)
}
