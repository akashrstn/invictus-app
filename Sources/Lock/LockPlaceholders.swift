import SwiftUI

// Small stand-ins for screens the lock routes to that do not exist yet. Each says what it is
// and carries one identifier, so the router can be tested before the real screen arrives.

/// Row 3: the Sunday week screen comes first. Placeholder until the week screen is built;
/// "Week done" records it on this phone and the night screen follows.
struct WeekScreenPlaceholder: View {
    let onDone: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("The week")
                .scaledDisplay(Tokens.Text.xxxl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("lock.week")
            Text("Sunday: look back at the week first, then plan tomorrow.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
            Spacer(minLength: 0)
            Button("Week done", action: onDone)
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("lock.weekDone")
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s5)
        .padding(.bottom, 160)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }
}

/// Row 7: the morning opens on the planning sheet (D43). Placeholder until the morning
/// planning sheet is built.
struct MorningPlanningPlaceholder: View {
    let onClose: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Plan today")
                .scaledDisplay(Tokens.Text.xl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("lock.morningPlanning")
            Text("No plan for today yet. Plan it in a chat with Claude; it shows here once accepted.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Later", action: onClose)
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityIdentifier("lock.morningPlanning.close")
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }
}

/// Row 6 when the running thing is not this phone's focus timer on screen: the server says a
/// timer or gym session runs, or the timer screen was closed. Only this shows until it ends.
struct RunningOnlyPlaceholder: View {
    /// Shows the focus timer again; nil when there is none on this phone.
    let openTimer: (() -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text(openTimer == nil ? "A session is running" : "Your timer is running")
                .scaledDisplay(Tokens.Text.xxl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("lock.runningOnly")
            Text("Finish it, then plan tomorrow.")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
            Spacer(minLength: 0)
            if let openTimer {
                Button("Open timer", action: openTimer)
                    .buttonStyle(PillButtonStyle())
                    .accessibilityIdentifier("lock.openTimer")
            }
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s7)
        .padding(.bottom, 160)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }
}

/// One quiet line at the top of the normal tabs (rows 4 and 5) or over the running timer (row 6).
struct LockBanner: View {
    let text: String
    let identifier: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
            Image(systemName: "moon.stars")
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .scaledFont(Tokens.Text.sm, weight: .semibold)
        .foregroundStyle(palette.ink)
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
        .padding(.horizontal, Tokens.Space.s4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
