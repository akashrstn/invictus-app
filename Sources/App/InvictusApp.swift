import SwiftUI
import SwiftData

@main
struct InvictusApp: App {
    @State private var model: AppModel

    init() {
        let options = LaunchOptions.current
        if options.resetState {
            AppStore.wipe()
            Keychain.delete()
        }
        let container = AppStore.makeContainer(options: options)
        let tokens = TokenStore(useKeychain: !options.isUnitTestHost)
        _model = State(initialValue: AppModel(container: container, options: options, tokens: tokens))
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
