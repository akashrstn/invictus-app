import XCTest

extension XCUIElement {
    /// Like waitForExistence, but looks at once: Apple's sleeps a full second before its first look,
    /// even when the element is already there (measured on CI, about 270 waits in the suite).
    /// Waits of 5 s and more get double the time: GitHub's Macs are sometimes that slow, and an
    /// element that is there costs nothing extra.
    func shows(within timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout >= 5 ? timeout * 2 : timeout)
        var pause = 0.2
        while true {
            if exists { return true }
            let left = end.timeIntervalSinceNow
            if left <= 0 { return false }
            Thread.sleep(forTimeInterval: min(pause, left))
            pause = min(pause * 1.5, 1)
        }
    }
}
