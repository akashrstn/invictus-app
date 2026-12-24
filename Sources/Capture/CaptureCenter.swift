import Foundation
import Observation
import UIKit
import Vision

/// The undo toast after a capture was sorted on its own (N6 task 7): what happened, and Undo.
struct CaptureToast: Equatable, Identifiable {
    let id: String
    let captureId: String
    let line: String
    var canUndo = true
}

/// Capture on the phone (N6 tasks 4 to 7). Text captures go straight into the action queue;
/// an image waits in the outbox (Shared/CaptureOutbox.swift) until it is uploaded, then its
/// add_capture is queued. The share extension and the capture intent write into the same outbox,
/// which `drain` empties whenever the app is in front and the server answers.
@MainActor
@Observable
final class CaptureCenter {
    /// How long the undo toast stays; longer on fixtures, as UndoCenter's (a slow simulator has to press it).
    static let toastSeconds: Double = LaunchOptions.current.fixtureServer ? 20 : 10

    private(set) var toast: CaptureToast?
    /// Captures still in the outbox (an image waiting for signal).
    private(set) var waiting = 0

    @ObservationIgnored private let outbox: CaptureOutbox
    @ObservationIgnored private var isDraining = false
    @ObservationIgnored private var toastToken = 0
    @ObservationIgnored weak var engine: SyncEngine?

    init(outbox: CaptureOutbox = .standard) {
        self.outbox = outbox
        self.waiting = outbox.count
    }

    // MARK: - Making captures

    /// A thought, a task (area optional: without one it waits in the review inbox), or a typed
    /// note. Text that is only a web address is sent as a link.
    func add(kind: CaptureKind, text: String, area: String? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let draft: ActionDraft
        if kind != .task, let url = CaptureCenter.onlyURL(trimmed) {
            draft = .addCapture(id: CaptureCenter.newId(), type: "link", url: url)
        } else {
            draft = .addCapture(id: CaptureCenter.newId(), type: kind == .task ? "task" : "thought",
                                text: trimmed, area: kind == .task ? area : nil)
        }
        if let engine {
            engine.perform(draft)
        } else {
            // Not paired yet: keep it for later.
            _ = try? outbox.add(type: kind == .task ? "task" : "thought", text: trimmed, area: area)
            waiting = outbox.count
        }
    }

    /// A screenshot or photo: resized, kept in the outbox, then uploaded and queued.
    func addImage(_ data: Data, fromCamera: Bool) {
        guard let jpeg = CaptureCenter.prepare(data) else { return }
        _ = try? outbox.add(type: fromCamera ? "photo" : "image", image: jpeg)
        waiting = outbox.count
        Task { await drain() }
    }

    nonisolated static func newId() -> String { UUID().uuidString.lowercased() }

    /// The address, when the text is one web address and nothing else.
    nonisolated static func onlyURL(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: { $0.isWhitespace }),
              let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return trimmed
    }

    // MARK: - The outbox

    /// Sends what waits in the outbox: uploads each image once, reads its text, queues its
    /// add_capture (the action queue keeps it through a relaunch and sends it once), then removes
    /// it. Stops at the first upload that cannot reach the server, and tries again next time.
    func drain() async {
        guard let engine, !isDraining else { return }
        isDraining = true
        defer {
            isDraining = false
            waiting = outbox.count
        }
        var queued = 0
        for var entry in outbox.entries() {
            var text = entry.text
            var type = entry.type
            if entry.imageFile != nil {
                if entry.uploadName == nil {
                    guard let data = outbox.imageData(for: entry) else {
                        outbox.remove(entry)
                        continue
                    }
                    do {
                        entry.uploadName = try await engine.upload(data, contentType: "image/jpeg")
                        try? outbox.save(entry)
                    } catch {
                        break
                    }
                }
                if text == nil || text?.isEmpty == true, let data = outbox.imageData(for: entry) {
                    let read = await CaptureCenter.readText(data)
                    if !read.isEmpty { text = read }
                }
                if type == "image" { type = (text?.isEmpty == false) ? "screenshot" : "photo" }
            } else if type == "thought" || type == "text", let raw = text, let url = CaptureCenter.onlyURL(raw) {
                type = "link"
                entry.url = url
                text = nil
            }
            let draft = ActionDraft.addCapture(id: entry.id, type: type, text: text, url: entry.url,
                                               uploadName: entry.uploadName, area: entry.area)
            if engine.enqueueOnly(draft) {
                outbox.remove(entry)
                queued += 1
            }
        }
        if queued > 0 { await engine.syncNow() }
    }

    // MARK: - The undo toast

    /// The queue's answer for an applied action: an add_capture sorted on its own gets the toast.
    func actionApplied(type: String, result: ActionResult) {
        // N7: a capture filed at the "do quietly" level shows no toast (Settings > Activity has it).
        guard type == "add_capture", result.quiet != true, let captureId = result.captureId else { return }
        if result.route == "review" {
            // It could not be sorted on its own: say so, or it looks lost.
            show(CaptureToast(id: CaptureCenter.newId(), captureId: captureId, line: "Saved. Sort it on Today", canUndo: false))
            return
        }
        guard result.undoable == true else { return }
        show(CaptureToast(id: CaptureCenter.newId(), captureId: captureId, line: result.line ?? "Sorted"))
    }

    func show(_ next: CaptureToast) {
        toastToken += 1
        let token = toastToken
        toast = next
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(CaptureCenter.toastSeconds * 1_000_000_000))
            guard let self, self.toastToken == token else { return }
            self.toast = nil
        }
    }

    func undo(_ toast: CaptureToast) {
        Haptics.play(.undo)
        engine?.perform(.undoCapture(toast.captureId))
        if self.toast?.id == toast.id { self.toast = nil }
    }

    func dismissToast() { toast = nil }

    // MARK: - Images

    /// JPEG at most 2000 px on its long side, or nil if the data is not an image.
    nonisolated static func prepare(_ data: Data) -> Data? { CaptureImage.prepare(data) }

    /// The text on a screenshot (Vision, on the phone): lines top to bottom, or "".
    nonisolated static func readText(_ data: Data) async -> String {
        await Task.detached(priority: .utility) { () -> String in
            guard let image = UIImage(data: data), let cg = image.cgImage else { return "" }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return ""
            }
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n")
        }.value
    }
}
