import SwiftUI
import SwiftData
import UserNotifications

@main
struct InvictusApp: App {
    @State private var model: AppModel

    init() {
        let options = LaunchOptions.current
        CrashReporting.start(options: options)
        if options.resetState {
            AppStore.wipe()
            Keychain.delete()
            UserDefaults.standard.removeObject(forKey: FocusTimerController.defaultsKey)
        }
        let container = AppStore.makeContainer(options: options)
        let tokens = TokenStore(useKeychain: !options.isUnitTestHost)
        let model = AppModel(container: container, options: options, tokens: tokens)
        _model = State(initialValue: model)

        // The "Start timer" button on a block's notification; set before launch finishes so a
        // tap that opened the app is not missed.
        let responder = NotificationResponder.shared
        responder.onStartTimer = { [weak model] blockId in model?.startTimer(blockId: blockId) }
        UNUserNotificationCenter.current().delegate = responder
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .modelContainer(model.container)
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
    }
}
