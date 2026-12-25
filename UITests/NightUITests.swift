import XCTest

/// The night screen on the fixture server, opened from "Plan tomorrow" on Today (shown in fixture
/// mode at any hour while the night lock is off). `-fixtureTomorrow` starts with tomorrow holding only
/// its routines and a 14:00 lab, as the real server makes it a day early. A chunk picked earlier
/// (Module A, 10:00 to 11:30) goes on the day as the screen opens.
final class NightUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// In the evening, when he plans: with the gym over and the free evening on.
    private func launch(_ extra: [String] = [], at clock: String = "20:30") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", clock] + extra
        app.launch()
        return app
    }

    /// Today, then "Plan tomorrow", then waits for the night screen and its first sync.
    private func openNight(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        let entry = app.buttons["today.night"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.staticTexts["screen.night"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["night.step.review"].waitForExistence(timeout: 20))
    }

    private func openStep(_ key: String, in app: XCUIApplication) {
        let step = app.buttons["night.step.\(key)"]
        XCTAssertTrue(step.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(step, in: app, above: 300)
        step.tap()
        expectation(for: NSPredicate(format: "value == 'open'"), evaluatedWith: step)
        waitForExpectations(timeout: 20)
    }

    private func element(_ app: XCUIApplication, prefix: String, label: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", prefix, label))
            .firstMatch
    }

    private static let planned = ["-fixtureTomorrow", "-fixturePlannerTasks"]

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval = 20) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    /// The boards' chunks sit in a row along the foot of the screen: slides it until this one shows.
    /// Anything else is in the page.
    private func bring(_ row: XCUIElement, in app: XCUIApplication) {
        guard row.identifier.hasPrefix("night.chunk.") else { return TodayUITests.scrollTo(row, in: app, above: 300) }
        let edge = app.windows.firstMatch.frame.maxX
        var tries = 0
        while !(row.isHittable && row.frame.maxX < edge) && tries < 6 {
            app.scrollViews["night.tray"].swipeLeft(velocity: .slow)
            tries += 1
        }
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// Slides the knob at the foot across.
    static func slideDone(in app: XCUIApplication) {
        let slide = app.buttons["night.done"]
        slide.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 30, dy: 0))
            .press(forDuration: 0.1, thenDragTo: slide.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)))
    }

    /// Taps what is waiting and checks the time it got.
    private func place(_ id: String, says line: String, in app: XCUIApplication) {
        let row = app.buttons[id]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        bring(row, in: app)
        row.tap()
        let toast = app.staticTexts["night.toast"]
        let said = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", line), object: toast)
        if XCTWaiter().wait(for: [said], timeout: 10) != .completed {
            TodayUITests.report("no line says \(line)", in: app)
            XCTFail("no line says \(line)")
        }
        waitGone(row)
    }

    private func waitFor(_ format: String, _ element: XCUIElement, line: UInt = #line) {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: 20), .completed, format, line: line)
    }

    /// A block on the day being planned; Today, behind this screen, can have one of the same name.
    private func onTheDay(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["night.day"].firstMatch.descendants(matching: .button)
            .matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// The one that can be tapped: Today, behind this screen, has a button with the same name.
    private func front(_ id: String, value: String, in app: XCUIApplication) -> XCUIElement? {
        for _ in 0..<15 {
            let found = app.buttons.matching(identifier: id).allElementsBoundByIndex
                .first { $0.isHittable && $0.value as? String == value }
            if let found { return found }
            Thread.sleep(forTimeInterval: 1.0)
        }
        TodayUITests.report("no \(id) at \(value) to tap", in: app)
        return nil
    }

    private func waitValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 20) {
        expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    // MARK: - Planning

    /// The routines are already there: the screen still plans. Three taps fill the morning. With today
    /// over and tomorrow planned, tomorrow can be opened there and then, and shut again.
    func testOneTapPlacesInTheFirstFreeTime() {
        let app = launch(NightUITests.planned, at: "22:30")
        openNight(app)
        // The earlier pick is on the day (10:00), so its row has gone.
        waitGone(app.buttons["night.chunk.cmoda-03"])

        place("night.chunk.cmodb-01", says: "Module B: lab write-up intro is at 08:15.", in: app)
        place("night.chunk.guitar-02", says: "Guitar: second chord shape is at 08:45.", in: app)
        place("night.task.planner-book", says: "Return the library book is at 09:30.", in: app)

        NightUITests.slideDone(in: app)
        XCTAssertTrue(app.staticTexts["screen.today"].waitForExistence(timeout: 20))
        waitGone(app.staticTexts["screen.night"])

        let newDay = app.buttons["today.newDay"]
        XCTAssertTrue(newDay.waitForExistence(timeout: 20), "the new day is not offered")
        TodayUITests.scrollTo(newDay, in: app)
        newDay.tap()
        // Tomorrow goes by its weekday.
        let title = app.staticTexts["screen.today"]
        waitFor("exists == true AND label != 'Today'", title)
        waitFor("exists == true AND label ENDSWITH 'Is Open'", app.staticTexts["undo.toast"])
        app.buttons["undo.toast.action"].tap()
        waitFor("exists == true AND label == 'Today'", title)
    }

    func testUndoPutsAToDoBack() {
        let app = launch(NightUITests.planned)
        openNight(app)
        waitGone(app.buttons["night.chunk.cmoda-03"])
        place("night.task.planner-book", says: "Return the library book is at 08:15.", in: app)
        app.buttons["night.toast.action"].tap()
        if !app.buttons["night.task.planner-book"].waitForExistence(timeout: 15) {
            TodayUITests.report("the to-do did not come back", in: app)
            XCTFail("the to-do does not wait again")
        }
        // It can go on again.
        place("night.task.planner-book", says: "Return the library book is at 08:15.", in: app)
    }

    /// Swiped off the day, a to-do waits on the list again (a "not needed" one would be on none).
    func testSwipingAToDoOffPutsItBack() {
        let app = launch(NightUITests.planned)
        openNight(app)
        waitGone(app.buttons["night.chunk.cmoda-03"])
        place("night.task.planner-book", says: "Return the library book is at 08:15.", in: app)
        let card = TodayUITests.blockRows(in: app)
            .matching(NSPredicate(format: "label == 'Return the library book'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        var tries = 0
        while !card.isHittable && tries < 6 {
            app.swipeDown(velocity: .slow)
            tries += 1
        }
        Thread.sleep(forTimeInterval: 1.0)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: card.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
        waitGone(card)
        XCTAssertTrue(app.buttons["night.task.planner-book"].waitForExistence(timeout: 20))
    }

    /// A free slot on tomorrow opens the same sheet as on Today, with no Now line in the day.
    func testAFreeSlotCanBeFilled() {
        let app = launch(NightUITests.planned)
        openNight(app)
        let slot = app.buttons["today.free.11:30"]
        XCTAssertTrue(slot.waitForExistence(timeout: 20), "the earlier pick ends at 11:30")
        // Today, behind this screen, has a Now line of its own.
        let day = app.descendants(matching: .any)["night.day"]
        XCTAssertTrue(day.exists)
        XCTAssertFalse(day.descendants(matching: .any)["today.now"].exists)
        TodayUITests.scrollTo(slot, in: app, above: 300)
        slot.tap()
        XCTAssertTrue(app.staticTexts["screen.fill"].waitForExistence(timeout: 20))
        let chunk = app.buttons["fill.chunk.cmodb-01"]
        XCTAssertTrue(chunk.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(chunk, in: app, above: 300)
        chunk.tap()
        XCTAssertTrue(app.buttons["today.free.12:00"].waitForExistence(timeout: 20))
        waitGone(app.buttons["night.chunk.cmodb-01"])
    }

    func testTheClockPicksAnotherTime() {
        let app = launch(NightUITests.planned)
        openNight(app)
        waitGone(app.buttons["night.chunk.cmoda-03"])
        let clock = app.buttons["night.chunk.cmodb-01.time"]
        XCTAssertTrue(clock.waitForExistence(timeout: 20))
        bring(clock, in: app)
        clock.tap()
        XCTAssertTrue(app.staticTexts["screen.place"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["place.at.08:15"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["place.confirm"].isEnabled)
        app.buttons["place.at.11:30"].tap()
        waitGone(app.staticTexts["screen.place"])
        waitFor("exists == true AND label == 'Module B: lab write-up intro is at 11:30.'", app.staticTexts["night.toast"])
        waitGone(app.buttons["night.chunk.cmodb-01"])
        XCTAssertTrue(app.staticTexts["screen.night"].exists)
        // Its 30 minutes are taken on the day.
        XCTAssertTrue(app.buttons["today.free.12:00"].waitForExistence(timeout: 20))
    }

    // MARK: - Folded under it

    /// At 20:30 Module A and the gym are left over: the pile at the top drops one, takes it back and
    /// carries it. The wake wheel then sets tomorrow's time, and the review carries the gym.
    func testReviewCarriesOverWhatIsLeft() {
        let chapter = "Module A: read chapter 2", gym = "Gym: upper body"
        let app = launch(["-fixtureTomorrow", "-fixtureDayTimes"])
        openNight(app)

        let top = app.descendants(matching: .any)["night.left.top"].firstMatch
        XCTAssertTrue(top.waitForExistence(timeout: 20))
        waitFor("exists == true AND label CONTAINS '\(chapter)'", top)
        app.buttons["night.left.drop"].tap()
        waitFor("exists == true AND label CONTAINS '\(gym)'", top)
        waitFor("exists == true AND label == '\(chapter) is not needed.'", app.staticTexts["night.toast"])
        app.buttons["night.toast.action"].tap()
        waitFor("exists == true AND label CONTAINS '\(chapter)'", top)
        app.buttons["night.left.carry"].tap()
        waitFor("exists == true AND label CONTAINS '\(gym)'", top)
        XCTAssertTrue(onTheDay(chapter, in: app).waitForExistence(timeout: 20), "\(chapter) is not on tomorrow")

        spinTheWakeWheel(app)

        XCTAssertEqual(app.buttons["night.step.review"].value as? String, "closed", "planning comes first")
        openStep("review", in: app)
        XCTAssertTrue(element(app, prefix: "night.review.done.", label: "Porridge").waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, prefix: "night.review.left.", label: gym).exists)
        let carry = app.buttons["Carry over: \(gym)"]
        TodayUITests.scrollTo(carry, in: app, above: 300)
        carry.tap()
        waitGone(carry)
        XCTAssertTrue(onTheDay(gym, in: app).waitForExistence(timeout: 20), "\(gym) is not on tomorrow")
        let undo = app.buttons["night.toast.action"]
        XCTAssertTrue(undo.waitForExistence(timeout: 20))
        undo.tap()
        XCTAssertTrue(carry.waitForExistence(timeout: 20), "Undo did not put it back")
    }

    /// Up two rows on the wheel, half an hour later (36 points a row; it may roll on a row).
    private func spinTheWakeWheel(_ app: XCUIApplication) {
        guard let tile = front("times.wake", value: "08:00", in: app) else { return XCTFail("no wake time to tap") }
        // High on the page: the wheel opens under it, and must stay clear of the foot of the screen.
        // Scrolling once it is open could turn it.
        TodayUITests.scrollTo(tile, in: app, above: 420)
        tile.tap()
        let wheel = app.descendants(matching: .any)["times.wake.wheel"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 20))
        XCTAssertEqual(wheel.value as? String, "08:00")
        Thread.sleep(forTimeInterval: 1.0)
        let grip = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: -72)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        waitFor("value != '08:00'", wheel)
        let up = wheel.value as? String ?? ""
        XCTAssertGreaterThan(up, "08:00", "pulled up is later")
        waitFor("exists == true AND label == 'Wake Up Set to \(up)'", app.staticTexts["night.toast"])
        app.buttons["times.close"].tap()
        waitGone(wheel)
        XCTAssertNotNil(front("times.wake", value: up, in: app), "the tile does not show \(up)")
    }

    func testGymSplit() {
        let app = launch()
        openNight(app)
        openStep("extras", in: app)
        let upper = app.buttons["night.gym.upper-a"]
        let lower = app.buttons["night.gym.lower-a"]
        XCTAssertTrue(upper.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(upper, in: app, above: 300)
        upper.tap()
        waitValue(upper, "picked")
        TodayUITests.scrollTo(lower, in: app, above: 300)
        lower.tap()
        waitValue(lower, "picked")
        waitValue(upper, "not picked")
    }

    /// N6 and N8 task 4: the review inbox at the top of the inbox step. A draft is approved, a
    /// next step with no area is binned, and each leaves the list once the server has it.
    func testReviewInboxApproveAndBin() {
        let app = launch()
        openNight(app)
        openStep("inbox", in: app)

        let draft = app.descendants(matching: .any)["night.review.item.draft-cmoda-04"]
        XCTAssertTrue(draft.waitForExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["night.review.item.rvc-cap-seed-1"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["night.review.sorted.cap-seed-2"].exists)
        // N7: a summarised link shows its summary, folded until opened.
        let summary = app.descendants(matching: .any)["night.review.rvc-cap-seed-3.summary"]
        TodayUITests.scrollTo(summary, in: app, above: 300)
        XCTAssertTrue(summary.exists)
        XCTAssertFalse(app.staticTexts["5. Practise five minutes a day."].exists, "folded")
        let toggle = app.buttons["night.review.rvc-cap-seed-3.summary.toggle"]
        TodayUITests.scrollTo(toggle, in: app, above: 300)
        toggle.tap()
        XCTAssertTrue(app.staticTexts["5. Practise five minutes a day."].waitForExistence(timeout: 20))

        let approve = app.buttons["night.review.draft-cmoda-04.approve"]
        TodayUITests.scrollTo(approve, in: app, above: 300)
        approve.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: draft)
        waitForExpectations(timeout: 20)

        let loft = app.descendants(matching: .any)["night.review.item.rv-seed-ns"]
        let bin = app.buttons["night.review.rv-seed-ns.bin"]
        XCTAssertTrue(bin.waitForExistence(timeout: 20))
        TodayUITests.scrollTo(bin, in: app, above: 300)
        bin.tap()
        // Nothing brings this one back, so it asks first.
        let sure = app.buttons["Bin It"]
        XCTAssertTrue(sure.waitForExistence(timeout: 20))
        sure.tap()
        if !loft.waitForNonExistence(timeout: 15) {
            print("screen missing: the binned item is still there; bin at \(bin.frame)\n\(app.debugDescription)")
            XCTFail("the binned item is still listed")
        }

        // A capture can come back.
        let capture = app.descendants(matching: .any)["night.review.item.rvc-cap-seed-1"]
        let binCapture = app.buttons["night.review.rvc-cap-seed-1.bin"]
        TodayUITests.scrollTo(binCapture, in: app, above: 300)
        binCapture.tap()
        XCTAssertTrue(capture.waitForNonExistence(timeout: 20))
        let undo = app.buttons["night.toast.action"]
        XCTAssertTrue(undo.waitForExistence(timeout: 20))
        undo.tap()
        XCTAssertTrue(capture.waitForExistence(timeout: 20))
    }
}
