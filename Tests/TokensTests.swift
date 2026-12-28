import XCTest
import SwiftUI
@testable import Invictus

// Checks the generated Sources/Design/Tokens.swift against Design/tokens.json.
// Design/ is added to the test target as a folder reference (project.yml), so the
// file lands at "Design/tokens.json" inside the bundle, out of sight of the
// fixtures scan in FixturesTests (it only looks at Fixtures/ and the bundle root).
final class TokensTests: XCTestCase {
    private var json: [String: Any] = [:]

    override func setUpWithError() throws {
        let bundle = Bundle(for: TokensTests.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "tokens", withExtension: "json", subdirectory: "Design"),
            "Design/tokens.json is not in the test bundle")
        let data = try Data(contentsOf: url)
        json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// The "$value" at a dotted path such as "color.area.education".
    private func value(_ path: String, file: StaticString = #filePath, line: UInt = #line) throws -> Any {
        var node: Any = json
        for key in path.split(separator: ".") {
            let dict = try XCTUnwrap(node as? [String: Any], "\(path): not an object", file: file, line: line)
            node = try XCTUnwrap(dict[String(key)], "\(path): no \(key)", file: file, line: line)
        }
        let leaf = try XCTUnwrap(node as? [String: Any], "\(path): not a token", file: file, line: line)
        return try XCTUnwrap(leaf["$value"], "\(path): no $value", file: file, line: line)
    }

    private func hex(_ path: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        try XCTUnwrap(try value(path, file: file, line: line) as? String, path, file: file, line: line)
    }

    /// "17px" -> 17
    private func points(_ path: String, file: StaticString = #filePath, line: UInt = #line) throws -> CGFloat {
        let text = try XCTUnwrap(try value(path, file: file, line: line) as? String, path, file: file, line: line)
        XCTAssertTrue(text.hasSuffix("px"), "\(path): \(text)", file: file, line: line)
        let number = try XCTUnwrap(Double(text.dropLast(2)), "\(path): \(text)", file: file, line: line)
        return CGFloat(number)
    }

    func testAreaColours() throws {
        XCTAssertEqual(Tokens.Hex.education, try hex("color.area.education"))
        XCTAssertEqual(Tokens.Hex.faith, try hex("color.area.faith"))
        XCTAssertEqual(Tokens.Hex.interests, try hex("color.area.interests"))
        XCTAssertEqual(Tokens.Hex.free, try hex("color.area.free"))
        XCTAssertEqual(Tokens.Hex.education, "#3FAFF3")
    }

    func testPaletteColours() throws {
        XCTAssertEqual(Tokens.Hex.darkPaper, try hex("color.dark.paper"))
        XCTAssertEqual(Tokens.Hex.lightInk, try hex("color.light.ink"))
        // References are resolved: the dark button label is the dark paper.
        XCTAssertEqual(Tokens.Hex.darkButtonInk, try hex("color.dark.paper"))
        XCTAssertEqual(Tokens.Hex.gymOn, try hex("color.light.ink"))
    }

    func testOnChipFromBuild() throws {
        let ext = try XCTUnwrap(json["$extensions"] as? [String: Any])
        let built = try XCTUnwrap(ext["invictus.built"] as? [String: Any])
        let onChip = try XCTUnwrap(built["on-chip"] as? [String: String])
        XCTAssertEqual(Tokens.Hex.onEducation, onChip["education"])
        XCTAssertEqual(Tokens.Hex.onInterests, onChip["interests"])
    }

    func testDimensions() throws {
        XCTAssertEqual(Tokens.Text.md, try points("text.md"))
        XCTAssertEqual(Tokens.Text.md, 17)
        XCTAssertEqual(Tokens.Text.hero, 50)
        XCTAssertEqual(Tokens.Space.s4, try points("space.4"))
        XCTAssertEqual(Tokens.Space.s4, 16)
        XCTAssertEqual(Tokens.Radius.card, try points("radius.card"))
        XCTAssertEqual(Tokens.Radius.card, 24)
        XCTAssertEqual(Tokens.Size.tabbar, try points("size.tabbar"))
        XCTAssertEqual(Tokens.Size.tabbar, 62)
        XCTAssertEqual(Tokens.Duration.short, 0.22, accuracy: 0.0001)
    }

    func testPaletteForScheme() {
        XCTAssertEqual(Tokens.Palette.for(.dark).paper, Tokens.Palette.dark.paper)
        XCTAssertEqual(Tokens.Palette.for(.light).ink, Tokens.Palette.light.ink)
    }

    func testHexParsing() throws {
        let rgb = try XCTUnwrap(Color.rgbComponents(hex: "#E8175D"))
        XCTAssertEqual(rgb.red, 232.0 / 255, accuracy: 0.0001)
        XCTAssertEqual(rgb.green, 23.0 / 255, accuracy: 0.0001)
        XCTAssertEqual(rgb.blue, 93.0 / 255, accuracy: 0.0001)
        XCTAssertNil(Color.rgbComponents(hex: "#E8175"))
        XCTAssertNil(Color.rgbComponents(hex: "nothex"))
    }

    /// Every text colour on its fill reaches 4.5:1 (WCAG, normal size).
    func testTextOnFillsReachesFourAndAHalf() throws {
        func luminance(_ hex: String) throws -> Double {
            let c = try XCTUnwrap(Color.rgbComponents(hex: hex))
            func f(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(c.red) + 0.7152 * f(c.green) + 0.0722 * f(c.blue)
        }
        func ratio(_ a: String, _ b: String) throws -> Double {
            let la = try luminance(a), lb = try luminance(b)
            return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
        }
        let H = Tokens.Hex.self
        let pairs: [(String, String, String)] = [
            ("on education", H.onEducation, H.education), ("on faith", H.onFaith, H.faith),
            ("on interests", H.onInterests, H.interests), ("on free", H.onFree, H.free),
            ("on adventures", H.onAdventures, H.adventures), ("on applications", H.onApplications, H.applications),
            ("light ink", H.lightInk, H.lightPaper), ("light muted on card", H.lightMuted, H.lightPaper3),
            ("light ink on neutral", H.lightInk, H.lightNeutral), ("light button", H.lightButtonInk, H.lightButton),
            ("dark ink", H.darkInk, H.darkPaper), ("dark muted on card", H.darkMuted, H.darkPaper3),
            ("dark ink on neutral", H.darkInk, H.darkNeutral), ("dark button", H.darkButtonInk, H.darkButton),
            ("dark warning text", H.warningDark, H.darkPaper3), ("light warning text", H.warning, H.lightPaper),
        ]
        for (name, text, fill) in pairs {
            XCTAssertGreaterThanOrEqual(try ratio(text, fill), 4.5, name)
        }
    }

    /// His pick, 6 Dec: the floating + goes while the screen scrolls down and returns on a scroll up.
    func testThePlusHidesOnAScrollDownAndReturnsOnAScrollUp() {
        var state = (hidden: false, anchor: CGFloat(0))
        func move(to offset: CGFloat) { state = PlusHideRule.step(hidden: state.hidden, anchor: state.anchor, offset: offset) }
        move(to: 8)
        XCTAssertFalse(state.hidden, "a small nudge leaves it")
        move(to: 40)
        XCTAssertTrue(state.hidden)
        move(to: 300)
        XCTAssertTrue(state.hidden)
        move(to: 295)
        XCTAssertTrue(state.hidden, "a small move back leaves it away")
        move(to: 280)
        XCTAssertFalse(state.hidden)
        move(to: 290)
        XCTAssertFalse(state.hidden, "measured from the lowest point of the move up")
        move(to: 300)
        XCTAssertTrue(state.hidden)
        move(to: 0)
        XCTAssertFalse(state.hidden, "always there at the top")
    }
}
