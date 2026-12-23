import Foundation
import SwiftData

/// The `lock` object of a /sync answer: the server's lock inputs at its own clock, for its
/// `today` and `target_day`. Every key is optional, so an older server or the fixture server
/// that sends none is read as "nothing known".
struct LockRow: Decodable {
    let today: String?
    let targetDay: String?
    let planForTargetDay: Bool?
    let skipLogged: Bool?
    let timerOrGymRunning: Bool?
    let weekDone: Bool?
    let planForToday: Bool?
}

/// One row: the lock inputs the phone keeps so the lock works with no signal. The server's
/// part is overwritten by each sync that carries a `lock` object; the phone's part records
/// what was done on the phone (Not tonight, the week screen finished) until the server knows.
@Model
final class LockCache {
    @Attribute(.unique) var id: String
    // The server's part, as of `serverAt`.
    var serverToday: String? = nil
    var serverTargetDay: String? = nil
    var planForTargetDay: Bool = false
    var skipLogged: Bool = false
    var timerOrGymRunning: Bool = false
    var weekDone: Bool = false
    var planForToday: Bool = false
    var serverAt: Date? = nil
    // The phone's part.
    /// The target day "Not tonight" was sent for from this phone.
    var localSkipDay: String? = nil
    /// The target day whose Sunday week screen was finished on this phone.
    var localWeekDoneDay: String? = nil

    init() {
        self.id = LockCache.singleId
    }
}

extension LockCache {
    static let singleId = "lock"

    /// The single row, made on first use.
    static func current(in context: ModelContext) throws -> LockCache {
        if let found = try context.fetch(FetchDescriptor<LockCache>()).first { return found }
        let made = LockCache()
        context.insert(made)
        return made
    }

    /// Writes the server's lock inputs from a sync answer. The caller saves.
    static func store(_ row: LockRow, in context: ModelContext, at moment: Date) throws {
        let cache = try current(in: context)
        cache.serverToday = row.today
        cache.serverTargetDay = row.targetDay
        cache.planForTargetDay = row.planForTargetDay ?? false
        cache.skipLogged = row.skipLogged ?? false
        cache.timerOrGymRunning = row.timerOrGymRunning ?? false
        cache.weekDone = row.weekDone ?? false
        cache.planForToday = row.planForToday ?? false
        cache.serverAt = moment
    }

    /// The server's day was ahead of the clock when it answered: "Start new day" was pressed.
    var openedEarly: Bool {
        guard let serverToday, let serverAt else { return false }
        return serverToday > DayKey.key(for: serverAt)
    }

    var snapshot: LockSnapshot {
        LockSnapshot(today: serverToday, planForTargetDay: planForTargetDay, skipLogged: skipLogged,
                     timerOrGymRunning: timerOrGymRunning, weekDone: weekDone, planForToday: planForToday,
                     localSkipDay: localSkipDay, localWeekDoneDay: localWeekDoneDay)
    }
}

/// The cached row as plain values, for the pure derivation below.
struct LockSnapshot: Equatable {
    var today: String?
    var planForTargetDay = false
    var skipLogged = false
    var timerOrGymRunning = false
    var weekDone = false
    var planForToday = false
    var localSkipDay: String? = nil
    var localWeekDoneDay: String? = nil
}

/// What the phone knows right now that the server may not yet.
struct LockLocal: Equatable {
    /// Days with a skip_plan action still waiting in the queue.
    var queuedSkipDays: Set<String> = []
    /// A focus timer is running on this phone.
    var timerRunning = false
}

/// The lock inputs from the cache (pure: every value is passed in).
///
/// - plan for the target day / for today: a cached block on that day (only accepted plans'
///   blocks are synced), or the server's flag when its snapshot is for today;
/// - skip logged: a queued skip_plan for the target day, a skip sent from this phone for it,
///   or the server's flag;
/// - timer or gym running: the phone's focus timer, or the server's flag (a gym session);
/// - sunday: the open day is a Sunday (so the small hours of Monday count);
/// - week done: finished on this phone for the target day, or the server's flag.
/// The day is the open one (OpenDay), as on the server; `openDay` nil follows the clock. The server's
/// flags count only when its snapshot is for that day, so a snapshot from yesterday never unlocks
/// tonight. Once the next day is opened early the night is over, so nothing is left to plan.
/// Offline changes none of this.
enum LockInputsDeriver {
    static func derive(now: Date, blockDays: Set<String>, snapshot: LockSnapshot?, local: LockLocal,
                       openDay: String? = nil) -> LockInputs {
        let clock = DayKey.key(for: now)
        let today = openDay ?? clock
        let target = DayKey.key(today, addingDays: 1)
        let server = (snapshot?.today == today) ? snapshot : nil
        let base = LockInputs(
            planForTargetDay: today > clock || blockDays.contains(target) || (server?.planForTargetDay ?? false),
            skipLogged: server?.skipLogged ?? false,
            timerOrGymRunning: server?.timerOrGymRunning ?? false,
            sunday: LockDecider.isSunday(dayKey: today),
            weekDone: server?.weekDone ?? false,
            planForToday: blockDays.contains(today) || (server?.planForToday ?? false))
        return overlay(base, target: target, snapshot: snapshot, local: local)
    }

    /// Adds what this phone did to a set of inputs (also on top of `-lockInputs` in UI tests,
    /// so "Not tonight" lifts the lock there too).
    static func overlay(_ base: LockInputs, target: String, snapshot: LockSnapshot?, local: LockLocal) -> LockInputs {
        var inputs = base
        if local.queuedSkipDays.contains(target) || snapshot?.localSkipDay == target {
            inputs.skipLogged = true
        }
        if local.timerRunning { inputs.timerOrGymRunning = true }
        if snapshot?.localWeekDoneDay == target { inputs.weekDone = true }
        return inputs
    }
}
