import SwiftUI

/// You: what he goes to find rather than what he works from. Today's and the week's goals, then
/// Settings. A sheet from the round button on Today.
struct YouView: View {
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            YouPage(goals: model.goals,
                    refreshSoon: model.signatureClock?.isWarning(now: AppClock.now()) ?? false,
                    onSettings: { showingSettings = true },
                    onDone: onClose)
                .navigationTitle("You")
                // The page draws its own heading, like every other screen; the bar comes back with
                // Settings, for its back button.
                .toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: $showingSettings) {
                    SettingsScreen()
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbarVisibility(.visible, for: .navigationBar)
                }
        }
        // Asks for fresh minutes when the page opens and after each sync while it is open, at most
        // once a minute. In a task of its own, so a sync that lands (or closing the page) halfway
        // does not cancel the one request and read as a server that cannot be reached.
        .task(id: model.lastSyncedAt) {
            let goals = model.goals
            await Task { await goals.refresh() }.value
        }
    }
}

/// The page itself, apart from the navigation around it (a snapshot cannot draw that).
struct YouPage: View {
    let goals: GoalsStore
    /// The app's signature runs out soon: the reason for the dot on the button.
    let refreshSoon: Bool
    var onSettings: () -> Void = {}
    var onDone: () -> Void = {}

    @Environment(\.colorScheme) private var scheme

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s6) {
                header
                GoalsView(store: goals)
                rows
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s2)
            .padding(.bottom, Tokens.Space.s6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("You")
                .scaledDisplay(Tokens.Text.xxl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.you")
            Spacer()
            Button("Done", action: onDone)
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
                .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                .accessibilityIdentifier("you.done")
        }
    }

    private var rows: some View {
        VStack(spacing: Tokens.Space.s2) {
            // MARK: Usual wake and sleep times go here, as the first row.
            ChoiceRow(title: "Settings", value: refreshSoon ? "Refresh soon" : "", symbol: "gearshape",
                      id: "gear", action: onSettings)
        }
    }
}
