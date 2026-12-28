import XCTest
import SwiftData
@testable import Invictus

/// The SwiftData cache: every model can be inserted, changed and fetched, and the schema
/// loads from an empty store, in memory and on disk.
@MainActor
final class ModelTests: XCTestCase {
    private func all<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }

    private func temporaryStoreURL() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("cache.store")
    }

    func testSchemaListsEveryModel() {
        XCTAssertEqual(AppSchema.models.count, 10)
    }

    func testSchemaLoadsFromAnEmptyStoreInMemory() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        XCTAssertTrue(try all(Block.self, in: context).isEmpty)
        XCTAssertTrue(try all(Deadline.self, in: context).isEmpty)
        XCTAssertTrue(try all(SmallTask.self, in: context).isEmpty)
        XCTAssertTrue(try all(Pick.self, in: context).isEmpty)
        XCTAssertTrue(try all(Setting.self, in: context).isEmpty)
        XCTAssertTrue(try all(QueuedAction.self, in: context).isEmpty)
        XCTAssertTrue(try all(SyncState.self, in: context).isEmpty)
    }

    func testSchemaLoadsFromAnEmptyStoreOnDiskAndKeepsWhatIsSaved() throws {
        let url = try temporaryStoreURL()
        do {
            let container = try AppSchema.makeContainer(url: url)
            let context = container.mainContext
            XCTAssertTrue(try all(Block.self, in: context).isEmpty)
            XCTAssertTrue(try all(QueuedAction.self, in: context).isEmpty)
            context.insert(Deadline(key: "module-a-cw1", title: "Module A coursework 1", due: "2027-01-29"))
            try context.save()
        }
        let reopened = try AppSchema.makeContainer(url: url)
        let deadlines = try all(Deadline.self, in: reopened.mainContext)
        XCTAssertEqual(deadlines.map(\.key), ["module-a-cw1"])
    }

    /// A store from the version before day times opens, keeps its rows and takes the new model.
    func testAStoreWithoutDayTimesStillOpens() throws {
        let url = try temporaryStoreURL()
        do {
            let schema = Schema(AppSchema.models.filter { $0 != DaySetting.self })
            let old = try ModelContainer(for: schema, configurations: [
                ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none),
            ])
            old.mainContext.insert(Setting(key: "night_lock", value: "off"))
            try old.mainContext.save()
        }
        // Held in a name: a context whose container is gone crashes.
        let container = try AppSchema.makeContainer(url: url)
        let context = container.mainContext
        XCTAssertEqual(try all(Setting.self, in: context).map(\.key), ["night_lock"])
        context.insert(DaySetting(day: "2027-01-12", wakeTime: "09:00"))
        try context.save()
        XCTAssertEqual(try all(DaySetting.self, in: context).first?.wakeTime, "09:00")
    }

    func testBlockInsertUpdateFetch() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(Block(id: "b1", planId: "p1", day: "2027-01-12",
                             startAt: "2027-01-12T08:00:00Z", endAt: "2027-01-12T09:30:00Z",
                             title: "Module A: read chapter 2", kind: "study", chunkId: "a-02",
                             firstStep: "Open the book at page 31 and read the first heading"))
        try context.save()

        let fetched = try XCTUnwrap(try all(Block.self, in: context).first)
        XCTAssertEqual(fetched.title, "Module A: read chapter 2")
        XCTAssertEqual(fetched.state, "planned")
        XCTAssertEqual(fetched.linkType, "none")

        fetched.state = Block.stateDone
        try context.save()
        let again = try all(Block.self, in: context)
        XCTAssertEqual(again.count, 1)
        XCTAssertEqual(again.first?.state, "done")
        XCTAssertEqual(again.first?.isFinished, true)
    }

    func testBlockTimesAndMinutes() {
        let block = Block(id: "b1", day: "2027-01-12", startAt: "2027-01-12T08:00:00Z",
                          endAt: "2027-01-12T09:30:00Z", title: "Module A: read chapter 2", kind: "study")
        XCTAssertEqual(block.minutes, 90)
        XCTAssertEqual(block.start?.timeIntervalSince1970, 1_799_740_800)

        let fractional = Block(id: "b2", day: "2027-01-12", startAt: "2027-01-12T08:00:00.000Z",
                               endAt: "2027-01-12T08:45:00.500+00:00", title: "Porridge", kind: "health")
        XCTAssertEqual(fractional.start?.timeIntervalSince1970 ?? 0, 1_799_740_800, accuracy: 0.002)
        XCTAssertEqual(fractional.minutes, 45)

        let unreadable = Block(id: "b3", day: "2027-01-12", startAt: "soon", endAt: "",
                               title: "Free evening", kind: "free")
        XCTAssertNil(unreadable.start)
        XCTAssertNil(unreadable.end)
        XCTAssertEqual(unreadable.minutes, 0)
    }

    func testISOTimeForms() {
        let expected = Date(timeIntervalSince1970: 1_799_740_800)
        XCTAssertEqual(ISOTime.parse("2027-01-12T08:00:00Z"), expected)
        XCTAssertEqual(ISOTime.parse("2027-01-12T08:00:00+00:00"), expected)
        XCTAssertEqual(ISOTime.parse("2027-01-12T09:00:00+01:00"), expected)
        XCTAssertEqual(ISOTime.parse("2027-01-12T08:00:00"), expected)
        XCTAssertEqual(ISOTime.parse("2027-01-12 08:00:00"), expected)
        let quarter = ISOTime.parse("2027-01-12T08:00:00.250Z")?.timeIntervalSince(expected) ?? -1
        XCTAssertEqual(quarter, 0.25, accuracy: 0.002)
        XCTAssertNil(ISOTime.parse(""))
        XCTAssertNil(ISOTime.parse("tomorrow"))
        XCTAssertEqual(ISOTime.string(from: expected), "2027-01-12T08:00:00Z")
        // `at` keeps the milliseconds, so two taps in one second stay in order.
        XCTAssertEqual(ISOTime.string(fromMilliseconds: 1_799_740_800_250), "2027-01-12T08:00:00.250Z")
        XCTAssertEqual(ISOTime.parse("2027-01-12T08:00:00.250Z"), expected.addingTimeInterval(0.25))
    }

    /// Every millisecond has its own text, in order, and reads back as itself.
    func testISOTimeWithMilliseconds() throws {
        let base: Int64 = 1_799_740_800_000
        XCTAssertEqual(ISOTime.string(fromMilliseconds: base), "2027-01-12T08:00:00.000Z")
        XCTAssertEqual(ISOTime.string(fromMilliseconds: base + 7), "2027-01-12T08:00:00.007Z")
        XCTAssertEqual(ISOTime.string(fromMilliseconds: base + 1999), "2027-01-12T08:00:01.999Z")
        for step in Int64(0)..<1000 {
            let read = try XCTUnwrap(ISOTime.parse(ISOTime.string(fromMilliseconds: base + step)))
            XCTAssertEqual(Int64((read.timeIntervalSince1970 * 1000).rounded()), base + step)
        }
    }

    /// The mornings the clocks change, as the server's src/day.js: the day still turns at 04:00 on
    /// the London clock, not 4 hours after midnight.
    func testDayKeyWhenTheClocksChange() throws {
        func key(_ text: String) throws -> String { DayKey.key(for: try XCTUnwrap(ISOTime.parse(text))) }
        // Forward, 28 March 2027: 02:59Z is 03:59 BST, 03:00Z is 04:00 BST.
        XCTAssertEqual(try key("2027-03-28T02:59:00Z"), "2027-03-27")
        XCTAssertEqual(try key("2027-03-28T03:00:00Z"), "2027-03-28")
        XCTAssertEqual(try key("2027-03-28T03:59:00Z"), "2027-03-28")
        // The night after: 01:30 the day before does not exist.
        XCTAssertEqual(try key("2027-03-29T00:30:00Z"), "2027-03-28")
        // Back, 31 October 2027: 03:30Z is 03:30 GMT.
        XCTAssertEqual(try key("2027-10-31T03:30:00Z"), "2027-10-30")
        XCTAssertEqual(try key("2027-10-31T04:00:00Z"), "2027-10-31")
    }

    /// The digit reader and the formatters give the same moment for every form both can read.
    func testQuickTimesMatchTheFormatters() throws {
        let days = ["1970-01-01", "1999-12-31", "2000-02-29", "2024-02-29", "2026-03-01", "2026-12-23", "2027-01-12", "2100-02-28"]
        let clocks = ["00:00:00", "04:05:06", "23:59:59"]
        for day in days {
            for clock in clocks {
                for zone in ["Z", "+00:00", "+01:00", "-05:30", ".250Z", ".007+01:00"] {
                    let text = "\(day)T\(clock)\(zone)"
                    let quick = try XCTUnwrap(ISOTime.quick(text), text)
                    let slow = try XCTUnwrap(ISOTime.slow(text), text)
                    XCTAssertEqual(quick.timeIntervalSince(slow), 0, accuracy: 0.002, text)
                }
            }
        }
        for text in ["", "tomorrow", "2027-01-12", "2027-01-12T08:00Z", "2026-02-29T08:00:00Z", "2027-13-01T08:00:00Z",
                     "2027-01-12T24:00:00Z", "2027-01-12T08:00:00.2Z", "2027-01-12T08:00:00+0100", "2027-01-12T08:00:00Zx",
                     "２０２７-01-12T08:00:00Z"] {
            XCTAssertNil(ISOTime.quick(text), text)
        }
    }

    /// Printed for the record (CI log): what the digit reader saves on the usual server form.
    func testQuickTimesAreFasterThanTheFormatters() {
        let text = "2027-01-12T08:00:00Z"
        func seconds(_ read: () -> Date?) -> Double {
            let start = Date()
            for _ in 0..<5000 { _ = read() }
            return Date().timeIntervalSince(start)
        }
        _ = ISOTime.slow(text)
        let slow = seconds { ISOTime.slow(text) }
        let quick = seconds { ISOTime.parse(text) }
        print("measured [ISOTime 5000 reads] formatters \(slow) s, quick \(quick) s")
        XCTAssertLessThan(quick, slow)
    }

    func testABlockSaysWhichModuleItIsFromAndRoutineOnce() {
        func block(_ title: String, _ link: String = "none", lane: String? = nil) -> Block {
            Block(id: "x", day: "2027-01-12", startAt: "", endAt: "", title: title, kind: "study", linkType: link, lane: lane)
        }
        XCTAssertEqual(block("CW1: read the brief", lane: "DEMO0001 Module A").place, "DEMO0001")
        XCTAssertEqual(block("Next chord", lane: "Guitar").place, "Guitar")
        XCTAssertNil(block("Module A: read chapter 2").place)
        XCTAssertEqual(block("Medication and Supplements Routine", "routine").titleWithoutKind, "Medication and Supplements")
        XCTAssertEqual(block("Morning", "routine").titleWithoutKind, "Morning")
        XCTAssertEqual(block("Routine", "routine").titleWithoutKind, "Routine")
        XCTAssertEqual(block("Plan a new routine").titleWithoutKind, "Plan a new routine", "only a routine's own name")
    }

    func testBlockArea() {
        func area(_ kind: String, _ linkType: String = "none") -> BlockArea {
            Block(id: "x", day: "2027-01-12", startAt: "", endAt: "", title: "t",
                  kind: kind, linkType: linkType).area
        }
        XCTAssertEqual(area("study"), .education)
        XCTAssertEqual(area("life"), .interests)
        XCTAssertEqual(area("health"), .free)
        XCTAssertEqual(area("free"), .free)
        XCTAssertEqual(area("fixed"), .neutral)
        XCTAssertEqual(area("health", "recipe"), .free)
        XCTAssertEqual(area("health", "split"), .free)
        XCTAssertEqual(area("something new"), .neutral)
        // A card's block goes by its board first (Akash, 23 Dec 2026), as on the laptop.
        func board(_ board: String?, _ kind: String) -> BlockArea {
            Block(id: "x", day: "2027-01-12", startAt: "", endAt: "", title: "t", kind: kind, board: board).area
        }
        XCTAssertEqual(board("adventures", "life"), .adventures)
        XCTAssertEqual(board("applications", "study"), .applications)
        XCTAssertEqual(board("education", "life"), .education)
        XCTAssertEqual(board("routines", "health"), .free)
        XCTAssertEqual(board(nil, "life"), .interests)
    }

    func testDayKeyRunsFromFourToFour() throws {
        // Winter: London is on UTC.
        let justBeforeFour = try XCTUnwrap(ISOTime.parse("2027-01-13T03:59:00Z"))
        let four = try XCTUnwrap(ISOTime.parse("2027-01-13T04:00:00Z"))
        XCTAssertEqual(DayKey.key(for: justBeforeFour), "2027-01-12")
        XCTAssertEqual(DayKey.key(for: four), "2027-01-13")
        XCTAssertEqual(DayKey.date(day: "2027-01-12", hour: 8, minute: 0), ISOTime.parse("2027-01-12T08:00:00Z"))
        XCTAssertEqual(DayKey.date(day: "2027-01-12", hour: 1, minute: 30), ISOTime.parse("2027-01-13T01:30:00Z"))
        XCTAssertEqual(DayKey.key("2027-01-31", addingDays: 2), "2027-02-02")
        // Summer: London is an hour ahead of UTC.
        XCTAssertEqual(DayKey.date(day: "2027-07-01", hour: 8, minute: 0), ISOTime.parse("2027-07-01T07:00:00Z"))
    }

    func testDeadlineInsertUpdateFetch() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(Deadline(key: "module-a-cw1", title: "Module A coursework 1", due: "2027-01-29"))
        try context.save()
        let deadline = try XCTUnwrap(try all(Deadline.self, in: context).first)
        XCTAssertFalse(deadline.ticked)
        deadline.ticked = true
        try context.save()
        XCTAssertEqual(try all(Deadline.self, in: context).first?.ticked, true)
        XCTAssertEqual(try all(Deadline.self, in: context).first?.due, "2027-01-29")
    }

    func testSmallTaskInsertUpdateFetch() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(SmallTask(id: "t1", title: "Return the library book", area: "Education",
                                 createdDay: "2027-01-10", carriedDays: 2))
        try context.save()
        let task = try XCTUnwrap(try all(SmallTask.self, in: context).first)
        XCTAssertEqual(task.state, "open")
        XCTAssertEqual(task.carriedDays, 2)
        task.state = SmallTask.stateDone
        try context.save()
        XCTAssertEqual(try all(SmallTask.self, in: context).first?.state, "done")
    }

    func testPickInsertUpdateFetch() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(Pick(id: "k1", day: "2027-01-12", title: "Restring the old guitar"))
        try context.save()
        let pick = try XCTUnwrap(try all(Pick.self, in: context).first)
        XCTAssertNil(pick.state)
        pick.state = "picked"
        try context.save()
        XCTAssertEqual(try all(Pick.self, in: context).first?.state, "picked")
    }

    func testSettingInsertUpdateFetch() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        context.insert(Setting(key: "wake_time", value: "07:00"))
        try context.save()
        let setting = try XCTUnwrap(try all(Setting.self, in: context).first)
        setting.value = "06:30"
        try context.save()
        let settings = try all(Setting.self, in: context)
        XCTAssertEqual(settings.count, 1)
        XCTAssertEqual(settings.first?.value, "06:30")
    }

    func testQueuedActionInsertUpdateFetch() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        let data = try JSONSerialization.data(withJSONObject: ["block_id": "b1"])
        let made = Date(timeIntervalSince1970: 1_799_740_800)
        context.insert(QueuedAction(id: "a1", type: "tick_block", atISO: "2027-01-12T08:00:00Z",
                                    dataJSON: data, createdAt: made, order: 1,
                                    targetKind: QueuedAction.targetBlock, targetId: "b1",
                                    targetTitle: "Module A: read chapter 2",
                                    previousValue: "planned", optimisticValue: "done"))
        try context.save()

        let action = try XCTUnwrap(try all(QueuedAction.self, in: context).first)
        XCTAssertEqual(action.attempts, 0)
        XCTAssertNil(action.nextTryAt)
        XCTAssertEqual(action.dataObject["block_id"] as? String, "b1")
        XCTAssertEqual(action.previousValue, "planned")
        XCTAssertFalse(action.createdTarget)

        action.attempts = 1
        action.nextTryAt = made.addingTimeInterval(2)
        try context.save()
        let again = try XCTUnwrap(try all(QueuedAction.self, in: context).first)
        XCTAssertEqual(again.attempts, 1)
        XCTAssertEqual(again.nextTryAt, made.addingTimeInterval(2))
        XCTAssertEqual(again.createdAt, made)
    }

    func testSyncStateIsOneRowAndHoldsNoToken() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        let state = try SyncState.current(in: context)
        XCTAssertEqual(state.marker, 0)
        XCTAssertNil(state.lastSyncedAt)
        state.marker = 42
        state.lastSyncedAt = Date(timeIntervalSince1970: 1_799_740_800)
        state.serverURL = "https://fixture.invalid"
        state.deviceId = "fixture-device-1"
        try context.save()

        let again = try SyncState.current(in: context)
        XCTAssertEqual(again.marker, 42)
        XCTAssertEqual(again.deviceId, "fixture-device-1")
        XCTAssertEqual(try all(SyncState.self, in: context).count, 1)
    }

    func testDeletingARow() throws {
        let container = try makeContainer(inMemory: true)
        let context = container.mainContext
        let setting = Setting(key: "wake_time", value: "07:00")
        context.insert(setting)
        try context.save()
        context.delete(setting)
        try context.save()
        XCTAssertTrue(try all(Setting.self, in: context).isEmpty)
    }
}
