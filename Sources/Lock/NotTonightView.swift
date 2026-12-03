import SwiftUI

/// "Not tonight" (design pick 9B): finish the sentence "Not tonight because …", with what
/// skipping costs listed underneath. Unlock stays at 40% and does nothing until the reason has
/// at least 3 characters. Unlocking queues skip_plan {day, reason} (sent when there is signal).
struct NotTonightView: View {
    /// The target day the skip is for.
    let day: String
    /// Picks already chosen for that day, which wait.
    let picksWaiting: Int
    let onUnlock: (String) -> Void
    let onCancel: () -> Void

    @State private var reason = ""
    @FocusState private var typing: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Tokens.Palette.for(scheme)
        let ready = NotTonightRule.isValid(reason)
        VStack(alignment: .leading, spacing: Tokens.Space.s4) {
            Text("Not tonight because …")
                .font(.display(Tokens.Text.xl))
                .foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen.notTonight")
            TextField("finish the sentence", text: $reason)
                .font(.system(size: Tokens.Text.md))
                .foregroundStyle(palette.ink)
                .padding(Tokens.Space.s3)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(palette.paper3))
                .focused($typing)
                .submitLabel(.done)
                .accessibilityIdentifier("notTonight.reason")
            VStack(alignment: .leading, spacing: Tokens.Space.s2) {
                Text("What it costs")
                    .font(.system(size: Tokens.Text.sm, weight: .semibold))
                    .foregroundStyle(palette.muted)
                ForEach(NotTonightRule.costs(picksWaiting: picksWaiting), id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.s2) {
                        Text("·").accessibilityHidden(true)
                        Text(line).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: Tokens.Text.sm))
                    .foregroundStyle(palette.ink)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("notTonight.costs")
            Spacer(minLength: 0)
            Button("Unlock") {
                guard ready else { return }
                onUnlock(NotTonightRule.trimmed(reason))
            }
            .buttonStyle(PillButtonStyle())
            .disabled(!ready)
            .accessibilityIdentifier("notTonight.unlock")
            Button("Back to the plan") { onCancel() }
                .buttonStyle(PillButtonStyle(primary: false))
                .accessibilityIdentifier("notTonight.cancel")
        }
        .padding(Tokens.Space.s4)
        .padding(.top, Tokens.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.paper.ignoresSafeArea())
        .onAppear { typing = true }
    }
}

/// The rules behind Not tonight, kept apart so they can be unit tested.
enum NotTonightRule {
    static let minimumReason = 3

    static func trimmed(_ reason: String) -> String {
        reason.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// At least 3 characters once spaces at the ends are taken off (the server's rule too).
    static func isValid(_ reason: String) -> Bool {
        trimmed(reason).count >= minimumReason
    }

    /// The lines under the sentence.
    static func costs(picksWaiting: Int) -> [String] {
        var lines = [
            "Tomorrow starts with no plan: the morning opens on the planning sheet.",
            "The skip is logged with this reason.",
        ]
        if picksWaiting > 0 {
            lines.insert(picksWaiting == 1 ? "1 pick for tomorrow waits." : "\(picksWaiting) picks for tomorrow wait.",
                         at: 1)
        }
        return lines
    }
}

extension ActionDraft {
    /// "Not tonight": the skip for a day, with its reason.
    static func skipPlan(day: String, reason: String) -> ActionDraft {
        ActionDraft(type: "skip_plan", data: ["day": day, "reason": reason])
    }
}
