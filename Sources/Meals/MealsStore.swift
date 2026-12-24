import Foundation
import Observation
import SwiftData

/// The meal plan the night screen and "What should I eat" show: the cached meals object, with
/// the swaps and marks made on this phone laid on top until the server's answer catches up.
/// Owned by AppModel; `perform` is wired to the sync engine's queue, so it works with no signal.
@MainActor
@Observable
final class MealsStore {
    private(set) var payload: MealsPayload
    /// Meal id -> recipe swapped to here and not yet in a server answer.
    private(set) var localSwaps: [String: String] = [:]
    /// Meal id -> state (ate, skipped, planned) set here and not yet in a server answer.
    private(set) var localStates: [String: String] = [:]

    @ObservationIgnored var perform: ((ActionDraft) -> Void)?
    /// When the next meal was last answered, in seconds since the phone started.
    @ObservationIgnored private var answeredAt: TimeInterval?

    init(container: ModelContainer?) {
        let state = container.flatMap { try? SyncState.current(in: $0.mainContext) }
        self.payload = MealsPayload.fromCache(state?.mealsJSON)
    }

    init(payload: MealsPayload) {
        self.payload = payload
    }

    /// A fresh object from a sync. A local change the server now shows is dropped; one it does
    /// not show yet stays (its action is still queued).
    func serverUpdate(_ fresh: MealsPayload) {
        if payload != fresh { payload = fresh }
        // Nothing local to settle (the usual sync): no map is assigned, so no screen redraws.
        if localSwaps.isEmpty && localStates.isEmpty { return }
        let all = fresh.days.flatMap(\.meals)
        let swaps = localSwaps.filter { id, recipe in all.first { $0.id == id }?.recipe != recipe }
        if swaps != localSwaps { localSwaps = swaps }
        let states = localStates.filter { id, state in all.first { $0.id == id }?.state != state }
        if states != localStates { localStates = states }
    }

    /// The server refused a swap or a mark: it comes off, so the meal shows what the server has.
    /// A later one of the same kind still queued for the meal keeps its place.
    func refused(_ draft: ActionDraft, later: [ActionDraft]) {
        guard let id = draft.data["id"] as? String else { return }
        let marks = ["ate", "skip_meal"]
        let sameMeal = later.filter { $0.data["id"] as? String == id }.map(\.type)
        if draft.type == "swap_meal" {
            if !sameMeal.contains("swap_meal") { localSwaps[id] = nil }
        } else if marks.contains(draft.type) {
            if !sameMeal.contains(where: { marks.contains($0) }) { localStates[id] = nil }
        }
    }

    /// A meal with this phone's changes on top.
    func current(_ meal: PlannedMeal) -> PlannedMeal {
        var m = meal
        if let r = localSwaps[meal.id] {
            m.recipe = r
            m.source = "swap"
            // The figures are the new recipe's where the plan shows them, else unknown until the
            // server answers: never the old recipe's (testers, 5 Dec).
            let known = payload.figures(for: r)
            m.proteinG = known?.proteinG
            m.kcal = known?.kcal
            m.costGbp = known?.costGbp
        }
        if let s = localStates[meal.id] { m.state = s }
        return m
    }

    func meals(on day: String) -> [PlannedMeal] { payload.meals(on: day).map(current) }

    /// The next meal to eat: the server's next, unless it was eaten or skipped here, in which case
    /// the next planned meal after it.
    var next: PlannedMeal? {
        let all = payload.days.flatMap(\.meals).map(current)
            .sorted { ($0.day, $0.slotOrder) < ($1.day, $1.slotOrder) }
        guard let server = payload.next else { return nil }
        let mine = current(server)
        if mine.state == "planned" { return mine }
        return all.first { ($0.day, $0.slotOrder) > (server.day, server.slotOrder) && $0.state == "planned" && !$0.isOpen }
    }

    func swap(_ meal: PlannedMeal, to recipe: String) {
        guard recipe != current(meal).recipe else { return }
        localSwaps[meal.id] = recipe
        perform?(ActionDraft(type: "swap_meal", data: ["id": meal.id, "recipe": recipe]))
    }

    /// Ate it (or undo with `done: false`).
    func ate(_ meal: PlannedMeal, done: Bool = true) {
        localStates[meal.id] = done ? "ate" : "planned"
        perform?(ActionDraft(type: "ate", data: ["id": meal.id, "done": done]))
    }

    /// Skipped (or undo with `done: false`).
    func skip(_ meal: PlannedMeal, done: Bool = true) {
        localStates[meal.id] = done ? "skipped" : "planned"
        var data: [String: Any] = ["id": meal.id]
        if !done { data["done"] = false }
        perform?(ActionDraft(type: "skip_meal", data: data))
    }

    /// "Ate it" or "Skip" on the next meal. The one after it takes its place under the finger, so a
    /// second tap within a second is not an answer about that one. Returns whether this one counted.
    @discardableResult
    func answerNext(_ meal: PlannedMeal, eaten: Bool, at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if let last = answeredAt, uptime - last < 1 { return false }
        answeredAt = uptime
        if eaten { ate(meal) } else { skip(meal) }
        return true
    }

    func takeBackAnswer(_ meal: PlannedMeal, eaten: Bool) {
        answeredAt = nil
        if eaten { ate(meal, done: false) } else { skip(meal, done: false) }
    }

    /// "Ate it" from a meal block on the timeline: the planned meal with the block's recipe that
    /// day, if there is one. Returns whether one was marked.
    @discardableResult
    func ateFromBlock(day: String, recipe: String?, title: String?, done: Bool = true) -> Bool {
        guard let meal = payload.meal(day: day, recipe: recipe, title: title) else { return false }
        ate(meal, done: done)
        return true
    }
}
