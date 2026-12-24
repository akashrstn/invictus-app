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

    /// What was typed and not saved outlives the sheet and the app, and is never sent as a capture.
    func testTypedTextIsKeptUntilItIsSaved() {
        let outbox = CaptureOutbox(folder: folder)
        let center = CaptureCenter(outbox: outbox)
        XCTAssertEqual(center.unsent, "")
        center.unsent = "Ask about the lab\nand the \u{201C}late\u{201D} mark"
        center.saveUnsent()
        XCTAssertEqual(CaptureCenter(outbox: outbox).unsent, "Ask about the lab\nand the \u{201C}late\u{201D} mark")
        XCTAssertEqual(outbox.count, 0)
        center.unsent = "  "
        center.saveUnsent()
        XCTAssertEqual(CaptureCenter(outbox: outbox).unsent, "")
    }

    func testAPhotoSaysWhenItCouldNotBeKeptAndWhenItWaits() async throws {
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        let outbox = CaptureOutbox(folder: folder)
        let center = CaptureCenter(outbox: outbox)
        center.engine = engine
        XCTAssertFalse(center.addImage(Data("not a picture".utf8), fromCamera: false))
        XCTAssertEqual(outbox.count, 0)

        server.goOffline()
        XCTAssertTrue(center.addImage(plainImage(), fromCamera: true))
        XCTAssertEqual(center.waiting, 1)
        for _ in 0..<200 where center.toast == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(center.toast?.line, CaptureCenter.keptLine)
        XCTAssertEqual(center.toast?.canUndo, false)
        center.dismissToast()
        // Said once, not at every later try.
        await center.drain()
        XCTAssertNil(center.toast)
        XCTAssertEqual(outbox.count, 1)

        server.goOnline()
        await center.drain()
        XCTAssertEqual(outbox.count, 0)
        XCTAssertEqual(server.uploadsReceived, 1)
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

    // MARK: - Straight onto a day

    private func tomorrow(_ hour: Int, _ minute: Int, on server: FixtureServer) throws -> Date {
        try XCTUnwrap(DayKey.date(day: DayKey.key(server.todayKey, addingDays: 1), hour: hour, minute: minute))
    }

    private func block(_ id: String, in engine: SyncEngine) throws -> Block? {
        try engine.container.mainContext.fetch(FetchDescriptor<Block>()).first { $0.id == id }
    }

    private func task(_ id: String, in engine: SyncEngine) throws -> PlannerTask? {
        try engine.container.mainContext.fetch(FetchDescriptor<PlannerTask>()).first { $0.id == id }
    }

    func testATaskGoesOntoTheDayAndUndoTakesItOffBoth() async throws {
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        await engine.syncNow()
        let start = try tomorrow(14, 30, on: server)
        let added = try XCTUnwrap(engine.addToDay(title: "Call mum", area: nil, start: start, minutes: 20))
        // On the phone at once.
        let shown = try XCTUnwrap(try block(added.blockId, in: engine))
        XCTAssertEqual(shown.title, "Call mum")
        XCTAssertEqual(shown.start, start)
        XCTAssertEqual(shown.minutes, 20)

        await engine.syncNow(force: true)
        XCTAssertEqual(server.blockState(id: added.blockId), "planned")
        XCTAssertEqual(try task(added.taskId, in: engine)?.anchor, "14:30")

        engine.takeBack(added)
        XCTAssertEqual(try block(added.blockId, in: engine)?.state, Block.stateNotNeeded)
        await engine.syncNow(force: true)
        XCTAssertEqual(server.blockState(id: added.blockId), "not_needed")
        XCTAssertNil(try task(added.taskId, in: engine))
        XCTAssertNil(engine.notice)
    }

    func testUndoBeforeAnythingWasSent() async throws {
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        let added = try XCTUnwrap(engine.addToDay(title: "Call mum", area: "Free time",
                                                  start: try tomorrow(14, 30, on: server), minutes: 20))
        engine.takeBack(added)
        await engine.syncNow(force: true)
        XCTAssertEqual(server.blockState(id: added.blockId), "not_needed")
        XCTAssertNil(try task(added.taskId, in: engine))
        XCTAssertNil(engine.notice)
    }

    func testTheSameNameTwiceOnADayStaysOnTheToDoList() async throws {
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        await engine.syncNow()
        let first = try tomorrow(14, 30, on: server), second = try tomorrow(16, 0, on: server)
        _ = engine.addToDay(title: "Call mum", area: nil, start: first, minutes: 20)
        let day = DayKey.key(for: first)
        let blocks = try engine.container.mainContext.fetch(FetchDescriptor<Block>())
        XCTAssertTrue(QuickWhen.isOn(blocks, title: "Call mum", day: day), "so the sheet says it before he adds it")
        XCTAssertFalse(QuickWhen.isOn(blocks, title: "Call mum", day: server.todayKey))

        let again = try XCTUnwrap(engine.addToDay(title: "Call mum", area: nil, start: second, minutes: 20))
        await engine.syncNow(force: true)
        XCTAssertNil(try block(again.blockId, in: engine))
        XCTAssertNotNil(try task(again.taskId, in: engine))
        XCTAssertEqual(engine.notice, "'Call mum' has had a time before, so it wasn't added again. It's still on your to-do list.")
    }

    func testANewBlockKeepsOffATickedOneButAMoveDoesNot() throws {
        let day = "2027-01-12"
        func at(_ hour: Int) throws -> Date { try XCTUnwrap(DayKey.date(day: day, hour: hour, minute: 0)) }
        func made(_ id: String, _ from: Int, _ to: Int, _ state: String) throws -> Block {
            Block(id: id, day: day, startAt: ISOTime.string(from: try at(from)), endAt: ISOTime.string(from: try at(to)),
                  title: id, kind: "study", state: state)
        }
        let blocks = [try made("done", 10, 12, Block.stateDone), try made("off", 12, 13, Block.stateNotNeeded)]
        XCTAssertEqual(QuickWhen.next.start(minutes: 30, picked: try at(11), blocks: blocks, today: day, now: try at(11)), try at(12))
        XCTAssertTrue(QuickWhen.busy(blocks, day: day).isEmpty)
    }

    func testATaskWithNoTimeIsSentJustAsHeTypedIt() throws {
        let engine = try makeEngine(on: FixtureServer())
        let center = CaptureCenter(outbox: CaptureOutbox(folder: folder))
        center.engine = engine
        center.add(kind: .task, text: " gym kit 5pm ", area: nil)
        let sent = try XCTUnwrap(try engine.queue.pending().last)
        XCTAssertEqual(sent.type, "add_capture")
        XCTAssertEqual(sent.dataObject["type"] as? String, "task")
        XCTAssertEqual(sent.dataObject["text"] as? String, "gym kit 5pm")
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

    // MARK: - What he has sorted stays out of the list and its count

    func testSortedItemsStayAwayUntilTheServersListKnows() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let container = try makeContainer(inMemory: true)
        let engine = SyncEngine(container: container, api: api)
        await engine.syncNow()
        let all = engine.toSort.map(\.id)
        XCTAssertEqual(all, engine.night.reviewItems.map(\.id))
        XCTAssertTrue(all.contains("rvc-cap-seed-1") && all.contains("draft-cmoda-04"))
        XCTAssertTrue(engine.sortedAlone.contains { $0.id == "cap-seed-2" })

        try engine.queue.enqueue(.reviewCapture("cap-seed-1", choice: "bin"))
        try engine.queue.enqueue(.approveDraft("draft-cmoda-04", choice: "approve"))
        try engine.queue.enqueue(.undoCapture("cap-seed-2"))
        let left = all.filter { $0 != "rvc-cap-seed-1" && $0 != "draft-cmoda-04" }
        XCTAssertEqual(engine.toSort.map(\.id), left)
        XCTAssertFalse(engine.sortedAlone.contains { $0.id == "cap-seed-2" })
        // The queue is on disk, so the same after a relaunch.
        XCTAssertEqual(SyncEngine(container: container, api: api).toSort.map(\.id), left)

        // Sent, and the list on the phone is still the old one.
        try await engine.queue.flush()
        XCTAssertEqual(engine.toSort.map(\.id), left)
        await engine.syncNow(force: true)
        XCTAssertFalse(engine.toSort.contains { $0.id == "rvc-cap-seed-1" || $0.id == "draft-cmoda-04" })
        XCTAssertEqual(engine.toSort, engine.night.reviewItems, "from here the server's own list")
    }

    /// Approve and Bin each take their item off the list, so what was asked for is checked as sent.
    func testApproveAndBinSendWhatHeChose() throws {
        let approve = ActionDraft.approveDraft("draft-cmoda-04", choice: "approve")
        XCTAssertEqual(approve.type, "approve_draft")
        XCTAssertEqual(approve.data["item_id"] as? String, "draft-cmoda-04")
        XCTAssertEqual(approve.data["choice"] as? String, "approve")
        XCTAssertNil(approve.data["title"], "only an edit sends a title")
        let edit = ActionDraft.approveDraft("draft-cmoda-04", choice: "edit", title: "Practice set 3")
        XCTAssertEqual(edit.data["choice"] as? String, "edit")
        XCTAssertEqual(edit.data["title"] as? String, "Practice set 3")

        let bin = ActionDraft.resolveReview("rv-seed-ns", choice: "bin")
        XCTAssertEqual(bin.type, "resolve_review")
        XCTAssertEqual(bin.data["item_id"] as? String, "rv-seed-ns")
        XCTAssertEqual(bin.data["choice"] as? String, "bin")
        XCTAssertNil(bin.data["area"])
    }

    /// Binned, a next step is gone; made a task, it is on the list in the area he gave it.
    func testANextStepIsBinnedOrBecomesATask() async throws {
        for choice in ["bin", "task"] {
            let server = FixtureServer()
            let token = server.issueToken()
            let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
            let container = try makeContainer(inMemory: true)
            let engine = SyncEngine(container: container, api: api)
            await engine.syncNow()
            XCTAssertTrue(server.reviewIds.contains("rv-seed-ns"))

            try engine.queue.enqueue(.resolveReview("rv-seed-ns", choice: choice, area: choice == "task" ? "Free time" : nil))
            XCTAssertFalse(engine.toSort.contains { $0.id == "rv-seed-ns" })
            try await engine.queue.flush()
            await engine.syncNow(force: true)
            XCTAssertFalse(server.reviewIds.contains("rv-seed-ns"))
            XCTAssertNil(engine.notice)

            let tasks = try container.mainContext.fetch(FetchDescriptor<SmallTask>()).filter { $0.title == "Sort the loft" }
            XCTAssertEqual(tasks.map(\.area), choice == "task" ? ["Free time"] : [])
        }
    }

    func testARefusedChoiceShowsItsItemAgain() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let engine = SyncEngine(container: try makeContainer(inMemory: true), api: api)
        await engine.syncNow()
        // An edit with no title is refused.
        try engine.queue.enqueue(.approveDraft("draft-cmoda-04", choice: "edit"))
        XCTAssertFalse(engine.toSort.contains { $0.id == "draft-cmoda-04" })
        try await engine.queue.flush()
        XCTAssertTrue(engine.toSort.contains { $0.id == "draft-cmoda-04" })
        XCTAssertNotNil(engine.notice)
    }

    func testUndoingAFiledCapturePutsItBack() {
        var choices = ReviewChoices()
        let item = ReviewEntry(id: "rvc-1", kind: ReviewEntry.kindCapture, title: "t", line: "l", choices: [], captureId: "c1")
        choices.add(type: "review_capture", data: ["capture_id": "c1"])
        XCTAssertTrue(choices.covers(item))
        choices.add(type: "undo_capture", data: ["capture_id": "c1"])
        XCTAssertFalse(choices.covers(item))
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

    /// London times wherever the phone is, and the date as written: 00:30 is not the next night's.
    func testTheEventSheetSendsTheDayAndTimeItShows() throws {
        for (date, start) in [("2027-01-14", "13:00"), ("2027-01-01", "00:30"), ("2027-07-14", "23:45")] {
            let moment = try XCTUnwrap(ReviewEventHint(date: date, start: start, end: nil).startDate)
            let sent = ReviewEventSheet.parts(of: moment)
            XCTAssertEqual(sent.date, date)
            XCTAssertEqual(sent.start, start)
        }
        XCTAssertEqual(ReviewEventHint(date: "2027-01-01", start: "00:30", end: nil).startDate, ISOTime.parse("2027-01-01T00:30:00Z"))
        XCTAssertEqual(ReviewEventHint(date: "2027-07-14", start: "13:00", end: nil).startDate, ISOTime.parse("2027-07-14T12:00:00Z"))
        XCTAssertNil(ReviewEventHint(date: "14 January", start: "13:00", end: nil).startDate)
        let plain = ReviewEntry(id: "rvc-2", kind: ReviewEntry.kindCapture, title: "t", line: "l", choices: ["event"])
        let now = try XCTUnwrap(ISOTime.parse("2027-01-13T20:00:00Z"))
        XCTAssertEqual(ReviewEventSheet.firstMoment(plain, now: now), ISOTime.parse("2027-01-14T09:00:00Z"))
    }

    func testWhatTheUndoLineSaysAfterAChoice() {
        XCTAssertEqual(ReviewChoiceRule.doneLine("bin", title: "Ring the dentist"), "Binned: Ring the dentist")
        XCTAssertEqual(ReviewChoiceRule.doneLine("task", title: "Ring the dentist"), "Added to your to-dos: Ring the dentist")
        XCTAssertEqual(ReviewChoiceRule.doneLine("event", title: ""), "Added to Events")
        XCTAssertEqual(ReviewChoiceRule.label("task", summarised: false), "To-do")
    }
}
