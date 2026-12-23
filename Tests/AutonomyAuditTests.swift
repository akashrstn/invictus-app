import UIKit
import XCTest
@testable import Invictus

/// N7: autonomy levels, the audit page as the server sends it, the summary in the review inbox,
/// and images kept under 1 MB for the summariser.
final class AutonomyAuditTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }

    /// Meal photos have no row: the level changes nothing for them on the server.
    func testEveryCaptureTypeHasARowAndTheServersDefault() {
        let types = AutonomyType.all.map(\.type)
        XCTAssertEqual(Set(types), ["link", "screenshot", "photo", "video", "text", "thought", "quote", "task"])
        let defaults = Dictionary(uniqueKeysWithValues: AutonomyType.all.map { ($0.type, $0.defaultLevel) })
        XCTAssertEqual(defaults["link"], "ask")
        XCTAssertEqual(defaults["video"], "ask")
        XCTAssertEqual(defaults["text"], "mixed")
        XCTAssertEqual(defaults["thought"], "tell")
        XCTAssertEqual(AutonomyType.all.first { $0.type == "link" }?.settingKey, "autonomy:link")
    }

    func testStoredLevelReadsOnlyTheThreeValues() {
        XCTAssertEqual(AutonomyType.stored("quiet"), .quiet)
        XCTAssertEqual(AutonomyType.stored(" Ask "), .ask)
        XCTAssertNil(AutonomyType.stored("sometimes"))
        XCTAssertNil(AutonomyType.stored(nil))
    }

    func testAuditPageDecodesAndOffersOnlyACaptureUndo() throws {
        let json = """
        {"rows": [
          {"id": "a2#audit", "at": "2026-12-07T21:14:00.000Z", "who": "Invictus", "line": "Saved as a thought",
           "detail": "Maybe the method", "undo": {"type": "undo_capture", "data": {"capture_id": "cap-7"}}},
          {"id": "a1", "at": "2026-12-06T10:00:00.000Z", "who": "You", "line": "Replanned from now", "detail": null,
           "undo": {"type": "something_else", "data": {"x": "y"}}}
        ], "more": true, "before": "2026-12-06T10:00:00.000Z", "server_time": "2026-12-07T21:20:00.000Z"}
        """
        let page = try decoder().decode(AuditPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.rows.map(\.id), ["a2#audit", "a1"])
        XCTAssertEqual(page.rows[0].undoCaptureId, "cap-7")
        XCTAssertNil(page.rows[1].undoCaptureId)
        XCTAssertTrue(page.more)
        XCTAssertEqual(page.before, "2026-12-06T10:00:00.000Z")
        XCTAssertEqual(page.rows[0].when, "Mon 7 Dec, 21:14")
    }

    func testFixtureServerAnswersTheAuditPage() async throws {
        let server = FixtureServer()
        let pairing = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { nil })
        let token = try await pairing.pair(code: FixtureServer.pairingCode, deviceName: "test").token
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let page = try await api.audit()
        XCTAssertEqual(page.rows.first?.id, "audit-seed-3")
        XCTAssertEqual(page.rows.first { $0.id == "audit-seed-2" }?.undoCaptureId, "cap-seed-2")
    }

    func testAQuietResultDecodes() throws {
        let json = #"{"id": "x", "result": "applied", "capture_id": "c", "route": "thought", "undoable": true, "quiet": true}"#
        let result = try decoder().decode(ActionResult.self, from: Data(json.utf8))
        XCTAssertEqual(result.quiet, true)
    }

    func testReviewEntryCarriesItsSummary() throws {
        let json = """
        {"id": "rvc-c1", "kind": "capture", "title": "https://example.com", "line": "Summarised",
         "choices": ["task", "keep", "bin"], "capture_id": "c1", "suggestion": "task",
         "summary": "## What it is\\nA demo.\\n\\n## Dated\\nNothing dated.", "summary_title": "Demo", "summary_read": "full"}
        """
        let entry = try decoder().decode(ReviewEntry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.summaryTitle, "Demo")
        let lines = SummaryPreview.lines(entry.summary ?? "")
        XCTAssertEqual(lines.map(\.text), ["What it is", "A demo.", "Dated", "Nothing dated."])
        XCTAssertEqual(lines.map(\.heading), [true, false, true, false])
    }

    func testANoisyPhotoIsMadeUnderOneMegabyte() throws {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        var rng = SystemRandomNumberGenerator()
        let noisy = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1800), format: format).image { context in
            for x in stride(from: 0, to: 2400, by: 8) {
                for y in stride(from: 0, to: 1800, by: 8) {
                    UIColor(red: .random(in: 0...1, using: &rng), green: .random(in: 0...1, using: &rng),
                            blue: .random(in: 0...1, using: &rng), alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 8, height: 8))
                }
            }
        }
        let data = try XCTUnwrap(CaptureImage.prepare(try XCTUnwrap(noisy.pngData())))
        XCTAssertLessThan(data.count, CaptureImage.maxBytes)
        XCTAssertNotNil(UIImage(data: data))
    }
}
