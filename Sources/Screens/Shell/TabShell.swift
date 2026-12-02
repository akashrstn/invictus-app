import SwiftUI

/// Placeholder until the tab shell lands (N3 task 5): Today with the gear to Settings.
struct TabShell: View {
    @Environment(AppModel.self) private var model
    @State private var showingSettings = false

    var body: some View {
        VStack(spacing: Tokens.Space.s4) {
            Button("Today") {}
                .accessibilityIdentifier("tab.today")
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("gear")
        }
        .sheet(isPresented: $showingSettings) {
            SettingsScreen()
                .environment(model)
        }
    }
}
