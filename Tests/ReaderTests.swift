import XCTest
@testable import Invictus

/// The in-app note reader (6 Dec 2026): decoding the server's blocks, links, and the fixture route.
final class ReaderTests: XCTestCase {
    func testDecodesServerBlocks() throws {
        let json = """
        {"path":"04 - Library/General/Mass and confession times.md","title":"Mass and confession times",
         "folder":"04 - Library/General","modified":"2026-12-01T10:00:00.000Z","link":"obsidian://open?vault=Invictus&file=x",
         "properties":[["tags","church"]],
         "blocks":[{"type":"heading","level":1,"text":"Mass times"},
                   {"type":"list","ordered":false,"items":[{"indent":0,"text":"todo","checked":false},{"indent":1,"text":"plain","checked":null}]},
                   {"type":"callout","kind":"tip","title":"Note","blocks":[{"type":"paragraph","text":"inside"}]},
                   {"type":"table","header":["a","b"],"rows":[["1","2"]]},
                   {"type":"query","lang":"dataview","text":"LIST"}]}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let doc = try decoder.decode(NoteDoc.self, from: Data(json.utf8))
        XCTAssertEqual(doc.blocks.map(\.type), ["heading", "list", "callout", "table", "query"])
        XCTAssertEqual(doc.blocks[1].items?.map(\.checked), [false, nil])
        XCTAssertEqual(doc.blocks[2].blocks?.first?.text, "inside")
        XCTAssertEqual(doc.properties, [["tags", "church"]])
    }

    func testReaderLinksAndBreadcrumb() {
        XCTAssertEqual(NoteText.target(of: URL(string: "invictus-note:AI%20OS%2F6%20Data%2FCalendar")!), "AI OS/6 Data/Calendar")
        XCTAssertNil(NoteText.target(of: URL(string: "https://example.com")!))
        XCTAssertEqual(NoteText.breadcrumb("05 - Uni/Year 3/MECH0026 - Elasticity"), "Uni › Year 3 › MECH0026 - Elasticity")
        XCTAssertEqual(String(NoteText.inline("**bold** and [x](invictus-note:X)").characters), "bold and x")
        XCTAssertEqual(NoteText.queryLabel("base"), "Bases table")
    }

    func testFixtureNoteByPathAndByLink() {
        let fixture = FixtureSearch()
        let (status, body) = fixture.note(path: "03 - Projects/Demo/Reading plan.md", link: nil)
        XCTAssertEqual(status, 200)
        XCTAssertEqual(body["title"] as? String, "Reading plan")
        XCTAssertEqual(fixture.note(path: nil, link: "thermodynamics").0, 200)
        XCTAssertEqual(fixture.note(path: "nope.md", link: nil).0, 404)
    }
}
