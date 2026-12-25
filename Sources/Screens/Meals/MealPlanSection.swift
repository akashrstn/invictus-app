import SwiftUI

/// The night screen's meals (N12): the next day's meals from the week's meal plan, each with a
/// Swap menu of his recipes. A leftover is marked; an open slot (no recipe fits) says so. The
/// plan reaches plan-day through the inbox note, so nothing here needs picking.
struct MealPlanSection: View {
    let day: String
    let meals: MealsStore

    @Environment(\.colorScheme) private var scheme
    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        let todays = meals.meals(on: day)
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            ForEach(todays) { meal in row(meal) }
            if let note = MealPlanSection.footnote(meals.payload, day: day, meals: todays) {
                Text(note)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("night.meals.note")
            }
        }
    }

    private func row(_ meal: PlannedMeal) -> some View {
        HStack(alignment: .center, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.recipe ?? "Open: No \(meal.slot.titled) Recipe Yet")
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(meal.isOpen ? palette.muted : palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("night.mealplan.\(meal.slot)")
                Text(meal.line)
                    .scaledFont(Tokens.Text.sm)
                    .monospacedDigit()
                    .foregroundStyle(palette.muted)
            }
            Spacer(minLength: 0)
            let choices = meals.payload.options.choices(for: meal.slot).filter { $0 != meal.recipe }
            if !choices.isEmpty {
                Menu {
                    ForEach(choices, id: \.self) { recipe in
                        Button(recipe) { meals.swap(meal, to: recipe) }
                    }
                } label: {
                    Text(meal.isOpen ? "Choose" : "Swap")
                        .accessibilityLabel("\(meal.isOpen ? "Choose" : "Swap") \(meal.slot)")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .padding(.horizontal, Tokens.Space.s3)
                        .frame(minHeight: Tokens.Size.target)
                        .overlay(Capsule().stroke(palette.ink, lineWidth: 1.5))
                }
                .accessibilityIdentifier("night.mealplan.\(meal.slot).swap")
                .accessibilityLabel("\(meal.isOpen ? "Choose" : "Swap") \(meal.slot)")
            }
        }
        .padding(.vertical, Tokens.Space.s1)
        .accessibilityElement(children: .contain)
    }

    /// "About 94 g protein of 127 g." and the first rule the planner had to relax, if any.
    /// `meals` is the day's meals as shown (with this phone's swaps on top); nil reads the payload's.
    static func footnote(_ payload: MealsPayload, day: String, meals: [PlannedMeal]? = nil) -> String? {
        let todays = (meals ?? payload.meals(on: day)).filter { $0.state != "skipped" }
        guard !todays.isEmpty else { return nil }
        var parts: [String] = []
        let protein = todays.compactMap(\.proteinG).reduce(0, +)
        if let target = payload.proteinTarget {
            // A meal swapped to a recipe whose protein is not known yet is left out and said so.
            let unknown = todays.contains { !$0.isOpen && $0.proteinG == nil }
            parts.append("About \(Int(protein.rounded())) g protein of \(Int(target.rounded())) g\(unknown ? ", not counting the swap yet" : "").") // in a sentence
        }
        if let first = payload.relaxed.first { parts.append(first) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
