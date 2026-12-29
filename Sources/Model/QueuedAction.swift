import Foundation
import SwiftData

/// An action made on the phone and not yet confirmed by the server. It is saved the moment it is
/// made, so it survives a relaunch, and it carries what is needed to undo its optimistic change
/// if the server answers `dropped`.
@Model
final class QueuedAction {
    /// A UUID made on the phone; the server uses it to spot a duplicate.
    @Attribute(.unique) var id: String
    var type: String
    /// ISO 8601 with a zone: when the action was made.
    var atISO: String
    /// The action's `data` object as JSON.
    var dataJSON: Data
    var createdAt: Date
    /// Position in the queue; the oldest is sent first.
    var order: Int
    var attempts: Int
    /// Not sent before this moment (backoff). Nil means due now.
    var nextTryAt: Date?
    /// How many times the server answered `error` to it (a failed request does not count). Optional
    /// for older stores.
    var errorAnswers: Int?

    // Undo info for the optimistic change.
    /// The kind of cached row this action changes.
    var targetKind: String
    var targetId: String?
    /// The title shown in the notice when the action is dropped.
    var targetTitle: String?
    /// What the changed field held before; nil when the row did not exist.
    var previousValue: String?
    /// What the optimistic change set the field to.
    var optimisticValue: String?
    /// True when the optimistic change made the row: undoing deletes it.
    var createdTarget: Bool

    init(id: String, type: String, atISO: String, dataJSON: Data, createdAt: Date, order: Int,
         attempts: Int = 0, nextTryAt: Date? = nil, targetKind: String = "none", targetId: String? = nil,
         targetTitle: String? = nil, previousValue: String? = nil, optimisticValue: String? = nil,
         createdTarget: Bool = false) {
        self.id = id
        self.type = type
        self.atISO = atISO
        self.dataJSON = dataJSON
        self.createdAt = createdAt
        self.order = order
        self.attempts = attempts
        self.nextTryAt = nextTryAt
        self.targetKind = targetKind
        self.targetId = targetId
        self.targetTitle = targetTitle
        self.previousValue = previousValue
        self.optimisticValue = optimisticValue
        self.createdTarget = createdTarget
    }
}

extension QueuedAction {
    static let targetBlock = "block"
    /// A block's times (move_block): `previousValue` is "start|end".
    static let targetBlockTime = "block_time"
    /// A block made on the phone (place_task, place_chunks).
    static let targetNewBlock = "new_block"
    static let targetSmallTask = "small_task"
    static let targetPlannerTask = "planner_task"
    static let targetDeadline = "deadline"
    static let targetSetting = "setting"
    static let targetPick = "pick"
    /// A per-block replan: `targetId` is the day; the moves are in the data.
    static let targetReplan = "replan"
    /// The wake and sleep times of a day (set_day_times): `targetId` is the day, `previousValue`
    /// "wake|sleep" with nothing for the usual time.
    static let targetDayTimes = "day_times"
    /// A to-do's name, area or due day (edit_task): `previousValue` holds the fields as they were, as JSON.
    static let targetTaskEdit = "task_edit"
    /// A change to an event, a deadline, a card or a step: shown by PlannerStore, not by a cached row.
    static let targetPlanner = "planner"
    static let targetNone = "none"

    /// The `data` object, decoded. Empty when it cannot be read.
    var dataObject: [String: Any] {
        (try? JSONSerialization.jsonObject(with: dataJSON)) as? [String: Any] ?? [:]
    }
}
