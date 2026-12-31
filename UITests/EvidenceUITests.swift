import XCTest

/// Screenshots of the three journeys (start a task, replan a missed block, return to the current
/// task) and the main states, light and dark, written to SNAPSHOT_DIR for the before/after
/// contact sheet. Skipped unless PERF=1, like the performance runs.
final class EvidenceUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PERF"] == "1", "PERF=1 takes the evidence screenshots")
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !folder.isEmpty else { return }
        let directory = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("ui", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: directory.appendingPathComponent(name + ".png"))
    }

    private func launch(clock: String, scheme: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixtureServer", "-resetState", "-fixtureClock", clock, "-scheme", scheme] + extra
        app.launch()
        _ = TodayUITests.blockRows(in: app).firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    /// Journey 1 and 3: Today at 08:20, open the timer for the current block, back to Today.
    func testStartAndReturn() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "08:20", scheme: scheme)
            shot("j1-today-\(scheme)")
            let open = PerfUITests.timerButton(in: app)
            if open.waitForExistence(timeout: 10) {
                open.tap()
                _ = app.descendants(matching: .any)["timer.screen"].waitForExistence(timeout: 10)
                Thread.sleep(forTimeInterval: 1.0)
                shot("j1-timer-\(scheme)")
                app.buttons["timer.close"].tap()
                XCTAssertTrue(app.descendants(matching: .any)["timer.screen"].waitForNonExistence(timeout: 20), "the timer closes")
                Thread.sleep(forTimeInterval: 1.0)
                shot("j3-back-\(scheme)")
            }
            app.buttons["you"].tap()
            _ = app.descendants(matching: .any)["goals.row.today.0"].waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 1.0)
            shot("you-\(scheme)")
            app.terminate()
        }
    }

    /// Journey 2: at 16:10 Module A and lunch were missed; replan.
    func testReplanMissed() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "16:10", scheme: scheme, extra: ["-fixturePlan"])
            shot("j2-missed-\(scheme)")
            let keep = app.buttons["today.keepTimes"]
            if keep.waitForExistence(timeout: 5) {
                TodayUITests.scrollTo(keep, in: app)
                shot("j2-times-\(scheme)")
                let chapter = TodayUITests.blockRows(in: app).matching(NSPredicate(format: "label == 'Module A: read chapter 2'")).firstMatch
                chapter.swipeRight(velocity: .fast)
                if app.buttons["when.set"].waitForExistence(timeout: 10) {
                    Thread.sleep(forTimeInterval: 1.0)
                    shot("j2-popup-\(scheme)")
                    app.buttons["when.cancel"].tap()
                    Thread.sleep(forTimeInterval: 1.0)
                }
                keep.tap()
                Thread.sleep(forTimeInterval: 3.0)
                shot("j2-after-\(scheme)")
                XCTAssertFalse(keep.exists, "nothing is missed any more")
            }
            app.terminate()
        }
    }

    /// The card outside the app: in the island, held open, and on the Lock Screen.
    /// Read it on the macos-26 Macs: on the Intel ones the simulator leaves the island empty (28 Dec 2026).
    func testLiveCard() {
        let app = launch(clock: "08:20", scheme: "dark", extra: ["-liveCard"])
        let start = PerfUITests.timerButton(in: app)
        guard start.waitForExistence(timeout: 10) else { return XCTFail("nothing to start") }
        start.tap()
        _ = app.descendants(matching: .any)["timer.screen"].waitForExistence(timeout: 10)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The first drawing by the widget's own process takes a slow simulator many seconds.
        Thread.sleep(forTimeInterval: 25)
        shot("live-1-island")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).press(forDuration: 1.2)
        Thread.sleep(forTimeInterval: 4)
        shot("live-2-open")
        XCUIDevice.shared.press(.home)
        let lock = NSSelectorFromString("pressLockButton")
        if XCUIDevice.shared.responds(to: lock) {
            XCUIDevice.shared.perform(lock)
            Thread.sleep(forTimeInterval: 2)
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 3)
            shot("live-3-locked")
            let done = springboard.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 20) {
                done.tap()
                Thread.sleep(forTimeInterval: 5)
                shot("live-4-done")
            } else {
                XCTFail("the card has no button")
            }
        }
        app.activate()
        Thread.sleep(forTimeInterval: 3)
        shot("live-5-back")
        XCTAssertFalse(app.descendants(matching: .any)["timer.screen"].exists, "Done on the card ended the block")
        app.terminate()
    }

    /// The card on the Lock Screen while the timer runs, with Pause, and then paused. Started on the phone:
    /// the laptop in the fixture server would end it while the phone is locked. On macos-26, as above.
    func testLaptopCard() {
        let app = launch(clock: "08:20", scheme: "dark", extra: ["-liveCard", "-fixtureTimer"])
        let start = PerfUITests.timerButton(in: app)
        guard start.waitForExistence(timeout: 10) else { return XCTFail("nothing to start") }
        start.tap()
        XCTAssertTrue(app.buttons["timer.pause"].waitForExistence(timeout: 20))
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        Thread.sleep(forTimeInterval: 25)
        let lock = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: lock) else { return XCTFail("this simulator cannot be locked") }
        XCUIDevice.shared.perform(lock)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        shot("laptop-1-running")
        let pause = springboard.buttons["Pause"].firstMatch
        guard pause.waitForExistence(timeout: 20) else { return XCTFail("the card has no Pause") }
        pause.tap()
        XCTAssertTrue(springboard.buttons["Resume"].firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 3)
        shot("laptop-2-paused")
        app.terminate()
    }

    /// Wake Up in the evening: tomorrow's, on the sheet and then on Today.
    func testWakeTomorrow() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "18:29", scheme: scheme, extra: ["-fixtureDayTimes"])
            let wake = app.buttons["times.wake"]
            guard wake.waitForExistence(timeout: 20) else { return XCTFail("no wake time") }
            wake.tap()
            guard app.buttons["dayTime.set"].waitForExistence(timeout: 10) else { return XCTFail("no sheet") }
            app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "09")
            Thread.sleep(forTimeInterval: 1)
            shot("wt1-sheet-\(scheme)")
            app.buttons["dayTime.set"].tap()
            Thread.sleep(forTimeInterval: 1.5)
            shot("wt2-today-\(scheme)")
            app.terminate()
        }
    }

    /// Back after some quiet days, in the gap before the gym.
    func testWelcomeBack() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "16:10", scheme: scheme, extra: ["-fixtureAway"])
            shot("w-back-\(scheme)")
            app.terminate()
        }
    }

    /// Free the rest of today: the button, the sheet and the calm card.
    func testFreeRest() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "08:20", scheme: scheme)
            shot("r-button-\(scheme)")
            let button = app.buttons["today.freeRest"]
            TodayUITests.scrollTo(button, in: app)
            button.tap()
            _ = app.staticTexts["screen.freeRest"].waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 1.5)
            shot("r-sheet-\(scheme)")
            FreeRestUITests.slide(in: app)
            _ = app.staticTexts["rest.title"].waitForExistence(timeout: 10)
            Thread.sleep(forTimeInterval: 1.5)
            shot("r-free-\(scheme)")
            app.terminate()
        }
    }

    /// Large text (accessibility XXXL), early morning, and the evening.
    func testStates() {
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        for scheme in ["light", "dark"] {
            var app = launch(clock: "08:20", scheme: scheme, extra: big)
            shot("s-axxxl-\(scheme)")
            app.terminate()
            app = launch(clock: "06:30", scheme: scheme)
            shot("s-early-\(scheme)")
            app.terminate()
        }
        let app = launch(clock: "08:20", scheme: "dark", extra: ["-fixtureOffline"])
        Thread.sleep(forTimeInterval: 2)
        shot("s-offline-dark")
        app.terminate()
    }

    /// Plan tomorrow in the evening: the pile, the wheels, the tray and the slide, each moved by a finger.
    func testPlanTomorrow() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "20:30", scheme: scheme, extra: ["-fixtureTomorrow", "-fixturePlannerTasks", "-fixtureDayTimes"])
            let entry = app.buttons["today.night"]
            TodayUITests.scrollTo(entry, in: app)
            entry.tap()
            XCTAssertTrue(app.staticTexts["screen.night"].waitForExistence(timeout: 20))
            Thread.sleep(forTimeInterval: 2)
            shot("n1-open-\(scheme)")
            let top = app.descendants(matching: .any)["night.left.top"].firstMatch
            if top.waitForExistence(timeout: 5) {
                let before = top.label
                let from = top.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
                from.press(forDuration: 0.05, thenDragTo: top.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)))
                Thread.sleep(forTimeInterval: 1)
                shot("n2-flung-\(scheme)")
                XCTAssertNotEqual(top.label, before, "the card goes")
            }
            shot("n2b-shut-\(scheme)")
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            shot("n4-day-\(scheme)")
            app.swipeDown(velocity: .slow)
            app.swipeDown(velocity: .slow)
            // Today, behind this screen, has its own.
            let tiles = app.buttons.matching(identifier: "times.wake")
            guard let tile = tiles.allElementsBoundByIndex.first(where: { $0.isHittable }) else {
                TodayUITests.report("no wake tile in reach", in: app)
                return XCTFail("no wake tile in reach")
            }
            XCTAssertEqual(tile.value as? String, "08:00", "a scroll changes no time")
            tile.tap()
            Thread.sleep(forTimeInterval: 1)
            let wheel = app.descendants(matching: .any)["times.wake.wheel"].firstMatch
            if wheel.waitForExistence(timeout: 5) {
                let before = wheel.value as? String
                let from = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -72)), withVelocity: .slow, thenHoldForDuration: 0.3)
                Thread.sleep(forTimeInterval: 1.5)
                XCTAssertNotEqual(wheel.value as? String, before, "the wheel follows the finger")
                shot("n3-wheel-\(scheme)")
            } else {
                XCTFail("no wheels")
            }
            NightUITests.slideDone(in: app)
            XCTAssertTrue(app.staticTexts["screen.night"].waitForNonExistence(timeout: 20), "the slide confirms")
            app.terminate()
        }
    }

    /// The + menu, a block opened in place, another time for it, two messages, and the other tabs.
    func testSmallThings() {
        for scheme in ["light", "dark"] {
            let app = launch(clock: "11:00", scheme: scheme)
            app.buttons["plus"].tap()
            Thread.sleep(forTimeInterval: 1)
            shot("p1-menu-\(scheme)")
            app.buttons["plus.task"].tap()
            Thread.sleep(forTimeInterval: 2)
            shot("p2-task-\(scheme)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            Thread.sleep(forTimeInterval: 1.5)
            let gym = TodayUITests.blockRows(in: app).matching(NSPredicate(format: "label == 'Gym: upper body'")).firstMatch
            if gym.waitForExistence(timeout: 5) {
                TodayUITests.scrollTo(gym, in: app)
                shot("p3-rows-\(scheme)")
                gym.tap()
                Thread.sleep(forTimeInterval: 1)
                shot("p4-opened-\(scheme)")
                gym.tap()
                Thread.sleep(forTimeInterval: 1)
                gym.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
                    .press(forDuration: 0.05, thenDragTo: gym.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
                let ruler = app.descendants(matching: .any)["reschedule.picker"].firstMatch
                if ruler.waitForExistence(timeout: 10) {
                    let before = ruler.value as? String
                    let from = ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4))
                    from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -66, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
                    Thread.sleep(forTimeInterval: 1)
                    XCTAssertNotEqual(ruler.value as? String, before, "the ruler follows the finger")
                    shot("p5-ruler-\(scheme)")
                    app.buttons["reschedule.move"].tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    shot("p6-moved-\(scheme)")
                    XCTAssertFalse(app.buttons["reschedule.move"].exists, "the move closes the sheet")
                } else {
                    XCTFail("no ruler")
                }
            }
            for tab in ["gym", "money"] {
                app.buttons["tab.\(tab)"].tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("p7-\(tab)-\(scheme)")
            }
            app.terminate()
        }
    }

    /// A workout on the real screen, at the usual and at the largest text size.
    func testGymWorkout() {
        for (size, name) in [("UICTContentSizeCategoryL", "usual"), ("UICTContentSizeCategoryAccessibilityXXXL", "largest")] {
            let app = launch(clock: "16:10", scheme: "dark", extra: ["-UIPreferredContentSizeCategoryName", size])
            func tap(_ id: String, then name: String? = nil) {
                let button = app.buttons[id]
                guard button.waitForExistence(timeout: 10) else { return XCTFail("no \(id)") }
                button.tap()
                Thread.sleep(forTimeInterval: 1.5)
                if let name { shot(name) }
            }
            tap("tab.gym", then: "gym-1-day-\(name)")
            tap("gym.split.Arms and core", then: "gym-2-pair-day-\(name)")
            tap("gym.start", then: "gym-3-set-\(name)")
            tap("gym.weight.value", then: "gym-4-keypad-\(name)")
            tap("gym.keypad.use")
            tap("gym.log.swap", then: "gym-5-swap-\(name)")
            app.swipeDown(velocity: .fast)
            Thread.sleep(forTimeInterval: 1)
            tap("gym.saveSet", then: "gym-6-second-\(name)")
            tap("gym.saveSet", then: "gym-7-rest-\(name)")
            tap("gym.log.rest.skip")
            tap("gym.log.day", then: "gym-8-list-\(name)")
            app.swipeUp()
            tap("gym.sheet.finish", then: "gym-9-recap-\(name)")
            app.terminate()
        }
    }

    /// The planner's pages: a birthday on Today, the year ring, the calendar, deadlines, a board and the forms.
    func testPlanPages() {
        for scheme in ["dark", "light"] {
            let app = launch(clock: "11:00", scheme: scheme, extra: ["-fixturePlannerTasks", "-fixturePlan"])
            shot("plan-today-\(scheme)")
            func back() {
                app.navigationBars.buttons.firstMatch.tap()
                Thread.sleep(forTimeInterval: 0.8)
            }
            app.buttons["you"].tap()
            for page in ["specialDays", "calendar", "deadlines", "boards", "deleted"] {
                let row = app.buttons["you.\(page)"]
                guard row.waitForExistence(timeout: 10) else { continue }
                TodayUITests.scrollTo(row, in: app)
                if page == "specialDays" { shot("plan-you-\(scheme)") }
                row.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("plan-\(page)-\(scheme)")
                let adds = ["specialDays": "special.add", "calendar": "calendar.add", "deadlines": "deadlines.add"]
                if let add = adds[page] {
                    app.buttons[add].tap()
                    _ = app.buttons["form.save"].waitForExistence(timeout: 10)
                    Thread.sleep(forTimeInterval: 0.8)
                    shot("plan-\(page)-form-\(scheme)")
                    app.buttons["form.cancel"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                }
                if page == "boards" {
                    app.buttons["board.education"].tap()
                    Thread.sleep(forTimeInterval: 1)
                    shot("plan-board-\(scheme)")
                    app.buttons["card.card-read.open"].tap()
                    _ = app.buttons["form.save"].waitForExistence(timeout: 10)
                    Thread.sleep(forTimeInterval: 0.8)
                    shot("plan-card-\(scheme)")
                    app.buttons["form.cancel"].tap()
                    Thread.sleep(forTimeInterval: 0.8)
                    back()
                }
                back()
            }
            app.terminate()
        }
    }
}
