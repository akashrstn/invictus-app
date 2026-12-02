import Foundation
import Sentry

/// Crash traces only, through Sentry. Started only when the build carries a DSN (the Info.plist
/// key `SentryDSN`, filled from the SENTRY_DSN build setting in CI; empty everywhere else) and the
/// app is neither hosting tests nor running on the fixture server.
enum CrashReporting {
    static let infoKey = "SentryDSN"

    /// The DSN from the Info.plist, or nil when it is empty or was never filled in.
    static func dsn(from info: [String: Any]?) -> String? {
        guard let raw = info?[infoKey] as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value.hasPrefix("$(") { return nil }
        return value
    }

    static func start(options launch: LaunchOptions, info: [String: Any]? = Bundle.main.infoDictionary) {
        guard !launch.fixtureServer, !launch.isUnitTestHost, let dsn = dsn(from: info) else { return }
        SentrySDK.start { options in
            options.dsn = dsn
            // No performance tracing, sessions, screenshots or view hierarchy: crashes only.
            options.tracesSampleRate = NSNumber(value: 0)
            options.enableAutoPerformanceTracing = false
            options.enableAutoSessionTracking = false
            options.enableAppHangTracking = false
            options.enableCaptureFailedRequests = false
            options.attachScreenshot = false
            options.attachViewHierarchy = false
            // No personal data and no breadcrumbs (they would hold what was on screen).
            options.sendDefaultPii = false
            options.attachStacktrace = true
            options.enableAutoBreadcrumbTracking = false
            options.enableNetworkBreadcrumbs = false
            options.maxBreadcrumbs = 0
            options.beforeSend = { event in CrashScrubber.scrub(event) }
        }
    }
}

/// Strips every piece of text the app could have put into an event, keeping the crash's shape:
/// exception types, stack traces, threads, and the device, os and app contexts.
enum CrashScrubber {
    static let keptTags: Set<String> = ["release", "os"]
    static let keptContexts: Set<String> = ["device", "os", "app"]

    static func scrub(_ event: Event) -> Event {
        event.message = nil
        event.breadcrumbs = nil
        event.extra = nil
        event.user = nil
        event.request = nil
        event.transaction = nil
        if let tags = event.tags {
            event.tags = tags.filter { keptTags.contains($0.key) }
        }
        if let context = event.context {
            var kept = context.filter { keptContexts.contains($0.key) }
            // The app context can list the names of the screens that were open.
            kept["app"]?["view_names"] = nil
            event.context = kept
        }
        for exception in event.exceptions ?? [] {
            // The reason text can quote anything (a title in an index error, say); the type stays.
            exception.value = ""
            exception.mechanism?.desc = nil
            exception.mechanism?.data = nil
        }
        return event
    }
}
