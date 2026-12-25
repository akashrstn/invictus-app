import Foundation

/// What the person did to a block, as the server's action.
enum BlockIntent: Equatable {
    case done(String)
    case notDone(String)
    case notNeeded(String)
    case start(String)
    case replanFromNow(day: String)

    var draft: ActionDraft {
        switch self {
        case .done(let id): return .tickBlock(id)
        case .notDone(let id): return .untickBlock(id)
        case .notNeeded(let id): return .notNeededBlock(id)
        case .start(let id): return .startBlock(id)
        case .replanFromNow(let day): return .replanFromNow(day: day)
        }
    }
}

extension Block {
    /// Done is offered: always, but for a fixed block (a shift, a lecture) only once it has begun.
    func canBeDone(at now: Date) -> Bool {
        guard kind == "fixed", let start else { return true }
        return start <= now
    }
}

/// Turns taps on a block into queued actions. The queue saves each one and makes the
/// optimistic change at once (done, not needed, started); a replan changes nothing on the phone
/// until the server has moved the unstarted blocks and the next sync brings them.
/// `afterQueue` runs after each one is queued; the app uses it to try sending straight away.
@MainActor
final class BlockActions {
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
    func perform(_ intent: BlockIntent) -> Bool {
        do {
            try queue.enqueue(intent.draft)
        } catch {
            return false
        }
        afterQueue()
        return true
    }

    /// Queues any other action (the focus timer's start, extend and stop) the same way.
    @discardableResult
    func perform(draft: ActionDraft) -> Bool {
        do {
            try queue.enqueue(draft)
        } catch {
            return false
        }
        afterQueue()
        return true
    }

    func done(_ id: String) { perform(.done(id)) }
    func notDone(_ id: String) { perform(.notDone(id)) }
    func notNeeded(_ id: String) { perform(.notNeeded(id)) }
    func start(_ id: String) { perform(.start(id)) }
    func replanFromNow(day: String) { perform(.replanFromNow(day: day)) }

    /// The tick: done when it is not, back to planned when it is.
    func toggleDone(_ block: Block) {
        if block.state == Block.stateDone {
            notDone(block.id)
        } else {
            done(block.id)
        }
    }
}
