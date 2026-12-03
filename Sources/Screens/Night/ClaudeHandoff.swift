import Foundation
import UIKit

/// "Send to Claude" on the night screen: the prompt that asks Claude to run plan-day on the
/// day's inbox file, and the link that opens the Claude app with it.
///
/// Route (checked 3 Dec 2026 against Anthropic's help centre):
/// - "Open Claude Desktop with a link" (support.claude.com/en/articles/14729294) documents
///   `claude://claude.ai/new?q=<text>`: a new chat with the prompt field prefilled, to review and send.
/// - "Open the Claude mobile app with a link" (support.claude.com/en/articles/14898120) documents
///   the `claude://` scheme on iOS and Android, but only its Claude Code routes (`claude://code/new?q=`).
/// The chat route is not documented for the phone, so the prompt always goes to the clipboard
/// first: if the app opens without the text, it is one paste away.
enum ClaudeHandoff {
    /// The vault path of the inbox file the server renders for a day.
    static func inboxPath(day: String) -> String {
        "Plan/\(day) inbox.md"
    }

    /// The prompt. Names the inbox file and the skill; nothing personal.
    static func prompt(day: String) -> String {
        "Run plan-day for \(day). My picks for that day are in the inbox file "
            + "\"\(inboxPath(day: day))\" in my vault: read it first, then propose the day. "
            + "When I say yes, write the plan."
    }

    /// `claude://claude.ai/new?q=<prompt>`, the prompt percent-encoded (only letters, digits and -._~ stay).
    static func appURL(prompt: String) -> URL? {
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        let allowed = CharacterSet(charactersIn: letters + letters.lowercased() + "0123456789" + "-._~")
        guard let encoded = prompt.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "claude://claude.ai/new?q=" + encoded)
    }

    /// The line the screen shows after sending.
    static func toastText(opened: Bool) -> String {
        opened ? "Pasted to your clipboard" : "Pasted to your clipboard. Open Claude and paste it."
    }

    /// Copies the prompt, then tries to open Claude with it. `done` gets whether the app opened.
    @MainActor
    static func send(day: String, done: @escaping @MainActor (Bool) -> Void) {
        let text = prompt(day: day)
        UIPasteboard.general.string = text
        guard let url = appURL(prompt: text) else {
            done(false)
            return
        }
        Task { @MainActor in
            let opened = await UIApplication.shared.open(url, options: [:])
            done(opened)
        }
    }
}
