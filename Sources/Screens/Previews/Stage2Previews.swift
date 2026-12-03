import SwiftUI

// Stage 2 previews: static screens with invented content, shown behind a debug flag
// (a Debug build, or `-stage2Previews`) from Settings. Nothing here sends or saves anything.

/// The capture types, in the order the switch shows them.
enum CaptureKind: String, CaseIterable, Identifiable {
    case thought, task, photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thought: return "Thought"
        case .task: return "Task"
        case .photo: return "Screenshot or photo"
        }
    }

    var symbol: String {
        switch self {
        case .thought: return "text.bubble"
        case .task: return "checkmark.circle"
        case .photo: return "photo"
        }
    }
}

/// Capture, design pick 6B: write first. The type switch sits above the text; the text area
/// takes the sheet, with Save at the foot.
struct CapturePreview: View {
    @State private var kind: CaptureKind
    @State private var text: String
    @Environment(\.colorScheme) private var scheme

    init(kind: CaptureKind = .thought, text: String = "Ask about the Module B lab partner swap") {
        _kind = State(initialValue: kind)
        _text = State(initialValue: text)
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Add")
                .font(.display(Tokens.Text.xl))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("preview.capture")
            HStack(spacing: Tokens.Space.s1) {
                ForEach(CaptureKind.allCases) { item in
                    let selected = item == kind
                    Button { kind = item } label: {
                        HStack(spacing: Tokens.Space.s1) {
                            Image(systemName: item.symbol)
                            Text(item.title)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .font(.system(size: Tokens.Text.sm, weight: .semibold))
                        .foregroundStyle(selected ? palette.buttonInk : palette.ink)
                        .padding(.horizontal, Tokens.Space.s3)
                        .frame(minHeight: Tokens.Size.controlCompact)
                        .background(Capsule().fill(selected ? palette.button : palette.ink.opacity(Tokens.Alpha.wash)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("preview.capture.\(item.rawValue)")
                }
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2)
                if kind == .photo {
                    VStack(spacing: Tokens.Space.s2) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 36))
                        Text("Choose a screenshot or photo")
                            .font(.system(size: Tokens.Text.md, weight: .semibold))
                    }
                    .foregroundStyle(palette.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text(text.isEmpty ? (kind == .task ? "What needs doing?" : "What's on your mind?") : text)
                        .font(.system(size: Tokens.Text.lg))
                        .foregroundStyle(text.isEmpty ? palette.muted : palette.ink)
                        .padding(Tokens.Space.s4)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 240)
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
            Button("Save") {}
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("preview.capture.save")
            Spacer(minLength: 0)
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
    }
}

/// One item in the review inbox.
struct ReviewInboxItem: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let needsYou: Bool
}

/// The review inbox, design pick 10C: needs you first. Captures the sorter could not place come
/// at the top with their two choices; what was sorted on its own follows, quieter, with Undo.
struct ReviewInboxPreview: View {
    @Environment(\.colorScheme) private var scheme

    static let items: [ReviewInboxItem] = [
        ReviewInboxItem(id: "r1", title: "Screenshot of a timetable change", detail: "Event or small task?",
                        symbol: "photo", needsYou: true),
        ReviewInboxItem(id: "r2", title: "\"Read the second paper before Friday\"", detail: "Which board?",
                        symbol: "text.bubble", needsYou: true),
        ReviewInboxItem(id: "r3", title: "Shift at Example Cafe, Sat 10:00", detail: "Added to Events",
                        symbol: "calendar", needsYou: false),
        ReviewInboxItem(id: "r4", title: "Video link about guitar chords", detail: "Summarised into Guitar",
                        symbol: "link", needsYou: false),
        ReviewInboxItem(id: "r5", title: "Buy stamps", detail: "Added to Small tasks",
                        symbol: "checkmark.circle", needsYou: false),
    ]

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let needs = ReviewInboxPreview.items.filter { $0.needsYou }
        let sorted = ReviewInboxPreview.items.filter { !$0.needsYou }
        ScreenScroll {
            VStack(alignment: .leading, spacing: Tokens.Space.s4) {
                Text("Review inbox")
                    .font(.display(Tokens.Text.xxl))
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("preview.inbox")
                Text("Needs you (\(needs.count))")
                    .font(.system(size: Tokens.Text.sm, weight: .bold))
                    .foregroundStyle(palette.muted)
                ForEach(needs) { item in
                    VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                        row(item, palette: palette)
                        HStack(spacing: Tokens.Space.s2) {
                            Button("Choose") {}
                                .buttonStyle(PillButtonStyle(primary: false))
                            Button("Later") {}
                                .buttonStyle(PillButtonStyle(primary: false))
                        }
                    }
                    .padding(Tokens.Space.s4)
                    .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper2))
                    .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
                        .stroke(palette.ink.opacity(Tokens.Alpha.rule), lineWidth: 1))
                }
                Text("Sorted on its own (\(sorted.count))")
                    .font(.system(size: Tokens.Text.sm, weight: .bold))
                    .foregroundStyle(palette.muted)
                    .padding(.top, Tokens.Space.s2)
                ForEach(sorted) { item in
                    HStack {
                        row(item, palette: palette)
                        Button("Undo") {}
                            .font(.system(size: Tokens.Text.sm, weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
                    }
                    .opacity(0.8)
                }
            }
            .padding(Tokens.Space.s4)
        }
        .background(palette.paper.ignoresSafeArea())
    }

    private func row(_ item: ReviewInboxItem, palette: Tokens.Palette) -> some View {
        HStack(alignment: .top, spacing: Tokens.Space.s3) {
            Image(systemName: item.symbol)
                .font(.system(size: 18))
                .foregroundStyle(palette.ink)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: Tokens.Text.md, weight: .semibold))
                    .foregroundStyle(palette.ink)
                Text(item.detail)
                    .font(.system(size: Tokens.Text.sm))
                    .foregroundStyle(palette.muted)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("preview.inbox.\(item.id)")
    }
}

/// The undo toast over Today's bottom edge, above the tab bar: what just happened, and Undo.
struct UndoToastPreview: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        ZStack(alignment: .bottom) {
            palette.paper.ignoresSafeArea()
            VStack(alignment: .leading, spacing: Tokens.Space.s3) {
                Text("Undo toast")
                    .font(.display(Tokens.Text.xxl))
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("preview.undo")
                Text("Shown for 6 seconds after a capture is sorted on its own.")
                    .font(.system(size: Tokens.Text.md))
                    .foregroundStyle(palette.muted)
                Spacer(minLength: 0)
            }
            .padding(Tokens.Space.s4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ToastLine(text: "Shift added to Events", id: "preview.undo.toast", actionTitle: "Undo")
                .padding(.horizontal, Tokens.Space.s4)
                .padding(.bottom, Tokens.Size.tabbar + Tokens.Space.s4 * 2)
        }
    }
}

/// The list of Stage 2 previews, opened from Settings.
struct Stage2PreviewsView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    private enum Screen: String, Identifiable, CaseIterable {
        case capture, inbox, undo
        var id: String { rawValue }
        var title: String {
            switch self {
            case .capture: return "Capture sheet"
            case .inbox: return "Review inbox"
            case .undo: return "Undo toast"
            }
        }
    }

    @State private var showing: Screen?

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        VStack(alignment: .leading, spacing: Tokens.Space.s3) {
            HStack {
                Text("Stage 2 previews")
                    .font(.display(Tokens.Text.xl))
                    .foregroundStyle(palette.ink)
                    .accessibilityIdentifier("screen.previews")
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: Tokens.Text.md, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target)
            }
            Text("Static screens with invented content. Nothing is saved.")
                .font(.system(size: Tokens.Text.sm))
                .foregroundStyle(palette.muted)
            ForEach(Screen.allCases) { screen in
                Button(screen.title) { showing = screen }
                    .buttonStyle(PillButtonStyle(primary: false))
                    .accessibilityIdentifier("previews.\(screen.rawValue)")
            }
            Spacer(minLength: 0)
        }
        .padding(Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
        .sheet(item: $showing) { screen in
            switch screen {
            case .capture: CapturePreview().presentationDragIndicator(.visible)
            case .inbox: ReviewInboxPreview().presentationDragIndicator(.visible)
            case .undo: UndoToastPreview().presentationDragIndicator(.visible)
            }
        }
    }
}
