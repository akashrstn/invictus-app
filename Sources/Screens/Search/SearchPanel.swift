import SwiftUI

/// N16: the search pull-down on Today. Pulling Today down opens it above the date; typing a word
/// or two searches captures and notes on the server (online only). Results come in two groups,
/// Captures and Notes, best match first; a note opens in the in-app reader (NoteReaderSheet), with
/// Obsidian as a button there. ✕ closes it. While the field is empty it lists what he can read
/// (GET /app/v1/shelves): Reading now, then a shelf per library folder.
struct SearchPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var onClose: () -> Void = {}

    @State private var query = ""
    @State private var state: SearchState = .idle
    @State private var pending: Task<Void, Never>?
    @State private var reading: String?
    /// The Read lists shown while the field is empty.
    @State private var shelves: [Shelf] = []
    @FocusState private var focused: Bool

    enum SearchState: Equatable {
        case idle
        case searching
        case results(SearchResponse)
        case failed(String)
    }

    private var palette: Tokens.Palette { Tokens.Palette.for(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            field
            content
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search.panel")
        .onAppear { focused = true }
        .task { await loadShelves() }
        .onDisappear { pending?.cancel() }
        .sheet(isPresented: Binding(get: { reading != nil }, set: { if !$0 { reading = nil } })) {
            if let path = reading {
                NoteReaderSheet(path: path, onDone: { reading = nil })
                    .environment(model)
            }
        }
    }

    private var field: some View {
        HStack(spacing: Tokens.Space.s2) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.muted)
                .accessibilityHidden(true)
            TextField("Search captures and notes", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
                .foregroundStyle(palette.ink)
                .accessibilityIdentifier("search.field")
                .onSubmit { run(now: true) }
                .onChange(of: query) { _, _ in run(now: false) }
            Button {
                pending?.cancel()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(palette.muted)
                    .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close search")
            .accessibilityIdentifier("search.close")
        }
        .scaledFont(Tokens.Text.md)
        .padding(.leading, Tokens.Space.s4)
        .frame(minHeight: Tokens.Size.target)
        .background(Capsule().fill(palette.paper3))
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle:
            shelfList
        case .searching:
            Text("Searching…")
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("search.searching")
        case .failed(let line):
            Text(line)
                .scaledFont(Tokens.Text.sm)
                .foregroundStyle(palette.muted)
                .accessibilityIdentifier("search.failed")
        case .results(let found):
            if found.captures.isEmpty && found.notes.isEmpty {
                Text("Nothing found for \u{201C}\(found.q)\u{201D}")
                    .scaledFont(Tokens.Text.sm)
                    .foregroundStyle(palette.muted)
                    .accessibilityIdentifier("search.empty")
            } else {
                if !found.captures.isEmpty {
                    group("Captures", id: "search.captures") {
                        ForEach(found.captures) { capture in
                            row(title: capture.title?.isEmpty == false ? capture.title! : "Capture",
                                snippet: capture.snippet, day: capture.day, id: "search.capture.\(capture.id)")
                        }
                    }
                }
                if !found.notes.isEmpty {
                    group("Notes", id: "search.notes") {
                        ForEach(found.notes) { note in
                            Button {
                                focused = false
                                reading = note.path
                            } label: {
                                row(title: note.title, snippet: note.snippet, day: note.day,
                                    id: "search.note.\(note.path)", opens: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens the note")
                        }
                    }
                }
            }
        }
    }

    /// What he can read, shown while nothing is typed: Reading now, then a shelf per library folder.
    @ViewBuilder
    private var shelfList: some View {
        ForEach(shelves) { shelf in
            group(shelf.title, id: "read.shelf.\(shelf.title)") {
                ForEach(shelf.items) { item in
                    Button {
                        focused = false
                        reading = item.path
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s3) {
                            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                                Text(item.title)
                                    .scaledFont(Tokens.Text.md)
                                    .foregroundStyle(palette.ink)
                                    .multilineTextAlignment(.leading)
                                if let sub = item.subtitle {
                                    Text(sub).scaledFont(Tokens.Text.xs).foregroundStyle(palette.muted)
                                }
                            }
                            Spacer(minLength: Tokens.Space.s2)
                            if let pct = item.pct {
                                Text("\(pct)%")
                                    .scaledFont(Tokens.Text.sm, digits: true)
                                    .foregroundStyle(palette.muted)
                            }
                            Image(systemName: "chevron.right")
                                .foregroundStyle(palette.muted)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, Tokens.Space.s4)
                        .padding(.vertical, Tokens.Space.s3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the note")
                    .accessibilityIdentifier("read.item.\(item.path)")
                }
            }
        }
    }

    private func loadShelves() async {
        guard let api = model.engine?.api else { return }
        if let found = try? await api.shelves() { shelves = found.shelves }
    }

    private func group<Rows: View>(_ title: String, id: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s2) {
            Text(title)
                .scaledFont(Tokens.Text.sm, weight: .semibold)
                .foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id)
            VStack(alignment: .leading, spacing: 0) { rows() }
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card).fill(palette.paper2))
        }
    }

    private func row(title: String, snippet: String?, day: String?, id: String, opens: Bool = false) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.s3) {
            VStack(alignment: .leading, spacing: Tokens.Space.s1) {
                Text(title)
                    .scaledFont(Tokens.Text.md, weight: .semibold)
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
                if let snippet, !snippet.isEmpty {
                    Text(SearchText.marked(snippet))
                        .scaledFont(Tokens.Text.sm)
                        .foregroundStyle(palette.muted)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: Tokens.Space.s2)
            VStack(alignment: .trailing, spacing: Tokens.Space.s1) {
                Text(SearchText.shortDay(day))
                    .scaledFont(Tokens.Text.xs)
                    .foregroundStyle(palette.muted)
                    .monospacedDigit()
                if opens {
                    Image(systemName: "chevron.right")
                        .scaledFont(Tokens.Text.xs)
                        .foregroundStyle(palette.muted)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, Tokens.Space.s4)
        .padding(.vertical, Tokens.Space.s3)
        .frame(maxWidth: .infinity, minHeight: Tokens.Size.target, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(SearchText.plain(snippet))")
        .accessibilityIdentifier(id)
    }

    /// Searches after a short pause in typing, or at once on Search. Fewer than 2 letters clears.
    private func run(now: Bool) {
        pending?.cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else {
            state = .idle
            return
        }
        pending = Task { @MainActor in
            if !now { try? await Task.sleep(nanoseconds: 350_000_000) }
            guard !Task.isCancelled else { return }
            guard let api = model.engine?.api else {
                state = .failed("Pair the app to search")
                return
            }
            state = .searching
            do {
                let found = try await api.search(text)
                guard !Task.isCancelled else { return }
                state = .results(found)
            } catch APIError.offline {
                if !Task.isCancelled { state = .failed("Search needs a connection") }
            } catch APIError.server(let status, _) where status == 400 {
                if !Task.isCancelled { state = .idle }
            } catch {
                if !Task.isCancelled { state = .failed("Search did not work just now") }
            }
        }
    }
}
