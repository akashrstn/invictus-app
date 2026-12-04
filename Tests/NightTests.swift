import XCTest
import SwiftData
@testable import Invictus

// Night 4: the `night` feed (decoded tolerantly, cached), picks as actions on the fixture server,
// the plan state flipping after "Send to Claude", the place-a-chunk gaps, and the Claude prompt.

private final class NightClock {
    var now: Date
    init(_ now: Date = Date()) { self.now = now }
}

@MainActor
final class NightTests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private func loadFixture() throws -> NightPayload {
        let bundle = Bundle(for: NightTests.self)
        let url = bundle.url(forResource: "night", withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: "night", withExtension: "json")
        let found = try XCTUnwrap(url, "night.json is not in the test bundle")
        return try decoder().decode(NightPayload.self, from: Data(contentsOf: found))
    }

    private func makeEngine(on server: FixtureServer, container: ModelContainer? = nil) throws -> SyncEngine {
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        return SyncEngine(container: try container ?? makeContainer(inMemory: true), api: api)
    }

    // MARK: - Decoding

    func testNightFixtureDecodes() throws {
        let night = try loadFixture()
        XCTAssertEqual(night.day, "2027-01-13")
        XCTAssertEqual(night.review.done.map(\.title), ["Porridge"])
        XCTAssertEqual(night.review.notNeeded.map(\.title), ["Laundry and tidy up"])
        XCTAssertEqual(night.review.carried.map(\.title), ["Return the library book"])
        XCTAssertEqual(night.chunks.map(\.id), ["cmoda-03", "cmodb-01", "guitar-02"])
        XCTAssertEqual(night.chunks.first?.min, 90)
        XCTAssertEqual(night.chunks.first?.first, "Do question 1 on paper")
        XCTAssertEqual(night.meals, ["Lentil soup", "Rice and beans", "Porridge"])
        XCTAssertEqual(night.gymSplits.map(\.name), ["Upper body A", "Lower body A"])
        XCTAssertEqual(night.specialDates, [SpecialDate(date: "2027-01-12", title: "A friend's birthday")])
        XCTAssertEqual(night.inbox.count, 4)
        XCTAssertEqual(night.reviewItems.map(\.kind), ["capture", "draft", "next_step", "capture"])
        XCTAssertEqual(night.reviewItems.last?.summaryTitle, "Demo chord video")
        XCTAssertEqual(night.reviewItems.first?.captureId, "cap-seed-1")
        XCTAssertEqual(night.reviewItems[1].first, "Open your marked answers (5 min)")
        XCTAssertEqual(night.sorted.map(\.route), ["event"])
        XCTAssertEqual(night.plan, .empty)
        XCTAssertEqual(night.events, [NightEvent(start: "14:00", end: "15:00", title: "Module B lab", endGiven: true)])
        XCTAssertEqual(night.gaps.map(\.min), [120, 150, 480])
    }

    /// The fixture server sends the same invented night as Fixtures/night.json (its day moves with the clock).
    func testFixtureServerSendsTheFixtureNight() async throws {
        let fixture = try loadFixture()
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        await engine.syncNow(force: true)
        let night = engine.night
        XCTAssertEqual(night.day, DayKey.key(server.todayKey, addingDays: 1))
        XCTAssertEqual(night.chunks, fixture.chunks)
        XCTAssertEqual(night.meals, fixture.meals)
        XCTAssertEqual(night.gymSplits, fixture.gymSplits)
        XCTAssertEqual(night.specialDates.map(\.title), fixture.specialDates.map(\.title))
        XCTAssertEqual(night.specialDates.first?.date, server.todayKey)
        XCTAssertEqual(night.review.done.map(\.title), ["Porridge"])
        XCTAssertEqual(night.review.carried.map(\.title), ["Return the library book"])
        XCTAssertEqual(night.inbox.map(\.title), fixture.inbox.map(\.title))
        XCTAssertEqual(night.reviewItems, fixture.reviewItems)
        XCTAssertEqual(night.sorted, fixture.sorted)
        XCTAssertEqual(night.plan.state, "none")
        XCTAssertEqual(night.events, fixture.events)
        XCTAssertEqual(night.gaps, fixture.gaps)
    }

    /// The top-level settings object lands in the settings cache (night_lock, off by default).
    func testTopLevelSettingsAreCached() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let rows = try container.mainContext.fetch(FetchDescriptor<Setting>())
        XCTAssertEqual(rows.first { $0.key == "night_lock" }?.value, "off")

        let json = #"{"marker": 9, "full": true, "changed": {"settings": []}, "settings": {"night_lock": "on"}}"#
        try engine.apply(try decoder().decode(SyncResponse.self, from: Data(json.utf8)))
        let after = try container.mainContext.fetch(FetchDescriptor<Setting>())
        XCTAssertEqual(after.first { $0.key == "night_lock" }?.value, "on", "a full sync does not drop it")
    }

    func testMissingNightIsEmpty() throws {
        let json = #"{"marker": 3, "full": true, "changed": {}, "gone": {}}"#
        let response = try decoder().decode(SyncResponse.self, from: Data(json.utf8))
        XCTAssertNil(response.night)

        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        try engine.apply(response)
        XCTAssertEqual(engine.night, .empty)
        XCTAssertFalse(engine.night.hasDay)
    }

    func testBrokenPartsAreSkippedNotFatal() throws {
        let json = """
        {"marker": 4, "night": {"day": "2027-01-13",
          "review": {"done": [{"id": 7, "title": "Porridge"}, {"title": "no id"}], "carried": "oops"},
          "chunks": [{"id": "c1", "title": "Good", "min": 30}, {"title": "no id"}, 5],
          "meals": ["Lentil soup", 3],
          "plan": {"state": "refused", "reasons": ["Too much on", 2]}}}
        """
        let response = try decoder().decode(SyncResponse.self, from: Data(json.utf8))
        let night = try XCTUnwrap(response.night)
        XCTAssertEqual(night.review.done, [NightItem(id: "7", title: "Porridge")])
        XCTAssertEqual(night.review.carried, [])
        XCTAssertEqual(night.chunks.map(\.id), ["c1"])
        XCTAssertEqual(night.chunks.first?.kind, "study")
        XCTAssertEqual(night.meals, ["Lentil soup"])
        XCTAssertEqual(night.gymSplits, [])
        XCTAssertTrue(night.plan.isRefused)
        XCTAssertEqual(night.plan.reasons, ["Too much on"])
        XCTAssertEqual(night.plan.inboxVersion, 0)

        let unreadable = #"{"marker": 5, "night": "not an object"}"#
        let other = try decoder().decode(SyncResponse.self, from: Data(unreadable.utf8))
        XCTAssertNil(other.night)
        XCTAssertEqual(other.marker, 5)
    }

    func testNightIsCachedAcrossEngines() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let first = try makeEngine(on: server, container: container)
        await first.syncNow(force: true)
        XCTAssertTrue(first.night.hasDay)
        server.goOffline()
        let second = try makeEngine(on: server, container: container)
        XCTAssertEqual(second.night, first.night, "a new engine starts from the cached night")
    }

    // MARK: - Picks and sending

    func testPicksGoToTheServerAndShowAtOnce() async throws {
        let server = FixtureServer()
        let container = try makeContainer(inMemory: true)
        let engine = try makeEngine(on: server, container: container)
        await engine.syncNow(force: true)
        let day = engine.night.day
        let queue = engine.queue
        let store = container.mainContext

        try queue.enqueue(.addPick(id: "p-meal", day: day, type: "meal", ref: "Lentil soup"))
        try queue.enqueue(.addPick(id: "p-wish", day: day, type: "wish", text: "A long walk"))
        try queue.enqueue(.addPick(id: "p-chunk", day: day, type: "chunk", ref: "cmodb-01",
                                   slotStart: "07:00", slotMin: 30))
        let shown = try store.fetch(FetchDescriptor<Pick>()).filter { $0.day == day && $0.isActive }
        XCTAssertEqual(Set(shown.map(\.id)), ["p-meal", "p-wish", "p-chunk", "5d1f7c3e-8a2b-4c6d-9e0f-000000000201"],
                       "queued picks show before the server has them")

        await engine.syncNow(force: true)
        let rows = server.picks(day: day)
        XCTAssertEqual(rows.count, 4)
        let chunk = try XCTUnwrap(rows.first { ($0["id"] as? String) == "p-chunk" })
        XCTAssertEqual(chunk["slot_start"] as? String, "07:00")
        XCTAssertEqual(chunk["slot_min"] as? Int, 30)
        XCTAssertEqual(rows.first { ($0["id"] as? String) == "p-meal" }?["ref"] as? String, "Lentil soup")
        XCTAssertEqual(rows.first { ($0["id"] as? String) == "p-wish" }?["text"] as? String, "A long walk")

        try engine.queue.enqueue(.removePick("p-meal"))
        let removed = try store.fetch(FetchDescriptor<Pick>()).first { $0.id == "p-meal" }
        XCTAssertEqual(removed?.isActive, false, "a removal shows at once")
        await engine.syncNow(force: true)
        XCTAssertEqual(server.picks(day: day).count, 3)
        XCTAssertEqual(try store.fetch(FetchDescriptor<Pick>()).first { $0.id == "p-meal" }?.isActive, false)
        XCTAssertEqual(engine.queue.pendingCount, 0)
    }

    func testSendInboxAndSkipPlanAreApplied() async throws {
        let server = FixtureServer()
        let engine = try makeEngine(on: server)
        await engine.syncNow(force: true)
        let day = engine.night.day
        try engine.queue.enqueue(.sendInbox(day: day))
        try engine.queue.enqueue(.skipPlan(day: day, reason: "Out late"))
        await engine.syncNow(force: true)
        XCTAssertEqual(server.inboxSendCount, 1)
        XCTAssertNotNil(server.settingValue(key: "inbox_sent:" + day))
        XCTAssertNil(engine.notice, "nothing was dropped")
        XCTAssertEqual(engine.night.plan.inboxVersion, 1)
    }

    func testPlanFlipsOnlyAfterTheDelay() async throws {
        let clock = NightClock()
        let server = FixtureServer(now: { clock.now })
        server.setPlanAfterSend("refused", reasons: FixtureServer.refusedReasons)
        let engine = try makeEngine(on: server)
        await engine.syncNow(force: true)
        let day = engine.night.day
        try engine.queue.enqueue(.sendInbox(day: day))
        await engine.syncNow(force: true)
        XCTAssertEqual(engine.night.plan.state, "none", "the sync that sends does not see the answer yet")

        clock.now = clock.now.addingTimeInterval(FixtureServer.planDelay + 1)
        await engine.syncNow(force: true)
        XCTAssertTrue(engine.night.plan.isRefused)
        XCTAssertEqual(engine.night.plan.reasons, FixtureServer.refusedReasons)
    }

    func testLaunchOptionReadsThePlanState() {
        let accepted = LaunchOptions(arguments: ["app", "-fixtureServer", "-fixturePlan", "accepted"], environment: [:])
        XCTAssertEqual(accepted.fixturePlan, "accepted")
        let plain = LaunchOptions(arguments: ["app", "-fixtureServer"], environment: [:])
        XCTAssertNil(plain.fixturePlan)
        let dangling = LaunchOptions(arguments: ["app", "-fixturePlan"], environment: [:])
        XCTAssertNil(dangling.fixturePlan)
    }

    // MARK: - Place a chunk

    func testGapsAroundBusySpans() {
        let busy = [
            NightSlots.Busy(id: "a", title: "A", start: 10 * 60, end: 11 * 60 + 30, area: .education),
            NightSlots.Busy(id: "b", title: "B", start: 11 * 60, end: 12 * 60, area: .free),
            NightSlots.Busy(id: "c", title: "C", start: 6 * 60, end: 7 * 60 + 15, area: .neutral),
            NightSlots.Busy(id: "d", title: "D", start: 21 * 60 + 30, end: 23 * 60, area: .neutral),
        ]
        let gaps = NightSlots.gaps(busy: busy)
        XCTAssertEqual(gaps.map { NightSlots.clock($0.start) + "-" + NightSlots.clock($0.end) },
                       ["08:00-10:00", "12:00-21:30"])
        XCTAssertTrue(gaps[0].fits(90))
        XCTAssertFalse(gaps[0].fits(170))
        XCTAssertEqual(NightSlots.gaps(busy: []).map(\.minutes), [15 * 60])

        let rows = NightSlots.rows(busy: busy)
        XCTAssertEqual(rows.map(\.id), ["gap-480", "busy-a", "busy-b", "gap-720", "busy-d"],
                       "a span wholly before 08:00 is left out")
        let withEvent = NightSlots.busy(day: "2027-01-13", blocks: [], picks: [], chunks: [],
                                        events: [NightEvent(start: "14:00", end: "15:00", title: "Lab"),
                                                 NightEvent(start: "bad", end: "x", title: "Skipped")])
        XCTAssertEqual(withEvent, [NightSlots.Busy(id: "event-0", title: "Lab", start: 840, end: 900, area: .neutral)])
    }

    func testBusySpansComeFromPlacedPicks() {
        let chunks = [NightChunk(id: "cmoda-03", board: "Module A", code: "MODA", title: "Practice",
                                 min: 90, first: "", kind: "study")]
        let picks = [
            Pick(id: "p1", day: "2027-01-13", type: "chunk", ref: "cmoda-03", slotStart: "10:00", slotMin: 90),
            Pick(id: "p2", day: "2027-01-13", type: "chunk", ref: "cmoda-03"),
            Pick(id: "p3", day: "2027-01-13", type: "meal", ref: "Lentil soup", slotStart: "12:00"),
            Pick(id: "p4", day: "2027-01-13", type: "chunk", ref: "x", removedAt: "2027-01-12T21:00:00Z",
                 slotStart: "15:00", slotMin: 30),
            Pick(id: "p5", day: "2027-01-14", type: "chunk", ref: "x", slotStart: "15:00", slotMin: 30),
        ]
        let busy = NightSlots.busy(day: "2027-01-13", blocks: [], picks: picks, chunks: chunks)
        XCTAssertEqual(busy, [NightSlots.Busy(id: "p1", title: "Practice", start: 600, end: 690, area: .education)])
        XCTAssertEqual(NightSlots.minutes("07:05"), 425)
        XCTAssertNil(NightSlots.minutes("25:00"))
        XCTAssertEqual(NightSlots.clock(425), "07:05")
    }

    // MARK: - Send to Claude (task 5)

    func testClaudePromptNamesTheInboxFile() throws {
        let prompt = ClaudeHandoff.prompt(day: "2027-01-13")
        XCTAssertEqual(ClaudeHandoff.inboxPath(day: "2027-01-13"), "Plan/2027-01-13 inbox.md")
        XCTAssertTrue(prompt.contains("Plan/2027-01-13 inbox.md"))
        XCTAssertTrue(prompt.contains("plan-day"))
        XCTAssertTrue(prompt.contains("2027-01-13"))
        XCTAssertEqual(prompt, "Run plan-day for 2027-01-13. My picks for that day are in the inbox file "
                       + "\"Plan/2027-01-13 inbox.md\" in my vault: read it first, then propose the day. "
                       + "When I say yes, write the plan.")
        // Nothing but the day changes between days: no name, address or module is built in.
        let other = ClaudeHandoff.prompt(day: "2030-06-01")
        XCTAssertEqual(other.replacingOccurrences(of: "2030-06-01", with: "2027-01-13"), prompt)
        XCTAssertFalse(prompt.contains("http"))
        XCTAssertFalse(prompt.contains("@"))
    }

    func testClaudeLinkCarriesThePrompt() throws {
        let prompt = ClaudeHandoff.prompt(day: "2027-01-13")
        let url = try XCTUnwrap(ClaudeHandoff.appURL(prompt: prompt))
        XCTAssertEqual(url.scheme, "claude")
        XCTAssertEqual(url.host, "claude.ai")
        XCTAssertEqual(url.path, "/new")
        XCTAssertTrue(url.absoluteString.hasPrefix("claude://claude.ai/new?q=Run%20plan-day"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.count, 1)
        XCTAssertEqual(components.queryItems?.first?.name, "q")
        XCTAssertEqual(components.queryItems?.first?.value, prompt)
        XCTAssertEqual(ClaudeHandoff.toastText(opened: true), "Pasted to your clipboard")
        XCTAssertTrue(ClaudeHandoff.toastText(opened: false).hasPrefix("Pasted to your clipboard"))
    }

    // MARK: - Today

    func testNightEntryShowsInTheEveningWhileTheLockIsOff() throws {
        let day = "2027-01-12"
        let evening = try XCTUnwrap(DayKey.date(day: day, hour: 19, minute: 0))
        let morning = try XCTUnwrap(DayKey.date(day: day, hour: 9, minute: 0))
        XCTAssertTrue(TodayView.showsNightEntry(now: evening, lockOn: false, fixture: false))
        XCTAssertFalse(TodayView.showsNightEntry(now: morning, lockOn: false, fixture: false))
        XCTAssertTrue(TodayView.showsNightEntry(now: morning, lockOn: false, fixture: true))
        XCTAssertTrue(TodayView.showsNightEntry(now: evening, lockOn: true, fixture: false))
        XCTAssertFalse(TodayView.showsNightEntry(now: morning, lockOn: true, fixture: false))
    }

    func testSpecialDateBanner() {
        var night = NightPayload.empty
        night.specialDates = [SpecialDate(date: "2027-01-12", title: "A friend's birthday")]
        XCTAssertEqual(TodayView.specialBanner(night: night, dayKey: "2027-01-12"), "A friend's birthday")
        XCTAssertNil(TodayView.specialBanner(night: night, dayKey: "2027-01-13"))
    }
}
