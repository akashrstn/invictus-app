import SwiftUI

/// "What should I eat" from the + sheet (N12): the next planned meal with Ate it and Skip, else
/// the best fits from what the Pantry holds (most protein first). Works offline from the cache.
struct WhatToEatSheet: View {
    let meals: MealsStore
    var onClose: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    Text("What should I eat")
                        .scaledDisplay(Tokens.Text.xl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.whattoeat")
                    Spacer()
                    Button("Close", action: onClose)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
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
                            Button("Ate it") { meals.ate(next) }
                                .buttonStyle(PillButtonStyle(primary: true))
                                .accessibilityIdentifier("whattoeat.ate")
                            Button("Skip") { meals.skip(next) }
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
        .background(palette.paper.ignoresSafeArea())
    }

    @ViewBuilder
    private var pantry: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text("From what is in the Pantry")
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

    /// "Next from the meal plan, today": the day is named because the night screen's meals are
    /// tomorrow's, and a swap there does not change today's next meal (testers, 5 Dec).
    static func heading(day: String, today: String) -> String {
        if day == today { return "Next from the meal plan, today" }
        if day == DayKey.key(today, addingDays: 1) { return "Next from the meal plan, tomorrow" }
        return "Next from the meal plan, \(day)"
    }

    static func pantryLine(_ option: PantryMeal) -> String {
        var parts = ["\(option.servings) serving\(option.servings == 1 ? "" : "s") in stock"]
        if let p = option.proteinG { parts.append("\(Int(p.rounded())) g protein") }
        return parts.joined(separator: " · ")
    }
}
