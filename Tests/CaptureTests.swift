import SwiftData
import UIKit
import XCTest
@testable import Invictus

/// N6: the outbox, the capture intent's save, the review inbox's decoding, and the outbox
/// draining into the fixture server (an image is uploaded once, a capture is sent once).
@MainActor
final class CaptureTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("CaptureTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeEngine(on server: FixtureServer) throws -> SyncEngine {
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        return SyncEngine(container: try makeContainer(inMemory: true), api: api)
    }

    /// A small invented picture with no text on it.
    private func plainImage() -> Data {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        return image.jpegData(compressionQuality: 0.8) ?? Data()
    }

    // MARK: - The outbox

    func testOutboxKeepsEntriesOldestFirstAndRemovesThemWithTheirImage() throws {
        let outbox = CaptureOutbox(folder: folder)
        let early = Date(timeIntervalSince1970: 1_800_000_000)
        try outbox.add(type: "thought", text: "Second", id: "b", now: early.addingTimeInterval(60))
        let first = try outbox.add(type: "image", image: Data([1, 2, 3]), id: "a", now: early)
        XCTAssertEqual(outbox.entries().map(\.id), ["a", "b"])
        XCTAssertEqual(first.imageFile, "a.jpg")
        XCTAssertEqual(outbox.imageData(for: first), Data([1, 2, 3]))

        var uploaded = first
        uploaded.uploadName = "00000000-0000-0000-0000-000000000001.jpg"
        try outbox.save(uploaded)
        XCTAssertEqual(outbox.entries().first?.uploadName, uploaded.uploadName, "a retry never uploads twice")

        outbox.remove(uploaded)
        XCTAssertEqual(outbox.entries().map(\.id), ["b"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("a.jpg").path))
        XCTAssertEqual(outbox.count, 1)
    }

    func testOutboxSkipsAFileItCannotRead() throws {
        let outbox = CaptureOutbox(folder: folder)
        try outbox.add(type: "thought", text: "Kept", id: "ok")
        try Data("not json".utf8).write(to: folder.appendingPathComponent("broken.json"))
        XCTAssertEqual(outbox.entries().map(\.id), ["ok"])
    }

    func testIntentSaveTrimsAndSkipsEmptyText() throws {
        let outbox = CaptureOutbox(folder: folder)
        XCTAssertNil(try CaptureIntentBridge.save(text: "   ", kind: .thought, outbox: outbox))
        let entry = try XCTUnwrap(try CaptureIntentBridge.save(text: "  Ring the dentist \n", kind: .task, outbox: outbox))
        XCTAssertEqual(entry.type, "task")
        XCTAssertEqual(entry.text, "Ring the dentist")
        XCTAssertEqual(outbox.count, 1)
    }

    func testOnlyURL() {
        XCTAssertEqual(CaptureCenter.onlyURL(" https://example.com/a?b=1 "), "https://example.com/a?b=1")
        XCTAssertNil(CaptureCenter.onlyURL("read https://example.com later"))
        XCTAssertNil(CaptureCenter.onlyURL("example.com"))
        XCTAssertNil(CaptureCenter.onlyURL("ftp://example.com"))
    }

    // MARK: - Decoding

    func testActionResultReadsTheCaptureAnswer() throws {
        let json = """
        {"id":"x","result":"applied","capture_id":"c1","route":"thought","line":"Saved as a thought","undoable":true}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(ActionResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.captureId, "c1")
        XCTAssertEqual(result.line, "Saved as a thought")
        XCTAssertEqual(result.undoable, true)
    }

    func testReviewEntryToleratesMissingFields() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let entry = try decoder.decode(ReviewEntry.self, from: Data(#"{"id": 7, "title": "Old item"}"#.utf8))
        XCTAssertEqual(entry.id, "7")
        XCTAssertEqual(entry.kind, "item")
        XCTAssertEqual(entry.choices, [])
    }

    // MARK: - The undo toast

    func testToastOnlyForASortedAddCapture() {
        let center = CaptureCenter(outbox: CaptureOutbox(folder: folder))
        var result = ActionResult(id: "a", result: "applied", reason: nil)
        result.captureId = "c1"
        result.line = "In the review inbox"
        result.undoable = false
        center.actionApplied(type: "add_capture", result: result)
        XCTAssertNil(center.toast, "a capture waiting for him has nothing to undo")

        result.undoable = true
        result.line = "Saved as a thought"
        center.actionApplied(type: "add_pick", result: result)
        XCTAssertNil(center.toast)
        center.actionApplied(type: "add_capture", result: result)
        XCTAssertEqual(center.toast?.captureId, "c1")
        XCTAssertEqual(center.toast?.line, "Saved as a thought")
    }

    // MARK: - Draining into the fixture server

    func testDrainSendsEachCaptureOnceAndUploadsTheImageOnce() async throws {
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        let outbox = CaptureOutbox(folder: folder)
        let link = try outbox.add(type: "thought", text: "https://example.com/article")
        let photo = try outbox.add(type: "image", image: try XCTUnwrap(CaptureImage.prepare(plainImage())))
        let center = CaptureCenter(outbox: outbox)
        XCTAssertEqual(center.waiting, 2)

        await center.drain()
        XCTAssertEqual(server.uploadsReceived, 0, "not paired yet, nothing sent")
        XCTAssertEqual(outbox.count, 2, "and nothing lost")

        center.engine = engine
        await center.drain()
        await engine.syncNow(force: true)
        XCTAssertEqual(outbox.count, 0)
        XCTAssertEqual(center.waiting, 0)
        XCTAssertEqual(server.uploadsReceived, 1)
        XCTAssertEqual(server.capture(id: link.id)?["type"] as? String, "link")
        XCTAssertEqual(server.capture(id: link.id)?["route"] as? String, "summary")
        XCTAssertEqual(server.capture(id: photo.id)?["type"] as? String, "photo", "no text on it, so a photo")

        await center.drain()
        await engine.syncNow(force: true)
        XCTAssertEqual(server.uploadsReceived, 1, "a drained capture is not sent again")
    }

    func testImageIsPreparedAsAJPEGNoLongerThanTheLimit() throws {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500))
        }
        let data = try XCTUnwrap(CaptureImage.prepare(try XCTUnwrap(big.pngData())))
        let image = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(image.size.width, 2000)
        XCTAssertEqual(image.size.height, 1000)
    }

    // MARK: - Testers, 5 Dec: Undo brought a summarised capture back without its summary

    func testUndoPutsASummarisedCaptureBackWithItsSummaryInItsPlace() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let container = try makeContainer(inMemory: true)
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: container, api: api)
        func inbox() throws -> [ReviewEntry] {
            NightPayload.fromCache(try SyncState.current(in: container.mainContext).nightJSON).reviewItems
        }
        await engine.syncNow()
        let before = try inbox()
        let index = try XCTUnwrap(before.firstIndex { $0.id == "rvc-cap-seed-3" })
        let item = before[index]
        XCTAssertNotNil(item.summary)

        // File it by hand, then a capture after it arrives, then Undo.
        _ = try engine.queue.enqueue(.reviewCapture("cap-seed-3", choice: "task", area: "Free time"))
        _ = try engine.queue.enqueue(.addCapture(id: "cap-later", type: "text", text: "Something that needs him"))
        await engine.syncNow(force: true)
        XCTAssertFalse(try inbox().contains { $0.id == "rvc-cap-seed-3" })
        _ = try engine.queue.enqueue(.undoCapture("cap-seed-3"))
        await engine.syncNow(force: true)

        let after = try inbox()
        let back = try XCTUnwrap(after.first { $0.id == "rvc-cap-seed-3" })
        XCTAssertEqual(back.summary, item.summary, "the summary comes back with it")
        XCTAssertEqual(back.line, item.line)
        XCTAssertEqual(back.choices, item.choices)
        XCTAssertEqual(back.suggestion, item.suggestion)
        XCTAssertEqual(after.firstIndex { $0.id == "rvc-cap-seed-3" }, index, "and in the place it had")
    }

    func testASummarysSuggestionHasAMatchingButton() {
        func item(_ suggestion: String?, choices: [String] = ["task", "thought", "quote", "event", "keep", "bin"]) -> ReviewEntry {
            ReviewEntry(id: "rvc-1", kind: ReviewEntry.kindCapture, title: "t", line: "l", choices: choices,
                        captureId: "c1", suggestion: suggestion, summary: "## What it is")
        }
        // "Suggests Sources" leads with the choice that files a note in Sources, named the same.
        XCTAssertEqual(ReviewChoiceRule.suggested(item("source")), "quote")
        XCTAssertEqual(ReviewChoiceRule.label("quote", summarised: true), "Sources")
        XCTAssertEqual(ReviewChoiceRule.label("thought", summarised: true), "Fleeting")
        XCTAssertEqual(ReviewChoiceRule.label("quote", summarised: false), "Quote")
        XCTAssertEqual(ReviewChoiceRule.suggested(item("bin")), "bin")
        XCTAssertNil(ReviewChoiceRule.suggested(item("board")), "no choice files to a board")
        XCTAssertNil(ReviewChoiceRule.suggested(item("review")))
        XCTAssertNil(ReviewChoiceRule.suggested(item(nil)))
    }

    func testTheEventSheetOpensOnTheDayAndTimeTheCaptureNames() throws {
        let json = """
        {"id":"rvc-1","kind":"capture","title":"https://example.com/fair","line":"Summarised","choices":["event","bin"],
         "capture_id":"c1","summary":"## Dated","summary_title":"Demo careers fair",
         "event":{"date":"2026-12-16","start":"13:00","end":"17:00"}}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let item = try decoder.decode(ReviewEntry.self, from: Data(json.utf8))
        XCTAssertEqual(item.event, ReviewEventHint(date: "2026-12-16", start: "13:00", end: "17:00"))
        let now = try XCTUnwrap(DayKey.date(day: "2026-12-05", hour: 20, minute: 0))
        XCTAssertEqual(ReviewEventSheet.firstMoment(item, now: now), DayKey.date(day: "2026-12-16", hour: 13, minute: 0))
        // No day in the capture: tomorrow, as before.
        let plain = ReviewEntry(id: "rvc-2", kind: ReviewEntry.kindCapture, title: "t", line: "l", choices: ["event"])
        XCTAssertNil(plain.event)
        XCTAssertGreaterThan(ReviewEventSheet.firstMoment(plain, now: now), now)
    }
}
