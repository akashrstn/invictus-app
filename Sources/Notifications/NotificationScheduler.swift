import Foundation
import UserNotifications

/// The few calls the scheduler makes on the notification center, so tests can use a fake.
protocol NotificationCenterClient: AnyObject {
    func removeAllPending()
    func add(_ request: UNNotificationRequest)
    func setCategories(_ categories: Set<UNNotificationCategory>)
    func requestAuthorization(options: UNAuthorizationOptions)
}

/// The real center.
final class SystemNotificationCenter: NotificationCenterClient {
    private let center = UNUserNotificationCenter.current()

    func removeAllPending() {
        center.removeAllPendingNotificationRequests()
    }

    func add(_ request: UNNotificationRequest) {
        center.add(request) { _ in }
    }

    func setCategories(_ categories: Set<UNNotificationCategory>) {
        center.setNotificationCategories(categories)
    }

    func requestAuthorization(options: UNAuthorizationOptions) {
        center.requestAuthorization(options: options) { _, _ in }
    }
}

/// Replaces every pending notification with the current plan. Runs after each successful sync, when
/// a block or a day's times are changed on the phone, and when the app comes to the front.
@MainActor
final class NotificationScheduler {
    private let center: NotificationCenterClient
    private let calendar: Calendar
    private var didSetUp = false

    init(center: NotificationCenterClient, calendar: Calendar = DayKey.calendar) {
        self.center = center
        self.calendar = calendar
    }

    /// The block category with its "Start timer" button (it opens the app).
    static var categories: Set<UNNotificationCategory> {
        let start = UNNotificationAction(identifier: NotificationPlan.startTimerAction, title: "Start Timer",
                                         options: [.foreground])
        let block = UNNotificationCategory(identifier: NotificationPlan.blockCategory, actions: [start],
                                           intentIdentifiers: [], options: [])
        return [block]
    }

    func schedule(blocks: [Block], now: Date, specialDates: [SpecialDate] = [],
                  known: PlanKnowledge = PlanKnowledge(), dayTimes: DayTimes = DayTimes()) {
        if !didSetUp {
            didSetUp = true
            center.setCategories(NotificationScheduler.categories)
            center.requestAuthorization(options: [.alert, .sound])
        }
        let plan = NotificationPlan.make(blocks: blocks, now: now, calendar: calendar, specialDates: specialDates,
                                         known: known, dayTimes: dayTimes)
        center.removeAllPending()
        for item in plan {
            center.add(NotificationScheduler.request(for: item, now: now))
        }
    }

    /// The request iOS keeps for one planned notification.
    static func request(for item: PlannedNotification, now: Date) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        if item.silent {
            content.sound = nil
            content.interruptionLevel = .passive
        } else {
            content.sound = UNNotificationSound.default
        }
        if let category = item.category { content.categoryIdentifier = category }
        if let blockId = item.blockId { content.userInfo = ["block_id": blockId] }
        if let opens = item.opens { content.userInfo["open"] = opens }

        let trigger: UNNotificationTrigger
        switch item.when {
        case .at(let date):
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now)),
                                                        repeats: false)
        }
        return UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
    }
}

/// Set as the notification center's delegate at launch. A tap on "Start timer" hands the block id
/// to `onStartTimer`; a tap on the evening or bedtime one calls `onOpenNight`; notifications that arrive
/// while the app is open still show as a banner.
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationResponder()

    @MainActor var onStartTimer: ((String) -> Void)?
    @MainActor var onOpenNight: (() -> Void)?
    /// "Rest Is Over" was tapped.
    @MainActor var onOpenGym: (() -> Void)?
    /// The Gym tab is the one in front.
    @MainActor var isGymInFront = false

    /// The block to start a timer for, when the response is the "Start timer" button.
    static func startTimerBlockId(actionIdentifier: String, userInfo: [AnyHashable: Any]) -> String? {
        guard actionIdentifier == NotificationPlan.startTimerAction else { return nil }
        guard let id = userInfo["block_id"] as? String, !id.isEmpty else { return nil }
        return id
    }

    /// Whether a tap on the notification itself (not a button, not a dismissal) opens Plan tomorrow.
    static func opensNight(actionIdentifier: String, userInfo: [AnyHashable: Any]) -> Bool {
        actionIdentifier == UNNotificationDefaultActionIdentifier
            && userInfo["open"] as? String == NotificationPlan.opensNight
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let userInfo = response.notification.request.content.userInfo
        if NotificationResponder.opensNight(actionIdentifier: action, userInfo: userInfo) {
            await openNight()
            return
        }
        if action == UNNotificationDefaultActionIdentifier, userInfo["open"] as? String == GymRestTimer.opensGym {
            await openGym()
            return
        }
        let blockId = NotificationResponder.startTimerBlockId(actionIdentifier: action, userInfo: userInfo)
        guard let blockId else { return }
        await deliver(blockId)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // The Gym tab shows the rest itself; a banner there would cover the way back.
        let inGym = await isGymInFront
        return notification.request.identifier == GymRestTimer.endNotificationId && inGym ? [.sound] : [.banner, .sound]
    }

    @MainActor private func openNight() {
        onOpenNight?()
    }

    @MainActor private func openGym() {
        onOpenGym?()
    }

    @MainActor private func deliver(_ blockId: String) {
        onStartTimer?(blockId)
    }
}
