import SwiftUI

/// N7 task 6: Settings > Activity, the audit log. Everything Invictus, a Claude job or he did,
/// newest first, fetched from the server a page at a time (it is not synced). A row whose action
/// can still be undone has Undo; the undo goes through the queue like the toast's.
struct ActivityLogView: View {
    var onDone: () -> Void = {}

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    @State private var rows: [AuditRow] = []
    @State private var more = false
    @State private var before: String?
    @State private var loading = false
    @State private var failed = false
    @State private var undone = Set<String>()

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Activity")
                        .scaledDisplay(Tokens.Text.xxl, digits: false)
                        .foregroundStyle(palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("screen.activity")
                    Spacer()
                    Button("Done", action: onDone)
                        .scaledFont(Tokens.Text.md, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                        .accessibilityIdentifier("activity.done")
                }
                if failed && rows.isEmpty {
                    Text("Could not reach the server. Pull down or come back later.")
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("activity.offline")
                } else if rows.isEmpty && !loading {
                    Text("Nothing has been done yet.")
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("activity.empty")
                }
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Rectangle().fill(palette.ink.opacity(Tokens.Alpha.rule)).frame(height: 1)
                        }
                        rowView(row)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
                .opacity(rows.isEmpty ? 0 : 1)
                if more {
                    Button(loading ? "Loading" : "Older") { Task { await load(next: true) } }
                        .buttonStyle(PillButtonStyle(primary: false))
                        .disabled(loading)
                        .accessibilityIdentifier("activity.more")
                }
            }
            .padding(Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
        .refreshable { await load(next: false) }
        .task { await load(next: false) }
    }

    private func rowView(_ row: AuditRow) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.line)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = row.detail, !detail.isEmpty {
                    Text(detail)
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.ink)
                        .lineLimit(2)
                }
                Text("\(row.who) · \(row.when)")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("activity.\(row.id)")
            Spacer(minLength: 0)
            if let captureId = row.undoCaptureId {
                if undone.contains(row.id) {
                    Text("Undone")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(palette.muted)
                        .frame(minHeight: Tokens.Size.target)
                        .accessibilityIdentifier("activity.\(row.id).undone")
                } else {
                    Button {
                        undone.insert(row.id)
                        model.engine?.perform(.undoCapture(captureId))
                    } label: {
                        Text("Undo")
                            .scaledFont(Tokens.Text.sm, weight: .semibold)
                            .foregroundStyle(palette.ink)
                            .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("activity.\(row.id).undo")
                }
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
    }

    private func load(next: Bool) async {
        guard let api = model.engine?.api, !loading else {
            failed = model.engine == nil
            return
        }
        loading = true
        defer { loading = false }
        do {
            let page = try await api.audit(before: next ? before : nil)
            rows = next ? rows + page.rows : page.rows
            if !next { undone.removeAll() }
            more = page.more
            before = page.before
            failed = false
        } catch {
            failed = true
        }
    }
}
