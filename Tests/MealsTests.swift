import XCTest
@testable import Invictus

// Night 12: the `meals` object (decoded leniently, cached), the store's swaps and marks laid over
// the server's until it agrees, the next meal after a local Ate it, and a block finding its meal.
@MainActor
final class MealsTests: XCTestCase {
    private let serverJSON = """
    {"week": "2027-01-11",
     "days": [
       {"day": "2027-01-12", "meals": [
         {"id": "2027-01-12|dinner", "day": "2027-01-12", "slot": "dinner", "at": "18:30", "recipe": "Bean chilli",
          "source": "cook", "protein_g": 40, "kcal": 600, "cost_gbp": 1.6, "cost_partial": false, "state": "planned"},
         {"id": "2027-01-12|breakfast", "day": "2027-01-12", "slot": "breakfast", "at": "08:30", "recipe": "Oat pot",
          "source": "cook", "protein_g": 30, "kcal": 400, "cost_gbp": 0.8, "cost_partial": false, "state": "ate"},
         {"id": "2027-01-12|lunch", "day": "2027-01-12", "slot": "lunch", "at": "12:30", "recipe": null,
          "source": "none", "protein_g": null, "kcal": null, "cost_gbp": null, "cost_partial": false, "state": "planned"},
         {"slot": "broken"}
       ]},
       {"day": "2027-01-13", "meals": [
         {"id": "2027-01-13|lunch", "day": "2027-01-13", "slot": "lunch", "at": "12:30", "recipe": "Bean chilli",
          "source": "leftover", "protein_g": 40, "state": "planned"}
       ]}
     ],
     "protein_target": 120, "budget_gbp": null,
     "relaxed": ["Breakfast repeats a recipe within 3 days on 6 days: only 1 breakfast recipe to choose from."],
     "stuck": [{"recipe": "Sausages", "reason": "no protein_g yet"}],
     "options": {"breakfast": ["Oat pot"], "lunch": [], "dinner": ["Bean chilli", "Fish pie"]},
     "next": {"id": "2027-01-12|dinner", "day": "2027-01-12", "slot": "dinner", "at": "18:30", "recipe": "Bean chilli",
              "source": "cook", "protein_g": 40, "state": "planned"},
     "from_pantry": [{"recipe": "Oat pot", "servings": 3, "protein_g": 30}]}
    """

    private func decode() throws -> MealsPayload {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(MealsPayload.self, from: Data(serverJSON.utf8))
    }

    func testDecodesLenientlyAndSurvivesTheCache() throws {
        let payload = try decode()
        XCTAssertEqual(payload.meals(on: "2027-01-12").map(\.slot), ["breakfast", "lunch", "dinner"], "slot order, the broken meal left out")
        XCTAssertEqual(payload.proteinTarget, 120)
        XCTAssertNil(payload.budgetGbp)
        XCTAssertEqual(payload.stuck, [MealStuck(recipe: "Sausages", reason: "no protein_g yet")])
        XCTAssertEqual(payload.fromPantry.first?.servings, 3)
        XCTAssertTrue(payload.meals(on: "2027-01-12")[1].isOpen)
        XCTAssertEqual(payload.meals(on: "2027-01-13")[0].line, "Lunch 12:30 · 40 g protein · leftover")
        XCTAssertEqual(MealsPayload.fromCache(payload.cacheData()), payload)
        XCTAssertEqual(MealsPayload.fromCache(nil), .empty)
    }

    func testSwapChoicesPutTheSlotsOwnRecipesFirst() throws {
        let options = try decode().options
        XCTAssertEqual(options.choices(for: "dinner"), ["Bean chilli", "Fish pie", "Oat pot"])
        XCTAssertEqual(options.choices(for: "lunch"), ["Oat pot", "Bean chilli", "Fish pie"])
    }

    func testASwapAndAnAteShowAtOnceAreQueuedAndGiveWayOnceTheServerAgrees() throws {
        let payload = try decode()
        let store = MealsStore(payload: payload)
        var sent: [ActionDraft] = []
        store.perform = { sent.append($0) }
        let dinner = payload.meals(on: "2027-01-12")[2]
        store.swap(dinner, to: "Fish pie")
        XCTAssertEqual(store.meals(on: "2027-01-12")[2].recipe, "Fish pie")
        XCTAssertEqual(sent.last?.type, "swap_meal")
        XCTAssertEqual(sent.last?.data["recipe"] as? String, "Fish pie")
        store.swap(dinner, to: "Fish pie")
        XCTAssertEqual(sent.count, 1, "the same recipe again sends nothing")

        store.ate(store.meals(on: "2027-01-12")[2])
        XCTAssertEqual(store.meals(on: "2027-01-12")[2].state, "ate")
        XCTAssertEqual(sent.last?.type, "ate")
        // Dinner eaten here: the next meal is tomorrow's leftover lunch, not the dinner.
        XCTAssertEqual(store.next?.id, "2027-01-13|lunch")

        // The server catches up with the swap but not yet the ate: the ate stays on top.
        var fresh = payload
        fresh.days[0].meals = fresh.days[0].meals.map { m in
            var m = m
            if m.id == dinner.id { m.recipe = "Fish pie"; m.source = "swap" }
            return m
        }
        store.serverUpdate(fresh)
        XCTAssertTrue(store.localSwaps.isEmpty)
        XCTAssertEqual(store.localStates[dinner.id], "ate")
        XCTAssertEqual(store.meals(on: "2027-01-12")[2].state, "ate")
    }

    func testARefusedSwapOrMarkShowsTheServersMealAgain() throws {
        let payload = try decode()
        let store = MealsStore(payload: payload)
        var sent: [ActionDraft] = []
        store.perform = { sent.append($0) }
        let dinner = payload.meals(on: "2027-01-12")[2]
        store.swap(dinner, to: "Fish pie")
        store.ate(dinner)
        store.refused(sent[0], later: [sent[1]])
        XCTAssertEqual(store.meals(on: "2027-01-12")[2].recipe, dinner.recipe)
        XCTAssertEqual(store.meals(on: "2027-01-12")[2].state, "ate", "the mark is another action")
        store.refused(sent[1], later: [])
        XCTAssertEqual(store.meals(on: "2027-01-12")[2].state, dinner.state)

        // Ate it, then skipped: the refusal of the first leaves the second.
        store.ate(dinner)
        store.skip(dinner)
        store.refused(sent[2], later: [sent[3]])
        XCTAssertEqual(store.meals(on: "2027-01-12")[2].state, "skipped")
        store.refused(sent[3], later: [])
        XCTAssertTrue(store.localStates.isEmpty)
    }

    /// The next meal takes the answered one's place under the finger.
    func testASecondTapDoesNotAnswerForTheNextMeal() throws {
        let store = MealsStore(payload: try decode())
        var sent: [ActionDraft] = []
        store.perform = { sent.append($0) }
        let dinner = try XCTUnwrap(store.next)
        XCTAssertTrue(store.answerNext(dinner, eaten: true, at: 100))
        let lunch = try XCTUnwrap(store.next)
        XCTAssertNotEqual(lunch.id, dinner.id)
        XCTAssertFalse(store.answerNext(lunch, eaten: true, at: 100.4))
        XCTAssertFalse(store.answerNext(lunch, eaten: false, at: 100.9))
        XCTAssertEqual(store.next?.id, lunch.id)
        XCTAssertEqual(sent.count, 1)
        XCTAssertTrue(store.answerNext(lunch, eaten: false, at: 101.5))
        XCTAssertNil(sent[1].data["done"], "only an undo says so")
        XCTAssertNil(store.next)
    }

    func testAnAnswerCanBeTakenBack() throws {
        for eaten in [true, false] {
            let store = MealsStore(payload: try decode())
            var sent: [ActionDraft] = []
            store.perform = { sent.append($0) }
            let dinner = try XCTUnwrap(store.next)
            store.answerNext(dinner, eaten: eaten, at: 100)
            store.takeBackAnswer(dinner, eaten: eaten)
            XCTAssertEqual(store.next?.id, dinner.id)
            XCTAssertEqual(sent.map(\.type), eaten ? ["ate", "ate"] : ["skip_meal", "skip_meal"])
            XCTAssertEqual(sent.last?.data["done"] as? Bool, false)
            XCTAssertTrue(store.answerNext(dinner, eaten: eaten, at: 100.5), "and answered again at once")
        }
    }

    func testAMealBlockFindsItsMealByRecipe() throws {
        let store = MealsStore(payload: try decode())
        var sent: [ActionDraft] = []
        store.perform = { sent.append($0) }
        XCTAssertTrue(store.ateFromBlock(day: "2027-01-12", recipe: "bean chilli", title: "Dinner"))
        XCTAssertEqual(sent.last?.data["id"] as? String, "2027-01-12|dinner")
        XCTAssertFalse(store.ateFromBlock(day: "2027-01-12", recipe: "Toast", title: "Toast"))
        XCTAssertEqual(sent.count, 1)
    }

    func testNightFootnoteCountsProteinAndNamesTheFirstRelaxedRule() throws {
        let line = MealPlanSection.footnote(try decode(), day: "2027-01-12")
        XCTAssertEqual(line, "About 70 g protein of 120 g. Breakfast repeats a recipe within 3 days on 6 days: only 1 breakfast recipe to choose from.")
        XCTAssertNil(MealPlanSection.footnote(.empty, day: "2027-01-12"))
    }

    // MARK: - Testers, 5 Dec: protein did not follow a swap

    func testASwapShowsTheNewRecipesProteinAtOnce() throws {
        let payload = try decode()
        let store = MealsStore(payload: payload)
        let breakfast = payload.meals(on: "2027-01-12")[0]
        XCTAssertEqual(breakfast.proteinG, 30)
        // Bean chilli is 40 g wherever the plan has it.
        store.swap(breakfast, to: "Bean chilli")
        XCTAssertEqual(store.meals(on: "2027-01-12")[0].proteinG, 40)
        XCTAssertEqual(store.meals(on: "2027-01-12")[0].line, "Breakfast 08:30 · 40 g protein")
        // Fish pie is nowhere in the plan, so its protein is not known yet: no figure, never the old one.
        store.swap(breakfast, to: "Fish pie")
        XCTAssertNil(store.meals(on: "2027-01-12")[0].proteinG)
        XCTAssertEqual(store.meals(on: "2027-01-12")[0].line, "Breakfast 08:30")
    }

    func testTheFixtureServerAnswersASwapWithTheNewProtein() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let container = try makeContainer(inMemory: true)
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: container, api: api)
        let store = MealsStore(container: container)
        engine.onMeals = { store.serverUpdate($0) }
        store.perform = { draft in _ = try? engine.queue.enqueue(draft) }
        await engine.syncNow()
        let tomorrow = DayKey.key(server.todayKey, addingDays: 1)
        let dinner = try XCTUnwrap(store.meals(on: tomorrow).last)
        XCTAssertEqual(dinner.recipe, "Rice and beans")
        XCTAssertEqual(MealPlanSection.footnote(store.payload, day: tomorrow)?.hasPrefix("About 50 g protein of 120 g."), true)

        store.swap(dinner, to: "Porridge")
        await engine.syncNow(force: true)
        XCTAssertTrue(store.localSwaps.isEmpty, "the server has answered")
        let after = try XCTUnwrap(store.meals(on: tomorrow).last)
        XCTAssertEqual(after.recipe, "Porridge")
        XCTAssertEqual(after.proteinG, 12)
        XCTAssertEqual(MealPlanSection.footnote(store.payload, day: tomorrow)?.hasPrefix("About 44 g protein of 120 g."), true)
    }

    func testWhatToEatSaysWhichDayTheNextMealIsOn() {
        XCTAssertEqual(WhatToEatSheet.heading(day: "2027-01-12", today: "2027-01-12"), "Next from the meal plan, today")
        XCTAssertEqual(WhatToEatSheet.heading(day: "2027-01-13", today: "2027-01-12"), "Next from the meal plan, tomorrow")
    }

    func testTheFootnoteFollowsASwapMadeOnThisPhone() throws {
        let payload = try decode()
        let store = MealsStore(payload: payload)
        store.swap(payload.meals(on: "2027-01-12")[0], to: "Bean chilli")
        let line = MealPlanSection.footnote(payload, day: "2027-01-12", meals: store.meals(on: "2027-01-12"))
        XCTAssertEqual(line?.hasPrefix("About 80 g protein of 120 g."), true, line ?? "nil")
    }
}
