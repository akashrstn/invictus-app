import Foundation
import Observation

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

    static let lasts: Duration = .seconds(6)

    private(set) var toast: Toast?
    @ObservationIgnored private var undoAction: (() -> Void)?
    @ObservationIgnored private var count = 0

    func show(_ line: String, undo: (() -> Void)? = nil) {
        count += 1
        let id = count
        undoAction = undo
        toast = Toast(id: id, line: line, canUndo: undo != nil)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: UndoCenter.lasts)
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
