import Foundation

/// The `meals` object the server sends on every sync (N12): the meal plan from today for eight
/// days, the recipes he can swap to per slot, the next meal, and what the Pantry can make now.
/// Cached whole, so the night screen's meals and "What should I eat" work with no signal. Every
/// part decodes leniently: an unreadable meal is left out, never the whole object.
struct MealsPayload: Codable, Equatable {
    var week: String
    var days: [MealDay]
    var proteinTarget: Double?
    var budgetGbp: Double?
    var relaxed: [String]
    var stuck: [MealStuck]
    var options: MealOptions
    var next: PlannedMeal?
    var fromPantry: [PantryMeal]

    static let empty = MealsPayload(week: "", days: [], proteinTarget: nil, budgetGbp: nil, relaxed: [], stuck: [],
                                    options: .empty, next: nil, fromPantry: [])

    init(week: String, days: [MealDay], proteinTarget: Double?, budgetGbp: Double?, relaxed: [String],
         stuck: [MealStuck], options: MealOptions, next: PlannedMeal?, fromPantry: [PantryMeal]) {
        self.week = week
        self.days = days
        self.proteinTarget = proteinTarget
        self.budgetGbp = budgetGbp
        self.relaxed = relaxed
        self.stuck = stuck
        self.options = options
        self.next = next
        self.fromPantry = fromPantry
    }

    enum CodingKeys: String, CodingKey { case week, days, proteinTarget, budgetGbp, relaxed, stuck, options, next, fromPantry }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = (try? c.decodeIfPresent(String.self, forKey: .week)) ?? ""
        days = RoutinesPayload.list(c, .days)
        proteinTarget = try? c.decodeIfPresent(Double.self, forKey: .proteinTarget)
        budgetGbp = try? c.decodeIfPresent(Double.self, forKey: .budgetGbp)
        relaxed = (try? c.decodeIfPresent([String].self, forKey: .relaxed)) ?? []
        stuck = RoutinesPayload.list(c, .stuck)
        options = (try? c.decodeIfPresent(MealOptions.self, forKey: .options)) ?? .empty
        next = try? c.decodeIfPresent(PlannedMeal.self, forKey: .next)
        fromPantry = RoutinesPayload.list(c, .fromPantry)
    }

    /// The day's meals in slot order (breakfast, lunch, dinner).
    func meals(on day: String) -> [PlannedMeal] {
        (days.first { $0.day == day }?.meals ?? []).sorted { $0.slotOrder < $1.slotOrder }
    }

    /// The planned meal a timeline block is for: same day, its recipe the block's link (or title).
    func meal(day: String, recipe: String?, title: String? = nil) -> PlannedMeal? {
        let wanted = [recipe, title].compactMap { $0?.lowercased() }
        let todays = meals(on: day)
        for key in wanted {
            if let found = todays.first(where: { $0.recipe?.lowercased() == key }) { return found }
        }
        return nil
    }

    /// A recipe's protein, energy and cost as the plan already shows them for some meal (the
    /// server sends them per planned meal), or its protein from the Pantry list. Nil: not known here.
    func figures(for recipe: String) -> (proteinG: Double?, kcal: Double?, costGbp: Double?)? {
        let key = recipe.lowercased()
        let planned = days.flatMap(\.meals) + (next.map { [$0] } ?? [])
        if let same = planned.first(where: { $0.recipe?.lowercased() == key && $0.proteinG != nil }) {
            return (same.proteinG, same.kcal, same.costGbp)
        }
        if let stocked = fromPantry.first(where: { $0.recipe.lowercased() == key }), let protein = stocked.proteinG {
            return (protein, nil, nil)
        }
        return nil
    }

    // MARK: Cache

    func cacheData() -> Data? {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try? encoder.encode(self)
    }

    static func fromCache(_ data: Data?) -> MealsPayload {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let data, let payload = try? decoder.decode(MealsPayload.self, from: data) else { return .empty }
        return payload
    }
}

struct MealDay: Codable, Equatable {
    var day: String
    var meals: [PlannedMeal]

    enum CodingKeys: String, CodingKey { case day, meals }

    init(day: String, meals: [PlannedMeal]) {
        self.day = day
        self.meals = meals
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        meals = RoutinesPayload.list(c, .meals)
    }
}

/// One planned meal. `source` is cook, leftover, swap or none (no recipe fits: an open slot).
/// `state` is planned, ate or skipped.
struct PlannedMeal: Codable, Equatable, Identifiable {
    var id: String
    var day: String
    var slot: String
    var at: String?
    var recipe: String?
    var source: String
    var proteinG: Double?
    var kcal: Double?
    var costGbp: Double?
    var state: String

    static let slots = ["breakfast", "lunch", "dinner"]
    var slotOrder: Int { PlannedMeal.slots.firstIndex(of: slot) ?? 3 }
    var slotTitle: String { slot.prefix(1).uppercased() + slot.dropFirst() }
    var isOpen: Bool { recipe == nil }
    var isLeftover: Bool { source == "leftover" }

    /// "Dinner 18:30 · 47 g protein", with "leftover" when it is one.
    var line: String {
        var parts = [slotTitle + (at.map { " \($0)" } ?? "")]
        if let p = proteinG { parts.append("\(Int(p.rounded())) g protein") }
        if isLeftover { parts.append("leftover") }
        return parts.joined(separator: " · ")
    }
}

struct MealOptions: Codable, Equatable {
    var breakfast: [String]
    var lunch: [String]
    var dinner: [String]

    static let empty = MealOptions(breakfast: [], lunch: [], dinner: [])

    init(breakfast: [String], lunch: [String], dinner: [String]) {
        self.breakfast = breakfast
        self.lunch = lunch
        self.dinner = dinner
    }

    enum CodingKeys: String, CodingKey { case breakfast, lunch, dinner }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        breakfast = (try? c.decodeIfPresent([String].self, forKey: .breakfast)) ?? []
        lunch = (try? c.decodeIfPresent([String].self, forKey: .lunch)) ?? []
        dinner = (try? c.decodeIfPresent([String].self, forKey: .dinner)) ?? []
    }

    /// Recipes for a slot first, then every other recipe once (he may eat a dinner at lunch).
    func choices(for slot: String) -> [String] {
        let own: [String]
        switch slot {
        case "breakfast": own = breakfast
        case "lunch": own = lunch
        default: own = dinner
        }
        let rest = (breakfast + lunch + dinner).filter { !own.contains($0) }
        var seen = Set<String>()
        return (own + rest).filter { seen.insert($0).inserted }
    }
}

struct MealStuck: Codable, Equatable {
    var recipe: String
    var reason: String
}

struct PantryMeal: Codable, Equatable, Identifiable {
    var recipe: String
    var servings: Int
    var proteinG: Double?
    var id: String { recipe }
}
