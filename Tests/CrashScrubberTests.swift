import XCTest
import Foundation
import Sentry
@testable import Invictus

// Crash reports carry the trace only: no block titles or any other text from the app.

final class CrashScrubberTests: XCTestCase {
    private let title = "Module A: read chapter 2"

    private func serialized(_ event: Event) -> String {
        let object = event.serialize()
        XCTAssertTrue(JSONSerialization.isValidJSONObject(object))
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else {
            return String(describing: object)
        }
        return text
    }

    private func eventHoldingTheTitle() -> Event {
        let event = Event(level: .fatal)
        event.message = SentryMessage(formatted: "Crashed while showing " + title)
        let exception = Exception(value: "Index out of range in " + title, type: "NSRangeException")
        event.exceptions = [exception]
        let crumb = Breadcrumb(level: .info, category: "ui")
        crumb.message = "Tapped " + title
        event.breadcrumbs = [crumb]
        event.extra = ["block": title]
        event.tags = ["block": title, "release": "0.0.1", "os": "iOS"]
        event.context = ["device": ["model": "iPhone"], "block": ["title": title]]
        return event
    }

    func testTheFixtureEventHoldsTheTitleBeforeScrubbing() {
        XCTAssertTrue(serialized(eventHoldingTheTitle()).contains(title))
    }

    func testScrubRemovesTheTitleEverywhere() {
        let scrubbed = CrashScrubber.scrub(eventHoldingTheTitle())
        let text = serialized(scrubbed)
        XCTAssertFalse(text.contains(title), "the title leaked: \(text)")
        XCTAssertFalse(text.contains("Module A"))
    }

    func testScrubKeepsTheTraceShape() {
        let scrubbed = CrashScrubber.scrub(eventHoldingTheTitle())
        XCTAssertNil(scrubbed.message)
        XCTAssertNil(scrubbed.extra)
        XCTAssertNil(scrubbed.user)
        XCTAssertTrue(scrubbed.breadcrumbs?.isEmpty ?? true)
        XCTAssertEqual(scrubbed.exceptions?.count, 1)
        XCTAssertEqual(scrubbed.exceptions?.first?.type, "NSRangeException")
        XCTAssertEqual(scrubbed.tags ?? [:], ["release": "0.0.1", "os": "iOS"])
        XCTAssertEqual(scrubbed.context.map { Set($0.keys) }, ["device"])
    }

    func testDSNIsReadOnlyWhenSet() {
        XCTAssertNil(CrashReporting.dsn(from: nil))
        XCTAssertNil(CrashReporting.dsn(from: [:]))
        XCTAssertNil(CrashReporting.dsn(from: ["SentryDSN": ""]))
        XCTAssertNil(CrashReporting.dsn(from: ["SentryDSN": "  "]))
        XCTAssertNil(CrashReporting.dsn(from: ["SentryDSN": "$(SENTRY_DSN)"]))
        XCTAssertEqual(CrashReporting.dsn(from: ["SentryDSN": "https://key.example.invalid/1"]),
                       "https://key.example.invalid/1")
    }
}
