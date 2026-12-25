import XCTest

extension XCUIElement {
    /// Like waitForExistence, but looks at once: Apple's sleeps a full second before its first look,
    /// even when the element is already there (measured on CI, about 270 waits in the suite).
    func shows(within timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        var pause = 0.2
        while true {
            if exists { return true }
            let left = end.timeIntervalSinceNow
            if left <= 0 { return false }
            Thread.sleep(forTimeInterval: min(pause, left))
            pause = min(pause * 1.5, 1)
        }
    }

    /// Taps once two looks in a row find it in the same place. Mid-slide or mid-growth the tap can land
    /// beside it: the quick look above found a row of the + menu while the menu was still growing.
    func tapWhenStill() {
        var last = frame
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.2)
            let now = frame
            if now == last { break }
            last = now
        }
        tap()
    }
}
