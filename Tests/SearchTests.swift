import XCTest
@testable import Invictus

/// N16: the search and Stuck list helpers, and the fixture server's answers to both routes.
final class SearchTests: XCTestCase {
    func testSnippetMarksAndPlainText() {
        XCTAssertEqual(SearchText.plain("the [coefficient] of\nperformance"), "the coefficient of performance")
        let marked = SearchText.marked("a [word] here")
        XCTAssertEqual(String(marked.characters), "a word here")
    }

    func testShortDay() {
        XCTAssertEqual(SearchText.shortDay("2026-11-06"), "6 Nov")
        XCTAssertEqual(SearchText.shortDay("2026-12-04T09:15:00.000Z"), "4 Dec")
        XCTAssertEqual(SearchText.shortDay(nil), "")
    }

    func testStuckSinceInLondonTime() {
        XCTAssertEqual(StuckListView.since("2026-12-03T08:05:00.000Z"), "Thu 3 Dec, 08:05")
        XCTAssertEqual(StuckListView.since("2026-07-01T08:05:00Z"), "Wed 1 Jul, 09:05")
        XCTAssertEqual(StuckListView.since("not a time"), "not a time")
    }

    func testFixtureSearchFindsTheMonthOldCaptureAndRefusesNoWord() {
        let fixture = FixtureSearch()
        let (status, body) = fixture.search("coefficient")
        XCTAssertEqual(status, 200)
        let captures = body["captures"] as? [[String: Any]] ?? []
        XCTAssertEqual(captures.compactMap { $0["id"] as? String }, ["cap-fixture-old"])
        XCTAssertEqual(fixture.search(" ?").0, 400)
    }

    func testFixtureClearStuck() {
        let fixture = FixtureSearch()
        XCTAssertEqual(fixture.openCount, 2)
        XCTAssertNil(fixture.clear(["stuck_id": "stuck-fixture-1"]))
        XCTAssertEqual(fixture.clear(["stuck_id": "stuck-fixture-1"]), "no such stuck item")
        XCTAssertEqual(fixture.clear([:]), "missing stuck_id")
        XCTAssertEqual(fixture.openCount, 1)
    }

    func testSearchResponseDecodes() throws {
        let json = """
        {"q":"heat","captures":[{"id":"c1","title":"T","day":"2026-11-06","snippet":"[heat]"}],
         "notes":[{"path":"a/b.md","title":"b","day":"2026-12-01","snippet":"x","link":"obsidian://open?vault=Demo&file=a%2Fb"}],
         "server_time":"2026-12-04T09:00:00.000Z"}
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let found = try decoder.decode(SearchResponse.self, from: json)
        XCTAssertEqual(found.captures.first?.id, "c1")
        XCTAssertEqual(found.notes.first?.id, "a/b.md")
        let stuck = try decoder.decode(StuckResponse.self, from: """
        {"stuck":[{"id":"s1","what":"w","where_path":"p","since":"2026-12-03T08:05:00.000Z","last_error":null}]}
        """.data(using: .utf8)!)
        XCTAssertEqual(stuck.stuck.first?.wherePath, "p")
    }
}
