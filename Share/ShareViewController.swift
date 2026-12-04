import UIKit
import UniformTypeIdentifiers

/// The share sheet's "Invictus" (N6 task 5; bundle id io.github.akashrstn.invictus.share). It takes
/// one link, text or image, writes it into the capture outbox in the App Group container
/// (Shared/CaptureOutbox.swift), says so, and closes. The app sends it the next time it is open.
///
/// Without the App Group (a signature that does not grant it), the extension cannot reach the
/// app's outbox: it puts the text or link on the clipboard and asks for the app to be opened, where
/// + then takes it. Nothing is lost silently.
final class ShareViewController: UIViewController {
    private var handled = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !handled else { return }
        handled = true
        Task { @MainActor in
            let shared = await ShareReader.read(extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            finish(with: save(shared))
        }
    }

    private func save(_ shared: ShareReader.Shared) -> String {
        guard !shared.isEmpty else { return "Nothing to capture here." }
        guard let folder = CaptureOutbox.sharedFolder else {
            if let text = shared.url ?? shared.text { UIPasteboard.general.string = text }
            return shared.image == nil
                ? "Copied. Open Invictus and tap + to paste it."
                : "Open Invictus and add the image with +: the share sheet can't reach the app on this install."
        }
        let outbox = CaptureOutbox(folder: folder)
        do {
            if let image = shared.image, let jpeg = CaptureImage.prepare(image) {
                try outbox.add(type: "image", text: shared.text, image: jpeg)
            } else if let url = shared.url {
                try outbox.add(type: "link", text: shared.text, url: url)
            } else if let text = shared.text {
                try outbox.add(type: "text", text: text)
            } else {
                return "Nothing to capture here."
            }
        } catch {
            return "Could not save it. Try again from the app's +."
        }
        return "Saved for Invictus. It goes in when the app next opens."
    }

    private func finish(with message: String) {
        let alert = UIAlertController(title: "Invictus", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        present(alert, animated: true)
    }
}

/// Reads what was shared: the first link, the first text and the first image.
enum ShareReader {
    struct Shared {
        var url: String?
        var text: String?
        var image: Data?
        var isEmpty: Bool { url == nil && (text?.isEmpty ?? true) && image == nil }
    }

    static func read(_ items: [NSExtensionItem]) async -> Shared {
        var out = Shared()
        let providers = items.flatMap { $0.attachments ?? [] }
        for provider in providers {
            if out.url == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let item = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier),
               let url = item as? URL, !url.isFileURL {
                out.url = url.absoluteString
            } else if out.image == nil, provider.hasItemConformingToTypeIdentifier(UTType.image.identifier),
                      let item = try? await provider.loadItem(forTypeIdentifier: UTType.image.identifier) {
                if let url = item as? URL { out.image = try? Data(contentsOf: url) }
                else if let data = item as? Data { out.image = data }
                else if let image = item as? UIImage { out.image = image.jpegData(compressionQuality: 0.9) }
            } else if out.text == nil, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                      let item = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier),
                      let text = item as? String {
                out.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        // Text that is only a link is the link.
        if out.url == nil, let text = out.text, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https", !text.contains(" ") {
            out.url = text
            out.text = nil
        }
        return out
    }
}
