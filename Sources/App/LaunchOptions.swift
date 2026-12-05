import Foundation
import SwiftData

/// What the app was launched with. UI tests pass `-fixtureServer` (invented data, no network),
/// `-resetState` (wipe the store and the Keychain item first) and `-unpaired` (start on pairing
/// even in fixture mode). `-fixtureOffline` makes the fixture server go offline after its first sync.
/// `-fixturePlan accepted|refused` makes the fixture server accept or refuse tomorrow's plan a
/// moment after "Send to Claude". `-stage2Previews` shows the Stage 2 preview screens in Settings.
struct LaunchOptions: Equatable {
    var fixtureServer: Bool
    var resetState: Bool
    var unpaired: Bool
    var fixtureOffline: Bool
    /// "accepted" or "refused", or nil.
    var fixturePlan: String?
    var stage2Previews: Bool
    /// The app is only hosting unit tests: in-memory store, no Keychain.
    var isUnitTestHost: Bool
    /// The 22:00 lock, for UI tests: `-lockClock HH:MM` fixes the lock's clock, `-lockInputs <json>`
    /// fixes its inputs (the lock-cases.json keys), `-nightLock on|off` overrides the synced switch.
    var lockClock: String?
    var lockInputs: String?
    var nightLock: String?
    /// `-fixtureClock HH:MM`: the app's clock in fixture mode (AppClock).
    var fixtureClock: String?
    /// `-scheme light|dark`: forces the colour scheme (screenshots).
    var scheme: String?

    init(arguments: [String], environment: [String: String]) {
        fixtureServer = arguments.contains("-fixtureServer")
        resetState = arguments.contains("-resetState")
        unpaired = arguments.contains("-unpaired")
        fixtureOffline = arguments.contains("-fixtureOffline")
        if let index = arguments.firstIndex(of: "-fixturePlan"), index + 1 < arguments.count {
            fixturePlan = arguments[index + 1]
        } else {
            fixturePlan = nil
        }
        #if DEBUG
        stage2Previews = true
        #else
        stage2Previews = arguments.contains("-stage2Previews")
        #endif
        isUnitTestHost = environment["XCTestConfigurationFilePath"] != nil
        lockClock = LaunchOptions.value(after: "-lockClock", in: arguments)
        lockInputs = LaunchOptions.value(after: "-lockInputs", in: arguments)
        nightLock = LaunchOptions.value(after: "-nightLock", in: arguments)
        fixtureClock = LaunchOptions.value(after: "-fixtureClock", in: arguments)
        scheme = LaunchOptions.value(after: "-scheme", in: arguments)
    }

    /// The argument that follows a flag, if any.
    static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// What a tester build starts with. The AI testers (invictus-testers) cannot pass launch
    /// arguments, so their build sets `SWIFT_ACTIVE_COMPILATION_CONDITIONS=TESTERS` and the app
    /// starts on fixtures, locked at 22:30 on the night screen. Every launch starts clean
    /// (`-resetState`): a relaunch brings the lock back and resets what was logged, as the briefs
    /// tell the testers (5 Dec: the lock stayed lifted after a relaunch). Never set for a real build.
    static let testerArguments = ["-fixtureServer", "-resetState", "-nightLock", "on", "-lockClock", "22:30"]

    /// The tester defaults go after the real arguments, so an argument given at launch wins.
    static func withTesterDefaults(_ arguments: [String]) -> [String] {
        arguments + testerArguments
    }

    static var current: LaunchOptions {
        var arguments = ProcessInfo.processInfo.arguments
        #if TESTERS
        arguments = withTesterDefaults(arguments)
        #endif
        return LaunchOptions(arguments: arguments, environment: ProcessInfo.processInfo.environment)
    }
}

/// The store file on disk.
enum AppStore {
    static var url: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Invictus.store")
    }

    /// Deletes the store and its side files.
    static func wipe() {
        let path = url.path
        for suffix in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(atPath: path + suffix)
        }
    }

    /// On disk normally; in memory when hosting unit tests, or if the file cannot be opened.
    static func makeContainer(options: LaunchOptions) -> ModelContainer {
        if !options.isUnitTestHost {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                return try AppSchema.makeContainer(url: url)
            } catch {
                // Fall through to memory: the app still opens, and the next sync fills it.
            }
        }
        do {
            return try AppSchema.makeContainer(inMemory: true)
        } catch {
            fatalError("Could not make even an in-memory store: \(error)")
        }
    }
}

enum AppInfo {
    /// "0.0.7 (7)": CFBundleShortVersionString and the build.
    static func versionText(info: [String: Any]?) -> String {
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    static var version: String { versionText(info: Bundle.main.infoDictionary) }
}
