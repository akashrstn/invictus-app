import SwiftUI

/// The Money tab: empty until the money screens arrive.
struct MoneyView: View {
    var body: some View {
        EmptyStateView(title: "Money", symbol: "banknote", line: "Money comes in a later update",
                       identifier: "screen.money")
    }
}
