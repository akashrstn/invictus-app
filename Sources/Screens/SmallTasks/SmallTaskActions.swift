import Foundation

/// What the person did on the Small tasks screen, as the server's action.
enum SmallTaskIntent: Equatable {
    case add(id: String, title: String, area: String)
    case tick(String)
    case drop(String)

    var draft: ActionDraft {
        switch self {
        case .add(let id, let title, let area): return .addSmallTask(id: id, title: title, area: area)
        case .tick(let id): return .tickSmallTask(id)
        case .drop(let id): return .dropSmallTask(id)
        }
    }
}

/// Turns the screen's taps into queued actions. The queue saves each one and makes the
/// optimistic change at once: a new task appears, a ticked one is done, a dropped one goes.
/// `afterQueue` runs after each one is queued; the app uses it to try sending straight away.
@MainActor
final class SmallTaskActions {
    let queue: ActionQueue
    private let afterQueue: () -> Void

    init(queue: ActionQueue, afterQueue: @escaping () -> Void = {}) {
        self.queue = queue
        self.afterQueue = afterQueue
    }

    /// Queues through the engine's queue, then syncs.
    convenience init(engine: SyncEngine) {
        self.init(queue: engine.queue, afterQueue: {
            Task { @MainActor in
                await engine.syncNow()
            }
        })
    }

    /// Queues the intent's action. False if it could not be saved.
    @discardableResult
    func perform(_ intent: SmallTaskIntent) -> Bool {
        perform(intent.draft)
    }

    @discardableResult
    func perform(_ draft: ActionDraft) -> Bool {
        do {
            try queue.enqueue(draft)
        } catch {
            return false
        }
        afterQueue()
        return true
    }

    /// Adds a task with a new id. Nil (and nothing queued) without a title and an area.
    @discardableResult
    func add(title: String, area: String?) -> String? {
        guard SmallTaskRules.canAdd(title: title, area: area), let area else { return nil }
        let id = UUID().uuidString.lowercased()
        return perform(.add(id: id, title: SmallTaskRules.cleanTitle(title), area: area)) ? id : nil
    }

    func tick(_ id: String) { perform(.tick(id)) }
    func drop(_ id: String) { perform(.drop(id)) }
}
