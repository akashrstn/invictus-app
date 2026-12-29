import SwiftUI
import UIKit
import WebKit

/// What a running block's timer looks like: one of five moving pictures, or the dial.
/// Each area has its own, and he can change it from the timer's menu.
enum TimerScene: String, CaseIterable, Identifiable {
    case trail, tide, drops, wind, bloom, dial

    var id: String { rawValue }

    var title: String {
        switch self {
        case .trail: return "Trail"
        case .tide: return "Tide"
        case .drops: return "Drops"
        case .wind: return "Wind-Up"
        case .bloom: return "Bloom"
        case .dial: return "Dial"
        }
    }

    /// The one an area begins with.
    static func usual(for area: BlockArea) -> TimerScene {
        switch area {
        case .education: return .trail
        case .applications: return .wind
        case .interests, .neutral: return .drops
        case .faith: return .bloom
        case .free, .adventures: return .tide
        }
    }

    static func key(_ area: BlockArea) -> String { "timer.scene." + area.rawValue }

    /// `-timerScene dial` when the app is launched (UI tests), then his own choice, then the usual one.
    static func picked(for area: BlockArea, in defaults: UserDefaults = .standard) -> TimerScene {
        let name = defaults.string(forKey: "timerScene") ?? defaults.string(forKey: key(area))
        return name.flatMap(TimerScene.init(rawValue:)) ?? usual(for: area)
    }

    func save(for area: BlockArea, in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: TimerScene.key(area))
    }

    /// The first moment of the picture, shown until it moves (and in snapshots, which draw no web view).
    var poster: UIImage? {
        guard self != .dial, let folder = SceneFiles.folder else { return nil }
        return UIImage(contentsOfFile: folder.appendingPathComponent("poster-\(rawValue).jpg").path)
    }
}

/// The moving picture itself. It is drawn by the graphics chip in the pages of Scenes/, which the
/// laptop app uses too, so both show the same thing.
struct TimerSceneView: View {
    let scene: TimerScene
    let state: FocusTimerState
    /// Steps ticked so far: one more, and the swordsman strikes.
    var steps = 0
    /// Done was pressed: the summit.
    var isFinishing = false

    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black
            if let poster = scene.poster {
                // The colour takes the page's size; the picture only fills it.
                Color.clear.overlay { Image(uiImage: poster).resizable().scaledToFill() }.clipped()
            }
            // Out of sight there is nothing to draw: the phone rests, and the page's memory is free.
            if !isSnapshot && phase != .background {
                ScenePage(scene: scene, start: state.startedAt, end: state.endsAt, calm: reduceMotion, steps: steps, isFinishing: isFinishing)
                    // Another picture is another page: the old one's memory goes with it.
                    .id(scene)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ScenePage: UIViewRepresentable {
    let scene: TimerScene
    let start: Date
    let end: Date
    let calm: Bool
    let steps: Int
    let isFinishing: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let page = SceneFiles.page()
        page.alpha = 0
        page.navigationDelegate = context.coordinator
        context.coordinator.call = call
        return page
    }

    func updateUIView(_ page: WKWebView, context: Context) {
        guard context.coordinator.call != call else { return }
        context.coordinator.call = call
        context.coordinator.show(in: page)
    }

    /// The page keeps its own time from these, so the app does nothing each second.
    private var call: String { SceneFiles.call(scene, from: start, to: end, calm: calm, steps: steps, isFinishing: isFinishing) }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var call = ""
        private var isLoaded = false

        func show(in page: WKWebView) {
            if isLoaded { page.evaluateJavaScript(call) { _, _ in } }
        }

        func webView(_ page: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            show(in: page)
            // The poster is under it, and the page fades its own picture in when it has one.
            page.alpha = 1
        }

        /// iOS took the page's memory (a long time in the background): it starts again.
        func webViewWebContentProcessDidTerminate(_ page: WKWebView) {
            isLoaded = false
            page.alpha = 0
            page.reload()
        }
    }
}

/// Hands the page its files out of the app. A page read as a file may not give its pictures to the
/// graphics chip; one with its own scheme may.
final class SceneFiles: NSObject, WKURLSchemeHandler {
    nonisolated static let scheme = "invictus-scene"
    nonisolated static var folder: URL? { Bundle.main.url(forResource: "Scenes", withExtension: nil) }

    nonisolated static func type(of name: String) -> String {
        switch (name as NSString).pathExtension {
        case "html": return "text/html"
        case "js": return "text/javascript"
        case "webp": return "image/webp"
        case "jpg": return "image/jpeg"
        default: return "application/octet-stream"
        }
    }

    /// The file for an address, never one outside the folder.
    nonisolated static func file(for url: URL) -> URL? {
        guard let folder else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.reduce(folder) { $0.appendingPathComponent($1) }
    }

    /// A web view on its way to scene.html, which waits there for `call`.
    static func page() -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.setURLSchemeHandler(SceneFiles(), forURLScheme: scheme)
        setup.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: .zero, configuration: setup)
        page.isOpaque = false
        page.backgroundColor = .clear
        page.scrollView.backgroundColor = .clear
        page.scrollView.isScrollEnabled = false
        page.scrollView.contentInsetAdjustmentBehavior = .never
        page.isUserInteractionEnabled = false
        page.accessibilityElementsHidden = true
        if let url = URL(string: scheme + "://app/scene.html") { page.load(URLRequest(url: url)) }
        return page
    }

    nonisolated static func call(_ scene: TimerScene, from start: Date, to end: Date, calm: Bool, steps: Int = 0, isFinishing: Bool = false) -> String {
        let from = Int(start.timeIntervalSince1970 * 1000), to = Int(end.timeIntervalSince1970 * 1000)
        return "Scene.set({kind:'\(scene.rawValue)',start:\(from),end:\(to),shift:\(Int(AppClock.offset * 1000)),calm:\(calm),steps:\(steps),finish:\(isFinishing)})"
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let file = SceneFiles.file(for: url),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": SceneFiles.type(of: file.lastPathComponent),
                "Content-Length": "\(data.count)",
                "Access-Control-Allow-Origin": "*",
              ])
        else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(answer)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

/// The time left over a moving picture: tall pale digits, like the clock on the Lock Screen.
struct SceneClock: View {
    let state: FocusTimerState
    var fixedNow: Date? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let fixedNow {
            face(now: fixedNow)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                face(now: AppClock.shifted(context.date))
            }
        }
    }

    private func face(now: Date) -> some View {
        let left = state.minutesLeft(at: now)
        let over = state.isOver(at: now)
        return VStack(spacing: 0) {
            Text(over ? "0" : "\(left)")
                .font(.system(size: 148, weight: .semibold).monospacedDigit())
                .fontWidth(.compressed)
                .foregroundStyle(LinearGradient(colors: [SceneClock.ice, .white, SceneClock.ice], startPoint: .top, endPoint: .bottom))
                .shadow(color: SceneClock.shade.opacity(0.4), radius: 12, x: 0, y: 3)
                .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                .animation(Motion.state(reduceMotion), value: left)
                .lineLimit(1)
                .frame(height: 138)
                .accessibilityIdentifier("timer.remaining")
            Text(over ? "Time Is Up" : (left == 1 ? "Minute Left" : "Minutes Left"))
                .font(.system(size: 16, weight: .semibold))
            Text(over ? "Ended \(TimelineLayout.clock(state.endsAt))" : "Ends \(TimelineLayout.clock(state.endsAt))")
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .opacity(0.85)
                .padding(.top, 2)
                .accessibilityIdentifier("timer.until")
        }
        .foregroundStyle(.white)
        .shadow(color: SceneClock.shade.opacity(0.6), radius: 8, x: 0, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.spokenLeft(at: now))
        .accessibilityIdentifier("timer.clock")
        .accessibilityValue("\(left)")
    }

    private static let ice = SharedColor.color(hex: "#CDEBFB")
    private static let shade = SharedColor.color(hex: "#0B1A3A")
}
