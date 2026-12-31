import Combine
import SwiftUI
import SwiftData
import UIKit
import UserNotifications

@main
struct InvictusApp: App {
    @State private var model: AppModel
    /// When the app only hosts the unit tests it shows nothing and starts nothing, so it can
    /// quit as soon as the tests finish.
    private let isUnitTestHost: Bool
    /// `-scheme light|dark`, for screenshots; nil follows the system.
    private var forcedScheme: ColorScheme? = nil

    init() {
        let options = LaunchOptions.current
        isUnitTestHost = options.isUnitTestHost
        CrashReporting.start(options: options)
        AppClock.configure(fixtureServer: options.fixtureServer, clock: options.fixtureClock)
        if options.resetState {
            AppStore.wipe()
            Keychain.delete()
            UserDefaults.standard.removeObject(forKey: FocusTimerController.defaultsKey)
            UserDefaults.standard.removeObject(forKey: DayTimesKeys.morningAnswered)
            UserDefaults.standard.removeObject(forKey: DayTimesKeys.kept)
            UserDefaults.standard.removeObject(forKey: TodayView.backAwayKey)
            UserDefaults.standard.removeObject(forKey: FreedDay.key)
            UserDefaults.standard.removeObject(forKey: DayActionDraft.key)
            UserDefaults.standard.removeObject(forKey: LiveCard.shownKey)
        }
        let container = AppStore.makeContainer(options: options)
        let tokens = TokenStore(useKeychain: !options.isUnitTestHost)
        let model = AppModel(container: container, options: options, tokens: tokens)
        _model = State(initialValue: model)

        // The "Start timer" button on a block's notification; set before launch finishes so a
        // tap that opened the app is not missed.
        forcedScheme = options.scheme == "dark" ? .dark : (options.scheme == "light" ? .light : nil)
        if options.isUnitTestHost { return }
        let responder = NotificationResponder.shared
        responder.onStartTimer = { [weak model] blockId in model?.startTimer(blockId: blockId) }
        responder.onOpenGym = { [weak model] in model?.openGymSet() }
        responder.onOpenNight = { [weak model] in model?.requestPlanTomorrow() }
        UNUserNotificationCenter.current().delegate = responder
        CardButtons.pressed = { [weak model] press, blockId, step in
            await model?.press(press, blockId: blockId, step: step)
        }
        ShowLaptopTimerIntent.show = { [weak model] in await model?.showLaptopTimer() }
    }

    var body: some Scene {
        WindowGroup {
            if isUnitTestHost {
                Color.clear
            } else {
                RootView()
                    .environment(model)
                    .modelContainer(model.container)
                    // Gym is always dark, so the clock and the tab bar go dark with it. Unpaired, there is no Gym.
                    .preferredColorScheme(model.showsDarkTab && model.isPaired ? .dark : forcedScheme)
            }
        }
    }
}

/// Not paired: pairing. Paired: the tab shell. Also passes scenePhase to the sync engine.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.isPaired {
                TabShell()
            } else {
                PairingView()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.scenePhaseChanged(phase)
        }
        .onOpenURL { model.open($0) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            model.clockChanged()
        }
    }
}
