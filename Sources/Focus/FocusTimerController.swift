import Foundation
import Observation
import UserNotifications

extension BlockArea {
    /// The area colour as "#RRGGBB" for the widget. The neutral area uses
    /// the dark muted grey, which reads on the lock screen's dark background.
    var activityHex: String {
        switch self {
        case .education: return Tokens.Hex.education
        case .faith: return Tokens.Hex.faith
        case .interests: return Tokens.Hex.interests
        case .free: return Tokens.Hex.free
        case .adventures: return Tokens.Hex.adventures
        case .applications: return Tokens.Hex.applications
        case .neutral: return Tokens.Hex.darkMuted
        }
    }

    /// The name on the timer's chip.
    var title: String {
        switch self {
        case .education: return "Education"
        case .faith: return "Faith"
        case .interests: return "Interests"
        case .free: return "Free time" // not a label
        case .adventures: return "Adventures"
        case .applications: return "Applications"
        case .neutral: return "Fixed"
        }
    }
}

/// Runs the focus timer: one at a time, saved so a relaunch shows it again.
/// Start queues `start_timer`, +25 min queues `extend_timer`, Done and Not needed queue
/// `stop_timer` and then tick (or mark not needed) the block; Replan goes back to Today and
/// opens the per-block replan sheet. With `systemFeatures` on, it also sets one plain
/// local notification at the end. The card on the Lock Screen is LiveCard's.
@MainActor
@Observable
final class FocusTimerController {
    static let defaultsKey = "focus.timer"
    static let endNotificationId = "focus.end"
    /// A saved timer that ended longer ago than this is not shown again after a relaunch.
    static let forgetAfter: TimeInterval = 6 * 3600

    private(set) var timer: FocusTimerState?
    /// The timer screen is showing. Closing it leaves the timer running; Open timer brings it back.
    var isPresented = false

    /// The queue the timer's actions go through; set by AppModel while an engine runs.
    @ObservationIgnored var actions: BlockActions? {
        didSet { stopForgotten() }
    }

    /// The timer began, was made longer or ended: the card and the widget show its time.
    @ObservationIgnored var onChange: (() -> Void)?

    /// The server names the timer that runs and counts it (`timer` in its `can`). Set by AppModel.
    @ObservationIgnored var followsServer: @MainActor () -> Bool = { false }

    /// The last timer that came running from elsewhere on another block than the one before: TabShell
    /// opens its screen where that disturbs nothing.
    private(set) var arrivedId: String?
    /// The block of the last timer here, once that has gone.
    @ObservationIgnored private var lastBlockId: String?

    /// A saved timer too old to show again. It is stopped on the server as soon as the queue is
    /// there, and stays saved until then.
    @ObservationIgnored private var forgotten: FocusTimerState?

    /// When the "Time Is Up" alert that waits will come; nil with none. Also kept where no alert is made.
    @ObservationIgnored private(set) var endAlertAt: Date?

    private let defaults: UserDefaults?
    private let systemFeatures: Bool
    private let now: () -> Date

    /// `defaults` nil keeps nothing between launches. `systemFeatures` false makes no
    /// notification (unit tests and fixture mode).
    init(defaults: UserDefaults?, systemFeatures: Bool, now: @escaping () -> Date = { AppClock.now() }) {
        self.defaults = defaults
        self.systemFeatures = systemFeatures
        self.now = now

        var restored: FocusTimerState? = nil
        if let data = defaults?.data(forKey: FocusTimerController.defaultsKey),
           let saved = try? JSONDecoder().decode(FocusTimerState.self, from: data) {
            if now().timeIntervalSince(saved.endsAt) < FocusTimerController.forgetAfter {
                restored = saved
            } else {
                forgotten = saved
            }
        } else {
            defaults?.removeObject(forKey: FocusTimerController.defaultsKey)
        }
        timer = restored
        // A timer that ran out while the app was away is kept (Done or Not needed still go to
        // its block) but not shown again on its own.
        isPresented = restored.map { !$0.isOver(at: now()) } ?? false
    }

    /// The timer screen is up.
    var isShowing: Bool { timer != nil && isPresented }

    /// A timer is counting down (not paused, nor just kept after its time ran out).
    func isRunning(at date: Date) -> Bool {
        guard let timer, timer.pausedAt == nil else { return false }
        return !timer.isOver(at: date)
    }

    /// "Time is up for Module A: read chapter 2"
    nonisolated static func endBody(title: String) -> String {
        "Time Is Up for " + title
    }

    // MARK: - Buttons

    /// Starts a timer for the block, or shows the one already running for it. A block that was already
    /// started (`resuming`) and is past its end opens at "Time is up", with +25 there, not on a whole
    /// new length.
    /// A server that counts the timers gives a late start the block's whole length, and one opened again
    /// the time it had left; it is told at once, and `follow` puts right what the phone could not know.
    func start(block: Block, resuming: Bool = false) {
        if let running = timer, running.blockId == block.id {
            isPresented = true
            return
        }
        if timer != nil {
            finish(outcome: "stopped") { _ in }
        }
        let moment = now()
        let area = block.area
        // Counted from the block's own start, so the timer is over by now.
        let over: Date? = resuming ? block.end.flatMap { $0 <= moment ? block.start : nil } : nil
        let follows = followsServer()
        var state = FocusTimerState(
            id: UUID().uuidString.lowercased(), blockId: block.id, title: block.title,
            firstStep: block.firstStep, area: area.rawValue, areaHex: area.activityHex,
            startedAt: over ?? moment,
            plannedMinutes: FocusTimerState.plannedMinutes(blockStart: block.start, blockEnd: block.end, now: over ?? moment),
            extendedMinutes: 0, isUntold: over == nil ? nil : !follows)
        if follows, !resuming, let from = block.start, let to = block.end, to > from {
            // As the laptop counts: all of it, from the whole minute.
            state.startedAt = Date(timeIntervalSince1970: (moment.timeIntervalSince1970 / 60).rounded(.down) * 60)
            state.plannedMinutes = max(1, Int((to.timeIntervalSince(from) / 60).rounded()))
        }
        timer = state
        isPresented = true
        save()
        if state.isUntold != true { tellStart(state) }
        scheduleEnd(state)
    }

    /// Stands still here and on the server; its block stays started.
    func pause() {
        guard var state = timer, state.pausedAt == nil else { return }
        state.pausedAt = now()
        timer = state
        save()
        actions?.perform(draft: .stopTimer(id: state.id, outcome: "stopped"))
        scheduleEnd(state)
    }

    /// Runs on with the time it had left. The server has ended the old one, so it goes there as a new
    /// one, and it is this phone's own from here.
    func resume() {
        guard let old = timer, old.pausedAt != nil else { return }
        let state = runningAgain(old)
        timer = state
        save()
        tellStart(state, minutes: state.minutesLeft(at: now()))
        scheduleEnd(state)
    }

    /// The timer as a server that counts it last named it, after each sync. `isWaiting`: a change of his
    /// own is still on its way there, and beats an older answer.
    func follow(_ server: ServerTimer?, block: (String) -> Block?, isWaiting: Bool) {
        if isWaiting { return }
        guard let server else {
            // One the server never named stays.
            if timer?.isKnown == true { clear() }
            return
        }
        guard let from = ISOTime.parse(server.countsFrom), let end = ISOTime.parse(server.endsAt) else { return }
        var next: FocusTimerState
        var arrives = false
        if let mine = timer, mine.id == server.id {
            next = mine
        } else {
            guard let blockId = server.blockId, let found = block(blockId) else { return }
            let area = found.area
            next = FocusTimerState(id: server.id, blockId: blockId, title: found.title, firstStep: found.firstStep,
                                   area: area.rawValue, areaHex: area.activityHex, startedAt: from,
                                   plannedMinutes: 0, extendedMinutes: 0, isFromServer: true)
            arrives = server.state == "running" && blockId != (timer?.blockId ?? lastBlockId)
        }
        next.plannedMinutes = max(0, Int((end.timeIntervalSince(from) / 60).rounded()))
        next.extendedMinutes = 0
        // The end is what he sees, so a part of a minute goes to the start.
        next.startedAt = end.addingTimeInterval(-TimeInterval(next.plannedMinutes * 60))
        next.pausedAt = server.state == "paused" ? server.pausedAt.flatMap { ISOTime.parse($0) } : nil
        next.isKnown = true
        next.isUntold = nil
        guard next != timer else { return }
        timer = next
        save()
        scheduleEnd(next)
        if arrives { arrivedId = next.id }
    }

    /// The server took the start of the timer here: it knows the id from now on, so an answer that names
    /// none means it has ended, also when the sync that would have named it never got through.
    func startTaken(_ id: String?) {
        guard var state = timer, state.id == id, state.isKnown != true else { return }
        state.isKnown = true
        timer = state
        save()
    }

    /// +25 min.
    func extend(by minutes: Int = FocusTimerState.extendStep) {
        guard var state = timer, state.pausedAt == nil else { return }
        let added = state.extend(by: minutes, at: now())
        let wasUntold = state.isUntold == true
        let isGuess = state.isUntold == false
        if wasUntold { state.isUntold = nil }
        timer = state
        save()
        // More time on a block that had run over: from here on it counts like any other timer.
        if wasUntold { tellStart(state) }
        // The server takes 1 to 120 minutes at a time.
        // The overrun of a guess is no real one: the server adds the minutes to the time it knows of.
        var left = isGuess ? minutes : added
        while left > 0 {
            actions?.perform(draft: .extendTimer(id: state.id, minutes: min(left, 120)))
            left -= 120
        }
        scheduleEnd(state)
    }

    func done() {
        finish(outcome: "done") { [actions] blockId in
            if let blockId { actions?.done(blockId) }
        }
    }

    func notNeeded() {
        finish(outcome: "not_needed") { [actions] blockId in
            if let blockId { actions?.notNeeded(blockId) }
        }
    }

    /// Its block was ended elsewhere (the laptop, Plan tomorrow's list): the timer goes, quietly.
    func stopIfFinished(_ blocks: [Block]) {
        guard let id = timer?.blockId, blocks.contains(where: { $0.id == id && $0.isFinished }) else { return }
        finish(outcome: "stopped") { _ in }
    }

    /// Undo of a Done or Not needed: the timer runs on from when it began, its screen shut. The server
    /// has ended the old one, so it goes there as a new one.
    func restore(_ old: FocusTimerState) {
        guard timer == nil else { return }
        var state = runningAgain(old)
        // The server's new one begins with nothing added, so what the laptop adds counts from there.
        state.plannedMinutes = state.totalMinutes
        state.extendedMinutes = 0
        timer = state
        save()
        if state.isUntold != true {
            tellStart(state, minutes: state.minutesLeft(at: now()))
        }
        scheduleEnd(state)
    }

    /// The timers a sync brought. More time given on the laptop makes this one longer too; a smaller
    /// number is one of his own +25 still on its way.
    func serverTimers(_ rows: [TimerRow]) {
        guard var state = timer, let row = rows.first(where: { $0.id == state.id }), row.endedAt == nil,
              let extended = row.extendedMinutes, extended > state.extendedMinutes else { return }
        state.extendedMinutes = extended
        timer = state
        save()
        scheduleEnd(state)
    }

    /// The server turned down the block the timer is on (its card was finished on the laptop, say): the
    /// block is gone, so its timer stops. After the refusal is dealt with, since this queues an action.
    /// Or it turned down the timer itself (its block was ended on the laptop): that one never ran there, so
    /// it goes from here with its alert, and nothing is sent.
    func refused(_ draft: ActionDraft) {
        if draft.type == "start_timer" {
            if let id = timer?.id, draft.data["id"] as? String == id { clear() }
            return
        }
        guard draft.type == "place_chunks", let id = timer?.blockId,
              let items = draft.data["items"] as? [[String: Any]], items.contains(where: { $0["block_id"] as? String == id }) else { return }
        Task { @MainActor in
            guard timer?.blockId == id else { return }
            finish(outcome: "stopped") { _ in }
        }
    }

    /// Today should offer new times (set by the timer's Replan, cleared by Today).
    var replanRequested = false

    /// Replan from the timer: back to Today with a new time for what waits too. The timer keeps
    /// running (its block is started, so nothing moves it).
    func replan() {
        isPresented = false
        replanRequested = true
    }

    /// Hides the screen; the timer keeps running.
    func close() {
        isPresented = false
    }

    /// The block notifications are rebuilt after each sync, which removes every pending
    /// request; this puts the timer's end notification back.
    func rescheduleEnd() {
        guard let timer else { return }
        scheduleEnd(timer)
    }

    // MARK: - Pieces

    private func tellStart(_ state: FocusTimerState, minutes: Int? = nil) {
        actions?.perform(draft: .startTimer(id: state.id, blockId: state.blockId, minutes: max(1, minutes ?? state.plannedMinutes)))
    }

    /// The same timer under a new id, as this phone's own. What it stood still is given back.
    private func runningAgain(_ old: FocusTimerState) -> FocusTimerState {
        var state = old
        state.id = UUID().uuidString.lowercased()
        if let pausedAt = old.pausedAt { state.startedAt += now().timeIntervalSince(pausedAt) }
        state.pausedAt = nil
        state.isFromServer = nil
        state.isKnown = nil
        return state
    }

    /// Off this phone, with nothing said to the server.
    private func clear() {
        lastBlockId = timer?.blockId
        timer = nil
        isPresented = false
        save()
        cancelEnd()
    }

    private func stopForgotten() {
        guard let old = forgotten, let actions else { return }
        // One that is paused, or was begun elsewhere, is not this phone's to stop.
        guard old.isUntold == true || old.pausedAt != nil || old.isFromServer == true
                || actions.perform(draft: .stopTimer(id: old.id, outcome: "stopped")) else { return }
        forgotten = nil
        if timer == nil { defaults?.removeObject(forKey: FocusTimerController.defaultsKey) }
    }

    private func finish(outcome: String, then: (String?) -> Void) {
        guard let state = timer else { return }
        // First: what follows rebuilds the alerts, which would put the end of this timer back.
        clear()
        // A paused one has ended there already.
        if state.isUntold != true, state.pausedAt == nil { actions?.perform(draft: .stopTimer(id: state.id, outcome: outcome)) }
        then(state.blockId)
        cancelEnd()
    }

    private func save() {
        onChange?()
        guard let defaults else { return }
        if let timer, let data = try? JSONEncoder().encode(timer) {
            defaults.set(data, forKey: FocusTimerController.defaultsKey)
        } else {
            defaults.removeObject(forKey: FocusTimerController.defaultsKey)
        }
    }

    // MARK: - End notification

    private func scheduleEnd(_ state: FocusTimerState) {
        let moment = now()
        // The laptop may stop its own while the phone sleeps, and the alert would then be false.
        endAlertAt = state.pausedAt == nil && state.isFromServer != true && state.endsAt > moment ? state.endsAt : nil
        guard systemFeatures else { return }
        let center = UNUserNotificationCenter.current()
        let ids = [FocusTimerController.endNotificationId]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        // One that came while the phone slept, for a timer the laptop had paused or made longer, was not true.
        if !state.isOver(at: moment) { center.removeDeliveredNotifications(withIdentifiers: ids) }
        guard let endAlertAt else { return }
        let message = UNMutableNotificationContent()
        message.body = FocusTimerController.endBody(title: state.title)
        message.sound = UNNotificationSound.default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, endAlertAt.timeIntervalSince(moment)), repeats: false)
        let request = UNNotificationRequest(identifier: FocusTimerController.endNotificationId,
                                            content: message, trigger: trigger)
        center.add(request) { _ in }
    }

    private func cancelEnd() {
        endAlertAt = nil
        guard systemFeatures else { return }
        let center = UNUserNotificationCenter.current()
        let ids = [FocusTimerController.endNotificationId]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
}
