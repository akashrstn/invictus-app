import SwiftUI

/// What he deleted in the last 60 days, each with a way back. Asked for each time: it is only online.
struct DeletedPage: View {
    @Environment(AppModel.self) private var model
    @State private var state: Loaded = .waiting

    enum Loaded {
        case waiting, failed
        case items([DeletedItem])
    }

    var body: some View {
        DeletedList(state: state, onBack: bringBack, onRetry: { Task { await load() } })
            .task { await load() }
    }

    private func load() async {
        guard let engine = model.engine else { return }
        // Anything he has just deleted has to be there first.
        await engine.syncNow()
        do { state = .items(try await engine.api.deletedItems()) } catch {
            if !(error is CancellationError) { state = .failed }
        }
    }

    private func bringBack(_ item: DeletedItem) {
        if case .items(let items) = state { state = .items(items.filter { $0.id != item.id }) }
        Haptics.play(.undo)
        model.change([item.restore], about: item.rowId, say: "\(PlannerWords.quoted(item.title)) is back.")
    }
}

struct DeletedList: View {
    let state: DeletedPage.Loaded
    var onBack: (DeletedItem) -> Void = { _ in }
    var onRetry: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PlanPage(title: "Recently Deleted", id: "screen.deleted") {
        } content: {
            switch state {
            case .waiting:
                EmptyLine(text: "Looking for what you deleted…", id: "deleted.waiting")
            case .failed:
                EmptyLine(text: "This list needs the server, which can't be reached right now.", id: "deleted.failed")
                Button("Try Again", action: onRetry)
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("deleted.retry")
            case .items(let items) where items.isEmpty:
                EmptyLine(text: "Nothing was deleted in the last 60 days.", id: "deleted.empty")
            case .items(let items):
                RowGroup(items: items) { item in row(item) }
            }
        }
    }

    private func row(_ item: DeletedItem) -> some View {
        let palette = Tokens.Palette.for(scheme)
        return HStack(spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                Text(DeletedList.detail(item))
                    .scaledFont(Tokens.Text.sm, digits: true)
                    .foregroundStyle(palette.muted)
            }
            Spacer(minLength: 0)
            Button("Bring Back") { withAnimation(Motion.state(reduceMotion)) { onBack(item) } }
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.ink)
                .buttonStyle(TextButtonStyle())
                .accessibilityLabel("Bring back \(item.title)")
                .accessibilityIdentifier("deleted.\(item.rowId)")
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
    }

    /// "Event · Wed 6 Jan"
    static func detail(_ item: DeletedItem) -> String {
        let kind: String
        switch item.table {
        case "events": kind = "Event"
        case "deadlines": kind = "Deadline"
        case "chunks": kind = "Card"
        case "steps": kind = "Step"
        case "lanes": kind = "Part of a Board"
        default: kind = "To-Do"
        }
        let detail = CalendarDay(item.detail) == nil ? item.detail : PlannerWords.day(item.detail)
        return detail.isEmpty ? kind : "\(kind) · \(detail)"
    }
}
