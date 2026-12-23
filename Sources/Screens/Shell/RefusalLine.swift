import SwiftUI
import UIKit

/// A change the server turned down, said above whatever screen is open. It stays until he has had it
/// in front of him (then it goes by itself after a while, or on a tap).
struct RefusalLine: View {
    let engine: SyncEngine
    let id: String
    /// The shell's own line sits behind any sheet; Plan tomorrow has one of its own.
    var behindSheets = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let notice = engine.notice {
            StatusLine(text: notice, symbol: "exclamationmark.circle", identifier: id, warning: true,
                       onTap: { withAnimation(Motion.state(reduceMotion)) { engine.notice = nil } })
                .transition(.opacity)
                .task(id: notice) {
                    while !Task.isCancelled {
                        if UIApplication.shared.applicationState == .active, !(behindSheets && RefusalLine.sheetIsUp) {
                            engine.noticeSeen()
                            return
                        }
                        try? await Task.sleep(for: .seconds(1))
                    }
                }
        }
    }

    private static var sheetIsUp: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first { $0.isKeyWindow }?.rootViewController?.presentedViewController != nil
    }
}
