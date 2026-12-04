import Foundation

/// The app's clock. Normally the real time. In fixture mode, `-fixtureClock HH:MM` moves it to
/// that London time today (it keeps ticking from there), so UI tests, screenshots and the
/// performance runs see the same day whatever time the CI runner starts. Never set for a real
/// server: the offset stays 0.
enum AppClock {
    /// Seconds added to the real clock, a whole number of minutes.
    nonisolated(unsafe) static var offset: TimeInterval = 0

    static func now() -> Date { Date().addingTimeInterval(offset) }

    /// A date from a TimelineView or a timer, moved by the same offset.
    static func shifted(_ date: Date) -> Date { date.addingTimeInterval(offset) }

    /// Sets the offset from `-fixtureClock HH:MM` (fixture mode only).
    static func configure(fixtureServer: Bool, clock: String?, real: Date = Date()) {
        offset = 0
        guard fixtureServer, let clock else { return }
        offset = AppClock.offset(for: clock, real: real) ?? 0
    }

    /// The whole minutes from `real` to HH:MM on real's London day.
    static func offset(for clock: String, real: Date) -> TimeInterval? {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]),
              let target = DayKey.date(day: DayKey.key(for: real), hour: parts[0], minute: parts[1]) else { return nil }
        return (target.timeIntervalSince(real) / 60).rounded() * 60
    }
}
