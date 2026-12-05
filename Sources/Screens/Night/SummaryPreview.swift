import SwiftUI

/// N7: a summarised capture's summary in the review inbox, folded to its first lines until he
/// opens it. The summary is the summariser's Markdown (headings and a numbered list); it is shown
/// as plain lines with inline Markdown (bold, links), headings in semibold.
struct SummaryPreview: View {
    let itemId: String
    let summary: String

    @State private var open = false
    @Environment(\.colorScheme) private var scheme

    static let foldedLines = 4

    /// The summary's lines without blank ones; a heading's "## " is taken off and marked.
    static func lines(_ text: String) -> [(text: String, heading: Bool)] {
        text.split(separator: "\n", omittingEmptySubsequences: true).map { raw -> (text: String, heading: Bool) in
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                return (line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces), true)
            }
            return (line, false)
        }
    }

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let all = SummaryPreview.lines(summary)
        let shown = open ? all : Array(all.prefix(SummaryPreview.foldedLines))
        VStack(alignment: .leading, spacing: Tokens.Space.s1) {
            ForEach(Array(shown.enumerated()), id: \.offset) { entry in
                Text(SummaryPreview.attributed(entry.element.text))
                    .scaledFont(Tokens.Text.sm, weight: entry.element.heading ? .semibold : .regular)
                    .foregroundStyle(entry.element.heading ? palette.ink : palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, entry.element.heading && entry.offset > 0 ? Tokens.Space.s2 : 0)
            }
            if all.count > SummaryPreview.foldedLines {
                // The frame is in the label, so the whole 44 point row takes the tap.
                Button { open.toggle() } label: {
                    Text(open ? "Show less" : "Read the summary")
                        .scaledFont(Tokens.Text.sm, weight: .semibold)
                        .foregroundStyle(palette.ink)
                        .frame(minWidth: Tokens.Size.target, minHeight: Tokens.Size.target, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                    .accessibilityIdentifier("night.review.\(itemId).summary.toggle")
            }
        }
        .padding(Tokens.Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(palette.paper2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("night.review.\(itemId).summary")
    }

    static func attributed(_ line: String) -> AttributedString {
        (try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(line)
    }
}
