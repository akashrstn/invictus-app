import SwiftUI

/// "What Should I Eat?" from the + sheet (N12): the next planned meal with Ate it and Skip, else
/// the best fits from what the Pantry holds (most protein first). Works offline from the cache.
struct WhatToEatSheet: View {
    let meals: MealsStore
    var onClose: () -> Void = {}

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    /// The Undo lines made here: the app's own are behind this sheet.
    @State private var answers = Set<Int>()
    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    Text("What Should I Eat?")
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.whattoeat")
                    Spacer()
                    Button("Close", action: onClose)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .buttonStyle(TextButtonStyle())
                        .accessibilityIdentifier("whattoeat.close")
                }
                if let next = meals.next, let recipe = next.recipe {
                    VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                        Text(WhatToEatSheet.heading(day: next.day, today: DayKey.key(for: AppClock.now())))
                            .scaledFont(Tokens.Text.sm, weight: .semibold)
                            .foregroundStyle(palette.muted)
                            .accessibilityIdentifier("whattoeat.heading")
                        Text(recipe)
                            .scaledFont(Tokens.Text.lg, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("whattoeat.next")
                        Text(next.line)
                            .scaledFont(Tokens.Text.sm)
                            .monospacedDigit()
                            .foregroundStyle(palette.muted)
                        HStack(spacing: Tokens.Space.s2) {
                            Button("Ate It") { answer(next, recipe: recipe, eaten: true) }
                                .buttonStyle(PillButtonStyle(primary: true))
                                .accessibilityIdentifier("whattoeat.ate")
                            Button("Skip") { answer(next, recipe: recipe, eaten: false) }
                                .buttonStyle(PillButtonStyle(primary: false))
                                .accessibilityIdentifier("whattoeat.skip")
                        }
                    }
                } else {
                    Text("Nothing left in the meal plan for today.")
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("whattoeat.none")
                }
                pantry
            }
            .padding(Tokens.Space.s4)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let toast = model.undo.toasts.first(where: { answers.contains($0.id) }) {
                ToastLine(text: toast.line, id: "whattoeat.toast", actionTitle: toast.canUndo ? "Undo" : nil, action: {
                    Haptics.play(.undo)
                    model.undo.undo(toast.id)
                })
                .id(toast.id)
                .padding(Tokens.Space.s4)
            }
        }
        .background(palette.paper.ignoresSafeArea())
    }

    private func answer(_ meal: PlannedMeal, recipe: String, eaten: Bool) {
        guard meals.answerNext(meal, eaten: eaten) else { return }
        let store = meals
        model.undo.show((eaten ? "Eaten: " : "Skipped: ") + recipe, about: meal.id) {
            store.takeBackAnswer(meal, eaten: eaten)
        }
        if let made = model.undo.toast?.id { answers.insert(made) }
    }

    @ViewBuilder
    private var pantry: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("From What Is in the Pantry")
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
            if meals.payload.fromPantry.isEmpty {
                Text("The Pantry has nothing that makes a whole recipe.")
                    .scaledFont(Tokens.Text.md)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("whattoeat.pantry.none")
            }
            ForEach(meals.payload.fromPantry) { option in
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.recipe)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                    Text(WhatToEatSheet.pantryLine(option))
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("whattoeat.pantry.\(option.recipe)")
            }
        }
    }

    /// "Next from the Meal Plan, Today": the day is named because the night screen's meals are
    /// tomorrow's, and a swap there does not change today's next meal (testers, 5 Dec).
    static func heading(day: String, today: String) -> String {
        if day == today { return "Next from the Meal Plan, Today" }
        if day == DayKey.key(today, addingDays: 1) { return "Next from the Meal Plan, Tomorrow" }
        return "Next from the Meal Plan, \(day)"
    }

    static func pantryLine(_ option: PantryMeal) -> String {
        var parts = ["\(option.servings) Serving\(option.servings == 1 ? "" : "s") in Stock"]
        if let p = option.proteinG { parts.append("\(Int(p.rounded())) g Protein") }
        return parts.joined(separator: " · ")
    }
}
