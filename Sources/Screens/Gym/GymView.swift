import SwiftUI

/// The Gym tab: empty until the gym screens arrive.
struct GymView: View {
    var body: some View {
        EmptyStateView(title: "Gym", symbol: "dumbbell", line: "Gym comes in a later update",
                       identifier: "screen.gym")
    }
}
