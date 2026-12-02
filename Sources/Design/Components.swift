import SwiftUI

// Hand-written shared pieces built on the generated tokens.

extension Font {
    /// Display type: SF Pro Rounded.
    static func display(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// True while a view is rendered for a snapshot image. ImageRenderer draws only SwiftUI's own
/// views, so screens drop their scroll view (and text fields show their text) when it is set.
private struct SnapshotModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isSnapshot: Bool {
        get { self[SnapshotModeKey.self] }
        set { self[SnapshotModeKey.self] = newValue }
    }
}

/// A screen's scrolling body: a scroll view on the phone, a plain stack in a snapshot.
struct ScreenScroll<Content: View>: View {
    @Environment(\.isSnapshot) private var isSnapshot
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if isSnapshot {
            VStack(spacing: 0) {
                content
                Spacer(minLength: 0)
            }
        } else {
            ScrollView {
                content
            }
        }
    }
}

/// Full pill, 48 high. Primary: ink fill with a paper label, one per screen.
/// Secondary: the same pill with ink at 8%. Dimmed to 40% when disabled.
struct PillButtonStyle: ButtonStyle {
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, primary: primary)
    }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        configuration.label
            .font(.system(size: Tokens.Text.md, weight: .semibold))
            .foregroundStyle(primary ? palette.buttonInk : palette.ink)
            .frame(maxWidth: .infinity, minHeight: Tokens.Size.control)
            .padding(.horizontal, Tokens.Space.s4)
            .background(Capsule().fill(primary ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? Tokens.Alpha.pressed : 1) : Tokens.Alpha.disabled)
    }
}

/// An outlined crimson chip with an alert icon: the warning style. Never a fill.
struct WarningChip: View {
    let text: String

    var body: some View {
        HStack(spacing: Tokens.Space.s1) {
            Image(systemName: "exclamationmark.circle")
            Text(text)
        }
        .font(.system(size: Tokens.Text.sm, weight: .semibold))
        .foregroundStyle(Tokens.warning)
        .padding(.horizontal, Tokens.Space.s2)
        .padding(.vertical, Tokens.Space.s1)
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.chip).stroke(Tokens.warning, lineWidth: 1.5))
    }
}
