import SwiftUI

/// The in-app note reader (6 Dec 2026). Opened from a search result: the note is drawn natively from
/// the server's blocks (headings, text, lists and tasks, quotes, callouts, tables, code). A link to
/// another note opens it here, pushed on the same stack; a web link opens in the browser. Obsidian is
/// only an explicit button. Dataview and Bases blocks show a card with "Open in Obsidian" for now.
struct NoteReaderSheet: View {
    let path: String
    var onDone: () -> Void = {}

    @State private var stack: [NoteRoute] = []

    var body: some View {
        NavigationStack(path: $stack) {
            NoteScreen(route: .path(path), onDone: onDone, open: { stack.append($0) })
                .navigationDestination(for: NoteRoute.self) { route in
                    NoteScreen(route: route, onDone: onDone, open: { stack.append($0) })
                }
        }
    }
}

/// Which note a reader screen shows: a vault path, or a wikilink target and the note it was in.
enum NoteRoute: Hashable {
    case path(String)
    case link(String, from: String)
}

struct NoteScreen: View {
    let route: NoteRoute
    var onDone: () -> Void
    var open: (NoteRoute) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var systemOpenURL
    @State private var doc: NoteDoc?
    @State private var problem: String?
    /// Ticks he made here that the reloaded note has not shown yet, by "path:line".
    @State private var ticks: [String: Bool] = [:]

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                if let doc {
                    header(doc)
                    ForEach(Array(doc.blocks.enumerated()), id: \.offset) { _, block in
                        NoteBlockView(block: block, obsidianLink: doc.link, notePath: doc.path, ticks: ticks) { item, checked in
                            tick(item, checked: checked, in: doc)
                        }
                    }
                } else if let problem {
                    Text(problem)
                        .scaledFont(Tokens.Text.md)
                        .foregroundStyle(palette.muted)
                        .accessibilityIdentifier("reader.problem")
                } else {
                    Text("Opening…")
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                }
            }
            .padding(Tokens.Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .background(palette.paper)
        .environment(\.openURL, OpenURLAction { url in
            if let target = NoteText.target(of: url) {
                open(.link(target, from: doc?.path ?? ""))
                return .handled
            }
            return .systemAction
        })
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done", action: onDone)
                    .accessibilityIdentifier("reader.done")
            }
            if let link = doc?.link, let url = URL(string: link) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        systemOpenURL(url)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .accessibilityLabel("Open in Obsidian")
                    .accessibilityIdentifier("reader.obsidian")
                }
            }
        }
        .task(id: route) { await load() }
        .accessibilityIdentifier("screen.reader")
    }

    private func header(_ doc: NoteDoc) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            if !doc.folder.isEmpty {
                Text(NoteText.breadcrumb(doc.folder))
                    .scaledFont(Tokens.Text.xs)
                    .foregroundStyle(palette.muted)
                    .lineLimit(2)
            }
            Text(doc.title)
                .scaledDisplay(Tokens.Text.xxl, digits: false)
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("reader.title")
            let shown = doc.properties.filter { $0.count == 2 && !["cssclasses", "cssclass"].contains($0[0]) }
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, pair in
                        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                            Text(pair[0])
                                .scaledFont(Tokens.Text.xs, weight: .semibold)
                                .foregroundStyle(palette.muted)
                            Text(NoteText.inline(pair[1]))
                                .scaledFont(Tokens.Text.xs)
                                .foregroundStyle(palette.ink)
                        }
                    }
                }
                .padding(Tokens.Space.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).fill(palette.paper3))
            }
        }
        .padding(.bottom, Tokens.Space.s2)
    }

    /// Queues the tick (so it survives no signal), shows it at once, then reloads the note once sent.
    private func tick(_ item: NoteItem, checked: Bool, in doc: NoteDoc) {
        guard let line = item.line, let key = item.tickKey(in: doc.path), let engine = model.engine else { return }
        ticks[key] = checked
        guard engine.enqueueOnly(.tickNoteTask(path: item.path ?? doc.path, line: line, text: item.text, checked: checked)) else {
            ticks[key] = nil
            return
        }
        Task {
            await engine.syncNow()
            await load()
            ticks[key] = nil
        }
    }

    private func load() async {
        guard let api = model.engine?.api else {
            problem = "Pair the app to read notes"
            return
        }
        do {
            switch route {
            case .path(let path): doc = try await api.note(path: path)
            case .link(let target, let from): doc = try await api.note(link: target, from: from)
            }
            problem = nil
        } catch APIError.offline {
            problem = "Reading a note needs a connection"
        } catch APIError.server(let status, _) where status == 404 {
            problem = "That note is not in the vault"
        } catch APIError.server(let status, _) where status == 403 {
            problem = "That note is not shown on the phone"
        } catch {
            problem = "The note did not open just now"
        }
    }
}

/// One block, drawn natively in the app's style.
struct NoteBlockView: View {
    let block: NoteBlock
    let obsidianLink: String?
    var notePath: String = ""
    var ticks: [String: Bool] = [:]
    /// Set where a task box may be tapped (top-level tasks of the open note).
    var onTick: ((NoteItem, Bool) -> Void)? = nil

    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        switch block.type {
        case "heading":
            let level = block.level ?? 2
            Text(NoteText.inline(block.text))
                .scaledFont(level <= 1 ? Tokens.Text.xl : level == 2 ? Tokens.Text.lg : Tokens.Text.md, weight: .semibold)
                .foregroundStyle(palette.ink)
                .padding(.top, level <= 2 ? Tokens.Space.s3 : Tokens.Space.s2)
                .accessibilityAddTraits(.isHeader)
        case "paragraph":
            Text(NoteText.inline(block.text))
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        case "list" where block.source != nil && (block.items ?? []).isEmpty, "table" where block.source != nil && (block.rows ?? []).isEmpty:
            Text("Nothing here yet")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .padding(Tokens.Space.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).stroke(palette.neutral))
        case "list":
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                ForEach(Array((block.items ?? []).enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                        marker(item, index: index)
                        Text(NoteText.inline(item.text))
                            .scaledFont(Tokens.Text.md)
                            .foregroundStyle(isChecked(item) == true ? palette.muted : palette.ink)
                            .strikethrough(isChecked(item) == true, color: palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.indent) * Tokens.Space.s4)
                }
            }
        case "quote":
            nested(block.blocks ?? [])
                .padding(.leading, Tokens.Space.s3)
                .overlay(alignment: .leading) { Rectangle().fill(palette.neutral).frame(width: 3) }
        case "callout":
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                Text(NoteText.inline(block.title))
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                nested(block.blocks ?? [])
            }
            .padding(Tokens.Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).fill(Tokens.glow.opacity(Tokens.Alpha.wash)))
        case "table":
            table
        case "code", "math":
            ScrollView(.horizontal, showsIndicators: false) {
                Text(block.text ?? "")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(palette.ink)
                    .padding(Tokens.Space.s3)
            }
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).fill(palette.paper3))
        case "rule":
            Rectangle().fill(palette.neutral).frame(height: 1).padding(.vertical, Tokens.Space.s2)
        case "embed":
            Text(NoteText.inline(block.text))
                .scaledFont(Tokens.Text.sm)
                .padding(Tokens.Space.s3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).stroke(palette.neutral))
        case "file":
            Label(block.target ?? "File", systemImage: "photo")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
        case "query":
            queryCard
        default:
            Text(NoteText.inline(block.text))
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.ink)
        }
    }

    private func isChecked(_ item: NoteItem) -> Bool? {
        guard let checked = item.checked else { return nil }
        if let key = item.tickKey(in: notePath), let ticked = ticks[key] { return ticked }
        return checked
    }

    @ViewBuilder
    private func marker(_ item: NoteItem, index: Int) -> some View {
        if let checked = isChecked(item) {
            if item.line != nil, let onTick {
                Button {
                    onTick(item, !checked)
                } label: {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(checked ? palette.muted : Tokens.glow)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(checked ? "Done" : "Not done")
                .accessibilityHint(checked ? "Untick in the note" : "Tick in the note")
                .accessibilityIdentifier("reader.task.\(item.line ?? -1)")
            } else {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(checked ? palette.muted : palette.ink)
                    .accessibilityLabel(checked ? "Done" : "Not done")
            }
        } else if block.ordered == true {
            Text("\(index + 1).")
                .scaledFont(Tokens.Text.md, digits: true)
                .foregroundStyle(palette.muted)
        } else {
            Text("•")
                .scaledFont(Tokens.Text.md)
                .foregroundStyle(palette.muted)
        }
    }

    private func nested(_ blocks: [NoteBlock]) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, inner in
                NoteBlockView(block: inner, obsidianLink: obsidianLink, notePath: notePath, ticks: ticks, onTick: onTick)
            }
        }
    }

    private var table: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: Tokens.Space.s3, verticalSpacing: Tokens.Space.s2) {
                GridRow {
                    ForEach(Array((block.header ?? []).enumerated()), id: \.offset) { _, cell in
                        Text(NoteText.inline(cell))
                            .scaledFont(Tokens.Text.sm, weight: .semibold)
                            .foregroundStyle(palette.ink)
                    }
                }
                Divider()
                ForEach(Array((block.rows ?? []).enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(NoteText.inline(cell))
                                .scaledFont(Tokens.Text.sm)
                                .foregroundStyle(palette.ink)
                                .frame(maxWidth: 260, alignment: .leading)
                        }
                    }
                }
            }
            .padding(Tokens.Space.s3)
        }
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).fill(palette.paper2))
    }

    private var queryCard: some View {
        HStack(spacing: Tokens.Space.s3) {
            Image(systemName: "tablecells")
                .foregroundStyle(palette.muted)
                .accessibilityHidden(true)
            Text(NoteText.queryLabel(block.lang))
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
            Spacer()
            if let link = obsidianLink, let url = URL(string: link) {
                Button("Open in Obsidian") { openURL(url) }
                    .scaledFont(Tokens.Text.sm, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .frame(minHeight: Tokens.Size.target)
            }
        }
        .padding(.horizontal, Tokens.Space.s3)
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip).stroke(palette.neutral))
        .accessibilityIdentifier("reader.query")
    }
}
