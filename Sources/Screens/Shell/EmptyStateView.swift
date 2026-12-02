import SwiftUI

/// A tab that has nothing yet: its name, a symbol and one line.
struct EmptyStateView: View {
    let title: String
    let symbol: String
    let line: String
    let identifier: String

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text(title)
                .font(.display(Tokens.Text.xxxl))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier)
            Spacer()
            VStack(spacing: Tokens.Space.s3) {
                Image(systemName: symbol)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(palette.muted)
                    .accessibilityHidden(true)
                Text(line)
                    .font(.system(size: Tokens.Text.md))
                    .foregroundStyle(palette.muted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            Spacer()
            Spacer()
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }
}
