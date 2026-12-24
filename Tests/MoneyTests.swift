import XCTest
@testable import Invictus

/// N14: the Money tab's payload, timeline, formatting and cache. Every figure is invented.
@MainActor
final class MoneyTests: XCTestCase {
    private func fixturePayload(today: String = "2026-12-04") throws -> MoneyPayload {
        let data = try JSONSerialization.data(withJSONObject: FixtureMoney.payload(today: today))
        return try MoneyPayload.decode(data)
    }

    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    // MARK: - Payload

    /// His ask, 6 Dec: the bank balance leads the Money screen when the server can read it.
    func testTheBalanceLeadsWhenTheServerSendsOne() throws {
        let json = #"{"month":"2026-12","spent_pence":1250,"in_pence":0,"balance":{"pence":81,"at":"2026-12-06T08:14:00.000Z"}}"#
        let p = try MoneyPayload.decode(Data(json.utf8))
        XCTAssertEqual(p.balance, MoneyPayload.Balance(pence: 81, at: "2026-12-06T08:14:00.000Z"))
        XCTAssertEqual(MoneyTimelinePage.lead(p).label, "Starling balance")
        XCTAssertEqual(MoneyTimelinePage.lead(p).figure, "£0.81")
        XCTAssertEqual(MoneyTimelinePage.detail(p), ["£12.50 spent in December", "£0 in"])

        let none = try MoneyPayload.decode(Data(#"{"month":"2026-12","spent_pence":1250,"in_pence":0}"#.utf8))
        XCTAssertNil(none.balance)
        XCTAssertEqual(MoneyTimelinePage.lead(none).label, "Spent in December")
        XCTAssertEqual(MoneyTimelinePage.lead(none).figure, "£12.50")
        XCTAssertEqual(MoneyTimelinePage.detail(none), ["£0 in"])
    }

    func testSpacesAndSavingShowWhenTheServerSendsThem() throws {
        let json = #"""
        {"month":"2026-12","spent_pence":0,"in_pence":0,
         "spaces":{"at":"2026-12-06T09:00:00.000Z","items":[
           {"name":"Bills pot","kind":"spending","pence":1200,"target_pence":null},
           {"name":"Holiday","kind":"saving","pence":5000,"target_pence":20000}]},
         "saved":[{"day":"2026-11-01","pence":100},{"day":"2026-11-20","pence":3800},{"day":"2026-12-06","pence":5000}]}
        """#
        let p = try MoneyPayload.decode(Data(json.utf8))
        XCTAssertEqual(p.spaces?.items.count, 2)
        XCTAssertEqual(MoneyTimelinePage.spaceFigure(p.spaces!.items[0]), "£12")
        XCTAssertEqual(MoneyTimelinePage.spaceFigure(p.spaces!.items[1]), "£50 of £200")
        // the 1 Nov figure is older than 30 days, so the change counts from 20 Nov
        XCTAssertEqual(MoneyTimelinePage.savedLine(p, today: "2026-12-06"), "Saved £50 · up £12 in 16 days")

        let one = try MoneyPayload.decode(Data(#"{"month":"2026-12","spent_pence":0,"saved":[{"day":"2026-12-06","pence":5000}]}"#.utf8))
        XCTAssertEqual(MoneyTimelinePage.savedLine(one, today: "2026-12-06"), "Saved £50")
        let none = try MoneyPayload.decode(Data(#"{"month":"2026-12","spent_pence":0}"#.utf8))
        XCTAssertNil(none.spaces)
        XCTAssertNil(MoneyTimelinePage.savedLine(none, today: "2026-12-06"))
    }

    func testDecodesTheServerShape() throws {
        let p = try fixturePayload()
        XCTAssertEqual(p.month, "2026-12")
        XCTAssertEqual(p.spentPence, 31050)
        XCTAssertEqual(p.inPence, 48000)
        XCTAssertEqual(p.byCategory.first, MoneyPayload.Category(category: "groceries", spentPence: 12000))
        XCTAssertEqual(p.byAccount.map(\.name), ["Invented current", "Invented card", "Apple Pay"])
        XCTAssertEqual(p.lisa, MoneyPayload.Lisa(month: "2026-12", amountPence: 250000))
        XCTAssertEqual(p.bills.count, 3)
        XCTAssertEqual(p.bills[0].showOn, "2026-12-04")
        XCTAssertNil(p.bills[1].hisDate)
        XCTAssertEqual(p.latePay.first?.daysLate, 5)
        XCTAssertEqual(p.expectedPay.first?.expectedBy, "2026-12-10")
    }

    func testOlderServerShapeDecodes() throws {
        let json = """
        {"month":"2026-12","spent_pence":1500,"in_pence":0,"by_category":[],"unknown_share":0,
         "lisa":null,"bills":[],"late_pay":[{"shift_day":"2026-11-01","expected_by":"2026-11-15","days_late":19}]}
        """
        let p = try MoneyPayload.decode(Data(json.utf8))
        XCTAssertEqual(p.byAccount, [])
        XCTAssertEqual(p.expectedPay, [])
        XCTAssertNil(p.latePay[0].amountPence)
    }

    // MARK: - Timeline

    func testLatePayLeadsThenEverythingByDate() throws {
        let items = MoneyTimeline.items(try fixturePayload(), today: "2026-12-04")
        XCTAssertEqual(items.map(\.title), ["Shift pay", "Phone bill", "Gym membership", "Expected pay", "Rent"])
        XCTAssertEqual(items.map(\.chip), ["Late 5 days", "Today", "Mon 7 Dec", "Thu 10 Dec", "Tue 15 Dec"])
        XCTAssertEqual(items.map(\.warns), [true, false, false, false, false])
        XCTAssertEqual(items.map(\.amountPence), [12000, -2000, -2500, 18000, -60000])
    }

    func testLateShiftPayIsOneRowCountedFromTheOldest() {
        let p = MoneyPayload(month: "2026-12", spentPence: 0, inPence: 0, latePay: [
            .init(shiftDay: "2026-11-03", expectedBy: "2026-11-17", amountPence: 0, daysLate: 19),
            .init(shiftDay: "2026-11-19", expectedBy: "2026-12-03", amountPence: 0, daysLate: 3),
        ])
        let items = MoneyTimeline.items(p, today: "2026-12-06")
        XCTAssertEqual(items.map(\.title), ["Shift pay, 2 shifts"])
        XCTAssertEqual(items.map(\.chip), ["Late 19 days"])
        XCTAssertNil(items.first?.amountPence)
    }

    func testCrimsonOnlyOnceTheDayHasPassed() throws {
        let payload = try fixturePayload()
        // The phone bill is due on 4 Dec.
        func bill(_ today: String) throws -> MoneyTimelineItem {
            try XCTUnwrap(MoneyTimeline.items(payload, today: today).first { $0.title == "Phone bill" })
        }
        XCTAssertEqual(try bill("2026-12-05").chip, "Fri 4 Dec")
        XCTAssertTrue(try bill("2026-12-05").warns)
        XCTAssertFalse(try bill("2026-12-04").warns)
        XCTAssertEqual(try bill("2026-12-03").chip, "Tomorrow")
        XCTAssertFalse(try bill("2026-12-03").warns)
    }

    func testPayWithNoRateShowsNoSum() {
        let p = MoneyPayload(month: "2026-12", spentPence: 0, inPence: 0,
                             expectedPay: [.init(shiftDay: "2026-12-01", expectedBy: "2026-12-15", amountPence: 0)])
        XCTAssertNil(MoneyTimeline.items(p, today: "2026-12-04").first?.amountPence)
    }

    // MARK: - Formatting

    func testPounds() {
        XCTAssertEqual(MoneyFormat.pounds(0), "£0")
        XCTAssertEqual(MoneyFormat.pounds(5), "£0.05")
        XCTAssertEqual(MoneyFormat.pounds(52000), "£520")
        XCTAssertEqual(MoneyFormat.pounds(123456), "£1,234.56")
        XCTAssertEqual(MoneyFormat.pounds(123456789), "£1,234,567.89")
        XCTAssertEqual(MoneyFormat.pounds(-2000, signed: true), "−£20")
        XCTAssertEqual(MoneyFormat.pounds(12000, signed: true), "+£120")
    }

    func testDatesAndUpdatedLine() {
        XCTAssertEqual(MoneyFormat.day("2026-12-04"), "Fri 4 Dec")
        XCTAssertEqual(MoneyFormat.month("2026-12"), "December")
        XCTAssertEqual(MoneyFormat.firstOfMonth("2026-12"), "1 December")
        XCTAssertEqual(MoneyFormat.category("eating out"), "Eating out")
        let now = date("2026-12-04T12:00:00Z")
        XCTAssertEqual(MoneyFormat.updated(date("2026-12-04T08:10:00Z"), now: now), "Updated today at 08:10")
        XCTAssertEqual(MoneyFormat.updated(date("2026-12-03T21:40:00Z"), now: now), "Updated yesterday at 21:40")
        XCTAssertEqual(MoneyFormat.updated(date("2026-11-30T09:00:00Z"), now: now), "Updated Mon 30 Nov at 09:00")
        // London summer time: 07:10 UTC is 08:10 BST
        XCTAssertEqual(MoneyFormat.updated(date("2026-07-01T07:10:00Z"), now: date("2026-07-01T12:00:00Z")), "Updated today at 08:10")
        XCTAssertEqual(MoneyFormat.today(date("2026-07-01T23:30:00Z")), "2026-07-02")
    }

    // MARK: - Store

    func testStoreKeepsTheLastFiguresOnDiskAndAcrossLaunches() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("money-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var clock = date("2026-12-04T08:10:00Z")
        let store = MoneyStore(cacheURL: url, now: { clock })
        let payload = try fixturePayload()
        var calls = 0
        store.fetch = { calls += 1; return payload }
        await store.refresh()
        XCTAssertEqual(store.payload, payload)
        XCTAssertEqual(store.fetchedAt, clock)
        // within a minute: not asked again
        clock = clock.addingTimeInterval(30)
        await store.refresh()
        XCTAssertEqual(calls, 1)
        // a failure keeps the figures and their time
        clock = clock.addingTimeInterval(120)
        store.fetch = { throw APIError.offline }
        await store.refresh()
        XCTAssertTrue(store.lastFailed)
        XCTAssertEqual(store.payload, payload)
        XCTAssertEqual(store.fetchedAt, date("2026-12-04T08:10:00Z"))
        // a new launch reads them back
        let again = MoneyStore(cacheURL: url, now: { clock })
        XCTAssertEqual(again.payload, payload)
        XCTAssertEqual(again.fetchedAt, date("2026-12-04T08:10:00Z"))
        // forgetting the phone removes them
        again.set(nil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testMoneyCallThroughTheFixtureServer() async throws {
        let server = FixtureServer()
        let token = server.issueToken()
        let api = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { token })
        let payload = try await api.money()
        XCTAssertEqual(payload.spentPence, 31050)
        XCTAssertEqual(server.moneyRequestCount, 1)
        let stranger = APIClient(baseURL: server.baseURL, session: server.makeSession(), token: { "wrong" })
        do {
            _ = try await stranger.money()
            XCTFail("a wrong token must be refused")
        } catch {
            XCTAssertEqual(error as? APIError, .unauthorised)
        }
    }

    /// R3: a balance the server read long before the phone asked shows its own time.
    func testAnOldBankReadingShowsItsOwnTime() {
        let fetched = date("2026-12-06T18:00:00Z")
        XCTAssertNil(MoneyFormat.lastRead("2026-12-06T17:45:00.000Z", fetchedAt: fetched, now: fetched))
        XCTAssertNil(MoneyFormat.lastRead(nil, fetchedAt: fetched, now: fetched))
        XCTAssertEqual(MoneyFormat.lastRead("2026-12-06T08:14:00.000Z", fetchedAt: fetched, now: fetched),
                       "last read today at 08:14")
        XCTAssertEqual(MoneyFormat.lastRead("2026-12-05T21:40:00Z", fetchedAt: fetched, now: fetched),
                       "last read yesterday at 21:40")
    }

    /// Model the exact ordering of unpair and a late network answer without a timing-dependent sleep.
    func testLateAnswerCannotRestoreClearedCache() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("money-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = MoneyStore(cacheURL: url)
        let payload = try fixturePayload()
        store.set(.init(payload: payload, fetchedAt: Date()))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        store.fetch = { @MainActor [weak store] in
            store?.fetch = nil
            store?.set(nil)
            return payload
        }
        await store.refresh(force: true)
        XCTAssertNil(store.payload)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOldFailureCannotMarkNewPairingOffline() async throws {
        let store = MoneyStore(cacheURL: nil)
        let payload = try fixturePayload()
        store.fetch = { @MainActor [weak store] in
            store?.fetch = nil
            store?.set(nil)
            store?.fetch = { payload }
            await store?.refresh(force: true)
            throw APIError.offline
        }
        await store.refresh()
        XCTAssertEqual(store.payload, payload)
        XCTAssertFalse(store.lastFailed)
    }
}
