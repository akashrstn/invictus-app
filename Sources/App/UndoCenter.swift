import Foundation
import Observation
import SwiftUI
import UIKit

/// One line at the foot of the screen after a block moved or went, with Undo while it can be
/// undone. It goes by itself after a few seconds; a new one replaces the old.
@MainActor
@Observable
final class UndoCenter {
    struct Toast: Equatable {
        let id: Int
        let line: String
        let canUndo: Bool
    }

    @ObservationIgnored private let lasts: Duration

    private(set) var toast: Toast?
    @ObservationIgnored private var undoAction: (() -> Void)?
    @ObservationIgnored private var count = 0

    init(lasts: Duration = .seconds(6)) {
        self.lasts = lasts
    }

    func show(_ line: String, undo: (() -> Void)? = nil) {
        count += 1
        let id = count
        undoAction = undo
        toast = Toast(id: id, line: line, canUndo: undo != nil)
        AccessibilityNotification.Announcement(line).post()
        // Long enough to find the button by ear.
        let lasts = UIAccessibility.isVoiceOverRunning ? max(lasts, .seconds(20)) : lasts
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: lasts)
            if self?.toast?.id == id { self?.clear() }
        }
    }

    func undo() {
        let action = undoAction
        clear()
        action?()
    }

    func clear() {
        toast = nil
        undoAction = nil
    }
}
