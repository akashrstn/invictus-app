import SwiftData
import SwiftUI

/// N7 task 5: Settings > What captures do by themselves. One row per capture type with three
/// choices (ask first, do and tell me, do quietly). A tap sends set_setting at once; with nothing
/// chosen the row says which default applies.
struct AutonomyView: View {
    var onDone: () -> Void = {}

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    @Query private var settings: [Setting]

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    private func level(_ type: AutonomyType) -> AutonomyLevel? {
        AutonomyType.stored(settings.first { $0.key == type.settingKey }?.value)
    }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Autonomy")
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.autonomy")
                    Spacer()
                    Button("Done", action: onDone)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                        .accessibilityIdentifier("autonomy.done")
                }
                Text("How much each kind of capture does by itself. Summaries are always made; this decides where things are filed.")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(AutonomyType.all) { type in
                    row(type)
                }
            }
            .padding(Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    private func row(_ type: AutonomyType) -> some View {
        let current = level(type)
        return VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(type.title)
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
            Text(type.covers)
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            // Side by side; at the accessibility text sizes one under the other, so "Do and tell
            // me" is not cut to "Do and..." (testers, 5 Dec).
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Tokens.Space.s2)) : AnyLayout(HStackLayout(spacing: Tokens.Space.s2))
            layout {
                ForEach(AutonomyLevel.allCases) { level in
                    choice(type, level, selected: current == level)
                }
            }
            Text(current?.explanation ?? type.defaultLine)
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("autonomy.\(type.type).line")
        }
        .padding(Tokens.Space.s4)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("autonomy.\(type.type)")
    }

    private func choice(_ type: AutonomyType, _ level: AutonomyLevel, selected: Bool) -> some View {
        Button {
            model.engine?.perform(.setSetting(key: type.settingKey, value: level.rawValue))
        } label: {
            Text(level.label)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .foregroundStyle(selected ? palette.buttonInk : palette.ink)
                .padding(.horizontal, Tokens.Space.s2)
                .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
                .background(Capsule().fill(selected ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("autonomy.\(type.type).\(level.rawValue)")
        .accessibilityValue(selected ? "selected" : "not selected")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
