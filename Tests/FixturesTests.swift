import XCTest

// Loads every JSON file in Fixtures/ from the test bundle.
// Fixtures/ is added to the test target as a folder reference (project.yml),
// so the files land in a "Fixtures" folder inside the bundle. The lookup also
// tries the bundle root, in case the files are ever copied flat.

private struct DayFixture: Decodable {
    let day: String
    let blocks: [Block]

    struct Block: Decodable {
        let id: String
        let day: String
        let start: String
        let end: String
        let title: String
        let kind: String
        let state: String
        let chunkId: String?
        let linkType: String?
        let link: String?
        let firstStep: String?
    }
}

private struct DeadlinesFixture: Decodable {
    let deadlines: [Deadline]

    struct Deadline: Decodable {
        let key: String
        let title: String
        let due: String
        let ticked: Bool
    }
}

private struct SmallTasksFixture: Decodable {
    let tasks: [Item]

    struct Item: Decodable {
        let id: String
        let title: String
        let area: String
        let state: String
        let createdDay: String
        let carriedDays: Int
    }
}

private struct LockCasesFixture: Decodable {
    let version: Int
    let cases: [Case]

    struct Case: Decodable {
        let name: String
        let row: Int
        let inputs: Inputs
        let expect: String
    }

    struct Inputs: Decodable {
        let time: String
        let planForTargetDay: Bool
        let skipLogged: Bool
        let timerOrGymRunning: Bool
        let sunday: Bool
        let weekDone: Bool
        let planForToday: Bool
    }
}

final class FixturesTests: XCTestCase {
    private static let knownFixtures: Set<String> = [
        "day.json", "deadlines.json", "small-tasks.json", "lock-cases.json",
        // Decoded and checked in NightTests.
        "night.json",
    ]

    private var bundle: Bundle { Bundle(for: FixturesTests.self) }

    private func load<T: Decodable>(_ type: T.Type, from name: String,
                                    file: StaticString = #filePath, line: UInt = #line) throws -> T {
        let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "json")
        let found = try XCTUnwrap(url, "fixture \(name).json is not in the test bundle", file: file, line: line)
        let data = try Data(contentsOf: found)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }

    /// Minutes since 04:00, the start of the app's day. An end of "04:00" means the end of the day.
    private func minutes(_ hhmm: String, isEnd: Bool) throws -> Int {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        XCTAssertEqual(parts.count, 2, "bad time \(hhmm)")
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else {
            throw NSError(domain: "FixturesTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "bad time \(hhmm)"])
        }
        let offset = (parts[0] * 60 + parts[1] - 240 + 1440) % 1440
        return (isEnd && offset == 0) ? 1440 : offset
    }

    func testDayFixture() throws {
        let day = try load(DayFixture.self, from: "day")
        XCTAssertEqual(day.day, "2027-01-12")
        XCTAssertFalse(day.blocks.isEmpty)

        let titles = day.blocks.map(\.title)
        XCTAssertTrue(titles.contains("Module A: read chapter 2"))
        XCTAssertTrue(titles.contains("Porridge"))

        let kinds: Set<String> = ["fixed", "study", "health", "life", "free"]
        let states: Set<String> = ["planned", "started", "done", "not_needed"]
        let linkTypes: Set<String> = ["recipe", "split", "routine", "none"]
        var ids = Set<String>()
        var spans: [(start: Int, end: Int, title: String)] = []
        for block in day.blocks {
            XCTAssertEqual(block.day, day.day, block.title)
            XCTAssertTrue(kinds.contains(block.kind), "kind \(block.kind)")
            XCTAssertTrue(states.contains(block.state), "state \(block.state)")
            if let linkType = block.linkType {
                XCTAssertTrue(linkTypes.contains(linkType), "link_type \(linkType)")
            }
            XCTAssertNotNil(UUID(uuidString: block.id), "id \(block.id)")
            XCTAssertEqual(block.id, block.id.lowercased())
            XCTAssertTrue(ids.insert(block.id).inserted, "duplicate id \(block.id)")
            let start = try minutes(block.start, isEnd: false)
            let end = try minutes(block.end, isEnd: true)
            XCTAssertLessThan(start, end, "\(block.title) ends before it starts")
            spans.append((start, end, block.title))
        }

        spans.sort { $0.start < $1.start }
        for (a, b) in zip(spans, spans.dropFirst()) {
            XCTAssertLessThanOrEqual(a.end, b.start, "\(a.title) overlaps \(b.title)")
        }

        let study = try XCTUnwrap(day.blocks.first { $0.title == "Module A: read chapter 2" })
        XCTAssertEqual(study.kind, "study")
        XCTAssertEqual(study.chunkId, "a-02")
        XCTAssertNotNil(study.firstStep)

        let porridge = try XCTUnwrap(day.blocks.first { $0.title == "Porridge" })
        XCTAssertEqual(porridge.kind, "health")
        XCTAssertEqual(porridge.linkType, "recipe")
        XCTAssertEqual(porridge.link, "Porridge")
    }

    func testDeadlinesFixture() throws {
        let fixture = try load(DeadlinesFixture.self, from: "deadlines")
        XCTAssertEqual(fixture.deadlines.count, 1)
        XCTAssertEqual(fixture.deadlines.first?.ticked, false)
    }

    func testSmallTasksFixture() throws {
        let fixture = try load(SmallTasksFixture.self, from: "small-tasks")
        XCTAssertEqual(fixture.tasks.count, 2)
        let areas: Set<String> = ["Faith", "Education", "Interests", "Free time"]
        for task in fixture.tasks {
            XCTAssertTrue(areas.contains(task.area), "area \(task.area)")
            XCTAssertEqual(task.state, "open")
            XCTAssertGreaterThanOrEqual(task.carriedDays, 0)
        }
    }

    func testLockCasesFixture() throws {
        let fixture = try load(LockCasesFixture.self, from: "lock-cases")
        XCTAssertEqual(fixture.version, 1)
        XCTAssertEqual(Set(fixture.cases.map(\.row)), Set(1...7), "every lock table row needs a case")

        let screens: Set<String> = [
            "normal", "night_locked", "week_then_night", "normal_tomorrow_shown",
            "normal_morning_planning", "running_only", "morning_planning",
        ]
        for c in fixture.cases {
            XCTAssertTrue(screens.contains(c.expect), "\(c.name): unknown screen \(c.expect)")
            _ = try minutes(c.inputs.time, isEnd: false)
        }

        let times = Set(fixture.cases.map(\.inputs.time))
        for edge in ["21:59", "22:00", "03:59", "04:00"] {
            XCTAssertTrue(times.contains(edge), "no case at the edge \(edge)")
        }
    }

    /// A new fixture cannot be added without a test: every JSON file shipped
    /// in the bundle's fixtures must be one of the known names, and all known names must be there.
    func testNoUnknownFixtures() {
        let nested = bundle.urls(forResourcesWithExtension: "json", subdirectory: "Fixtures") ?? []
        let flat = bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let names = Set((nested + flat).map(\.lastPathComponent))
        let unknown = names.subtracting(Self.knownFixtures)
        XCTAssertTrue(unknown.isEmpty, "fixtures without a test: \(unknown.sorted())")
        let missing = Self.knownFixtures.subtracting(names)
        XCTAssertTrue(missing.isEmpty, "fixtures missing from the test bundle: \(missing.sorted())")
    }
}
