import Foundation
import Observation
import UserNotifications

/// The rest after a saved set.
struct GymRest: Codable, Equatable {
    var exercise: String
    var setNo: Int
    /// What comes after it: "Set 2 of Cable row".
    var next: String
    var startedAt: Date
    var seconds: Int
    /// That set, for the card on the Lock Screen (nil in older saves).
    var set: GymNextSet? = nil
    /// The length his plan gives. Changing it is for this rest only: the plan counts again next time.
    var isPlanned: Bool? = nil
    /// The set he rests from.
    var from: GymSpot? = nil

    var endsAt: Date { startedAt.addingTimeInterval(TimeInterval(seconds)) }

    /// Whole seconds left, never below zero.
    func secondsLeft(at date: Date) -> Int { max(0, Int(endsAt.timeIntervalSince(date).rounded(.up))) }

    func isOver(at date: Date) -> Bool { date >= endsAt }

    /// How much of the rest has passed, 0 to 1.
    func passed(at date: Date) -> Double {
        guard seconds > 0 else { return 1 }
        return min(1, max(0, date.timeIntervalSince(startedAt) / Double(seconds)))
    }
}

/// Counts the rest between sets. Saving a set starts it; each exercise keeps the length he last gave
/// it. Only on this phone: the server hears nothing of it.
@MainActor
@Observable
final class GymRestTimer {
    static let restKey = "gym.rest"
    static let lengthsKey = "gym.rest.lengths"
    nonisolated static let endNotificationId = "gym.rest.end"
    nonisolated static let opensGym = "gym"
    /// Two minutes until he changes it.
    static let usual = 120
    static let step = 15
    static let range = 15...600
    /// "Rest is over" goes by itself after this long. Late enough that the rows under it do not move
    /// up while he is reaching for one.
    static let lingers: TimeInterval = 600

    private(set) var rest: GymRest?
    /// Exercise name -> seconds.
    private var lengths: [String: Int]

    /// The rest began, changed or ended.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let systemFeatures: Bool
    @ObservationIgnored private let now: () -> Date

    /// `defaults` nil keeps nothing between launches. `systemFeatures` false makes no notification
    /// (unit tests and fixture mode).
    init(defaults: UserDefaults?, systemFeatures: Bool, now: @escaping () -> Date = { AppClock.now() }) {
        self.defaults = defaults
        self.systemFeatures = systemFeatures
        self.now = now
        lengths = defaults?.dictionary(forKey: GymRestTimer.lengthsKey) as? [String: Int] ?? [:]
        if let data = defaults?.data(forKey: GymRestTimer.restKey),
           let saved = try? JSONDecoder().decode(GymRest.self, from: data),
           now() < saved.endsAt.addingTimeInterval(GymRestTimer.lingers) {
            rest = saved
        }
    }

    func length(for exercise: String) -> Int { lengths[exercise] ?? GymRestTimer.usual }

    /// A set was saved. `next` nil: nothing is left to rest for. `planned` is the rest his plan gives,
    /// 0 for none; nil when it does not say, and then the length he last gave this exercise counts.
    func start(exercise: String, setNo: Int, next: String?, set: GymNextSet? = nil, planned: Int? = nil, from: GymSpot? = nil) {
        guard let next, planned != 0 else { return stop() }
        clearDelivered()
        rest = GymRest(exercise: exercise, setNo: setNo, next: next, startedAt: now(),
                       seconds: planned ?? length(for: exercise), set: set, isPlanned: planned == nil ? nil : true, from: from)
        save()
        scheduleEnd()
    }

    /// Longer or shorter, now and the next time on this exercise. Taking off more than is left ends it.
    func change(by seconds: Int) {
        guard var current = rest, !current.isOver(at: now()) else { return }
        let range = GymRestTimer.range
        current.seconds = min(range.upperBound, max(range.lowerBound, current.seconds + seconds))
        rest = current
        if current.isPlanned != true {
            lengths[current.exercise] = current.seconds
            defaults?.set(lengths, forKey: GymRestTimer.lengthsKey)
        }
        save()
        scheduleEnd()
    }

    func stop() {
        guard rest != nil else { return }
        rest = nil
        save()
        cancelEnd()
        clearDelivered()
    }

    /// What follows has changed: he picked the other exercise, or took a set back.
    func setNext(_ next: String?, set: GymNextSet? = nil) {
        guard var current = rest, let next, current.next != next || current.set != set else { return }
        current.next = next
        current.set = set
        rest = current
        save()
        scheduleEnd()
    }

    /// The set was taken back, so there is nothing to rest from.
    func setCleared(exercise: String, setNo: Int) {
        if rest?.exercise == exercise && rest?.setNo == setNo { stop() }
    }

    /// Rebuilding the block notifications removes every pending one; this puts the rest's back.
    func rescheduleEnd() {
        if rest != nil { scheduleEnd() }
    }

    /// "1:45"
    nonisolated static func clock(_ seconds: Int) -> String {
        "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)"
    }

    /// "1 minute 45 seconds"
    nonisolated static func spoken(_ seconds: Int) -> String {
        let minutes = seconds / 60, rest = seconds % 60
        var parts: [String] = []
        if minutes > 0 { parts.append(minutes == 1 ? "1 minute" : "\(minutes) minutes") } // spoken
        if rest > 0 || minutes == 0 { parts.append(rest == 1 ? "1 second" : "\(rest) seconds") } // spoken
        return parts.joined(separator: " ")
    }

    // MARK: - Pieces

    private func save() {
        onChange?()
        guard let defaults else { return }
        if let rest, let data = try? JSONEncoder().encode(rest) {
            defaults.set(data, forKey: GymRestTimer.restKey)
        } else {
            defaults.removeObject(forKey: GymRestTimer.restKey)
        }
    }

    private func scheduleEnd() {
        cancelEnd()
        guard systemFeatures, let rest else { return }
        let seconds = rest.endsAt.timeIntervalSince(now())
        guard seconds > 0 else { return }
        let message = UNMutableNotificationContent()
        message.body = "Rest Is Over. Next: \(rest.next)"
        message.sound = UNNotificationSound.default
        message.userInfo = ["open": GymRestTimer.opensGym]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: GymRestTimer.endNotificationId, content: message, trigger: trigger)) { _ in }
    }

    /// An old "Rest is over" on the lock screen.
    private func clearDelivered() {
        guard systemFeatures else { return }
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: [GymRestTimer.endNotificationId])
    }

    private func cancelEnd() {
        guard systemFeatures else { return }
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [GymRestTimer.endNotificationId])
    }
}
