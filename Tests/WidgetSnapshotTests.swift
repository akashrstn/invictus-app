import XCTest
import SwiftData
@testable import Invictus

/// The home screen widget's data: the current and next block picked from the day at a moment,
/// written as JSON and read back.
@MainActor
final class WidgetSnapshotTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Int) -> Date { base.addingTimeInterval(TimeInterval(minutes * 60)) }

    private func item(_ title: String, _ from: Int, _ to: Int, hex: String = "#E3175B",
                      step: String? = nil) -> WidgetSnapshot.Item {
        WidgetSnapshot.Item(title: title, start: at(from), end: at(to), areaHex: hex, firstStep: step)
    }

    private var day: [WidgetSnapshot.Item] {
        [
            item("Porridge", 0, 30, hex: "#A39B92"),
            item("Module A: read chapter 2", 60, 150, step: "Open the book at page 31"),
            item("Shift at Example Cafe", 180, 480, hex: "#A39B92"),
        ]
    }

    func testCurrentAndNextDuringABlock() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(90))
        XCTAssertEqual(snapshot.current?.title, "Module A: read chapter 2")
        XCTAssertEqual(snapshot.current?.firstStep, "Open the book at page 31")
        XCTAssertEqual(snapshot.next?.title, "Shift at Example Cafe")
        XCTAssertEqual(snapshot.writtenAt, at(90))
    }

    /// Written at 00:10 (porridge on), the snapshot still knows the shift once Module A is over:
    /// the widget no longer goes blank after the next block ends.
    func testTheWholeDayStaysKnownLongAfterWriting() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(10))
        let shown = snapshot.shown(at: at(200))
        XCTAssertEqual(shown.now?.title, "Shift at Example Cafe")
        XCTAssertNil(shown.next)
        XCTAssertEqual(snapshot.shown(at: at(160)).next?.title, "Shift at Example Cafe")
        XCTAssertTrue(snapshot.changeDates(after: at(10)).contains(at(480)))
    }

    func testNothingCurrentInAGap() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(40))
        XCTAssertNil(snapshot.current)
        XCTAssertEqual(snapshot.next?.title, "Module A: read chapter 2")
    }

    func testTheOrderGivenDoesNotMatter() {
        let snapshot = WidgetSnapshot.make(items: day.reversed(), at: at(10))
        XCTAssertEqual(snapshot.current?.title, "Porridge")
        XCTAssertEqual(snapshot.next?.title, "Module A: read chapter 2")
    }

    func testAfterTheLastBlock() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(500))
        XCTAssertNil(snapshot.current)
        XCTAssertNil(snapshot.next)
    }

    func testAnEndIsNotCurrent() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(150))
        XCTAssertNil(snapshot.current)
        XCTAssertEqual(snapshot.next?.title, "Shift at Example Cafe")
    }

    /// The widget redraws at later moments from the same snapshot: the next block becomes now.
    func testWhatTheWidgetShowsLater() {
        let snapshot = WidgetSnapshot.make(items: day, at: at(90))
        let later = snapshot.shown(at: at(200))
        XCTAssertEqual(later.now?.title, "Shift at Example Cafe")
        XCTAssertNil(later.next)
        let same = snapshot.shown(at: at(100))
        XCTAssertEqual(same.now?.title, "Module A: read chapter 2")
        XCTAssertEqual(same.next?.title, "Shift at Example Cafe")
        XCTAssertEqual(snapshot.changeDates(after: at(90)), [at(150), at(180), at(480)])
    }

    func testJSONRoundTripThroughAFile() throws {
        let snapshot = WidgetSnapshot.make(items: day, at: at(90))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(WidgetSnapshotStore.fileName)
        XCTAssertTrue(WidgetSnapshotStore.write(snapshot, to: file))
        XCTAssertEqual(WidgetSnapshotStore.read(from: file), snapshot)
        XCTAssertNil(WidgetSnapshotStore.read(from: folder.appendingPathComponent("missing.json")))
    }

    func testBlocksToItemsSkipFinishedAndKeepTomorrow() throws {
        let blocks = [
            Block(id: "1", day: "2027-01-12", startAt: "2027-01-12T07:00:00Z", endAt: "2027-01-12T07:30:00Z",
                  title: "Porridge", kind: "health", linkType: "recipe", state: "done"),
            Block(id: "2", day: "2027-01-12", startAt: "2027-01-12T08:00:00Z", endAt: "2027-01-12T09:30:00Z",
                  title: "Module A: read chapter 2", kind: "study", firstStep: "Open the book at page 31"),
            Block(id: "3", day: "2027-01-12", startAt: "2027-01-12T10:00:00Z", endAt: "2027-01-12T15:00:00Z",
                  title: "Shift at Example Cafe", kind: "fixed", state: "not_needed"),
            Block(id: "4", day: "2027-01-12", startAt: "bad", endAt: "bad", title: "No times", kind: "free"),
            Block(id: "5", day: "2027-01-13", startAt: "2027-01-13T08:00:00Z", endAt: "2027-01-13T09:00:00Z",
                  title: "Tomorrow", kind: "life"),
        ]
        let items = WidgetSync.items(from: blocks)
        XCTAssertEqual(items.map { $0.title }, ["Module A: read chapter 2", "Tomorrow"])
        XCTAssertEqual(items.first?.areaHex, "#E3175B")
        XCTAssertEqual(items.first?.firstStep, "Open the book at page 31")

        // Written this evening and never again: tomorrow morning is still right.
        let evening = try XCTUnwrap(ISOTime.parse("2027-01-12T21:00:00Z"))
        let morning = try XCTUnwrap(ISOTime.parse("2027-01-13T08:10:00Z"))
        let snapshot = WidgetSnapshot.make(items: items, at: evening)
        XCTAssertNil(snapshot.current)
        XCTAssertEqual(snapshot.next?.title, "Tomorrow")
        XCTAssertEqual(snapshot.later?.map { $0.title }, ["Tomorrow"], "today's past blocks are left out")
        XCTAssertEqual(snapshot.shown(at: morning).now?.title, "Tomorrow")
    }
}
