import SwiftUI

/// N16: the Stuck list, from Settings. Everything the server could not read or finish, oldest
/// first: what, where and since when, with the last error. "Cleared" says he has dealt with it;
/// if the file is still broken the server puts it back on the list at its next check.
struct StuckListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var onDone: (() -> Void)? = nil

    @State private var items: [StuckItem] = []
    @State private var loading = true
    @State private var problem: String?
    @State private var clearing: Set<String> = []

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s5) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Stuck list")
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.stuck")
                    Spacer()
                    if let onDone {
                        Button("Done", action: onDone)
                            .scaledFont(Tokens.Text.md, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                            .accessibilityIdentifier("stuck.done")
                    }
                }
                if let problem {
                    Text(problem)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("stuck.problem")
                }
                if loading && items.isEmpty {
                    Text("Asking the server…")
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                } else if items.isEmpty && problem == nil {
                    Text("Nothing is stuck.")
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("stuck.empty")
                } else {
                    VStack(spacing: Tokens.Space.s3) {
                        ForEach(items) { item in card(item) }
                    }
                }
            }
            .padding(Tokens.Space.s4)
            .padding(.top, Tokens.Space.s4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
        .task { await load() }
        .refreshable { await load() }
    }

    private func card(_ item: StuckItem) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(item.what)
                .scaledFont(Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
                .accessibilityIdentifier("stuck.what.\(item.id)")
            if let place = item.wherePath, !place.isEmpty {
                Text(place)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("stuck.where.\(item.id)")
            }
            Text("Since \(StuckListView.since(item.since))")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("stuck.since.\(item.id)")
            if let error = item.lastError, !error.isEmpty {
                Text(error)
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .lineLimit(4)
            }
            Button(clearing.contains(item.id) ? "Clearing…" : "Cleared") {
                Task { await clear(item) }
            }
            .buttonStyle(PillButtonStyle(primary: false))
            .disabled(clearing.contains(item.id))
            .accessibilityIdentifier("stuck.clear.\(item.id)")
        }
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stuck.item.\(item.id)")
    }

    /// "Fri 4 Dec, 09:15" in London time; the text itself when it cannot be read.
    static func since(_ text: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: text) ?? ISO8601DateFormatter().date(from: text)
        guard let date else { return text }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_GB")
        out.timeZone = TimeZone(identifier: "Europe/London")
        out.dateFormat = "EEE d MMM, HH:mm"
        return out.string(from: date)
    }

    @MainActor
    private func load() async {
        guard let api = model.engine?.api else {
            loading = false
            problem = "Pair the app to see the Stuck list"
            return
        }
        loading = true
        do {
            items = try await api.stuck()
            problem = nil
        } catch APIError.offline {
            problem = "The Stuck list needs a connection"
        } catch {
            problem = "The Stuck list did not load just now"
        }
        loading = false
    }

    @MainActor
    private func clear(_ item: StuckItem) async {
        guard let api = model.engine?.api else { return }
        clearing.insert(item.id)
        defer { clearing.remove(item.id) }
        do {
            let result = try await api.clearStuck(id: item.id)
            if result.result == "applied" || result.result == "duplicate" || result.reason == "no such stuck item" {
                withAnimation { items.removeAll { $0.id == item.id } }
                problem = nil
            } else {
                problem = "Not cleared: \(result.reason ?? result.result)"
            }
        } catch APIError.offline {
            problem = "Clearing needs a connection"
        } catch {
            problem = "Not cleared just now; try again"
        }
    }
}
