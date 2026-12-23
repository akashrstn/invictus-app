import Foundation
import SwiftData

/// A row of the server's `day_settings` table: the times he set for one day, "HH:MM" on the London
/// clock. Nil is the usual time, so a row with neither is the same as no row.
@Model
final class DaySetting {
    @Attribute(.unique) var day: String
    var wakeTime: String?
    var sleepTime: String?
    var changedAt: String?
    var version: Int?

    init(day: String, wakeTime: String? = nil, sleepTime: String? = nil, changedAt: String? = nil,
         version: Int? = nil) {
        self.day = day
        self.wakeTime = wakeTime
        self.sleepTime = sleepTime
        self.changedAt = changedAt
        self.version = version
    }
}

extension DayTimes {
    /// The rules on what the phone has cached.
    init(rows: [DaySetting], settings: [Setting]) {
        self.init()
        for row in rows where row.wakeTime != nil || row.sleepTime != nil {
            saved[row.day] = Saved(wake: row.wakeTime, sleep: row.sleepTime)
        }
        usualWake = settings.first { $0.key == DayTimes.usualWakeKey }?.value
        usualSleep = settings.first { $0.key == DayTimes.usualSleepKey }?.value
    }
}
