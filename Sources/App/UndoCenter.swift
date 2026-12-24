import Foundation
import Observation
import SwiftUI
import UIKit

/// The lines at the foot of the screen after a block moved or went, each with Undo while it can be
/// undone. The newest leads; up to two older ones wait behind it, so a change to one thing does not
/// take away the Undo of another. A second change to the same thing replaces the first: undoing them
/// out of order would put it somewhere it never was. Each goes by itself after a few seconds.
@MainActor
@Observable
final class UndoCenter {
    struct Toast: Equatable, Identifiable {
        let id: Int
        let line: String
        let canUndo: Bool
    }

    static let most = 3

    @ObservationIgnored private let lasts: Duration

    /// Newest first.
    private(set) var toasts: [Toast] = []
    /// Fanned out: they stay while he reads them.
    private(set) var isOpen = false
    @ObservationIgnored private var undoActions: [Int: () -> Void] = [:]
    @ObservationIgnored private var subjects: [Int: String] = [:]
    @ObservationIgnored private var timers: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var lastPress: TimeInterval = 0

    /// The newest.
    var toast: Toast? { toasts.first }

    init(lasts: Duration = .seconds(6)) {
        self.lasts = lasts
    }

    /// `about` is the one thing that changed (its id: two things can share a title). Without it the
    /// change reached further, such as the whole day, and every older message goes. `isInfo`: nothing
    /// changed, so only the last such line goes.
    func show(_ line: String, about: String? = nil, isInfo: Bool = false, undo: (() -> Void)? = nil) {
        count += 1
        let id = count
        let subject = isInfo ? "info" : about
        for old in toasts where subject == nil || subjects[old.id] == subject || (!isInfo && subjects[old.id] == nil) {
            forget(old.id)
        }
        undoActions[id] = undo
        subjects[id] = subject
        toasts.insert(Toast(id: id, line: line, canUndo: undo != nil), at: 0)
        for old in toasts.dropFirst(UndoCenter.most) { forget(old.id) }
        // The pile he had open is gone: this one goes by itself again.
        if toasts.count < 2 { isOpen = false }
        AccessibilityNotification.Announcement(line).post()
        expire(id)
    }

    /// Undoes the newest.
    func undo() {
        if let id = toast?.id { undo(id) }
    }

    /// The button. The next message slides in under his finger, so a double tap still undoes one thing.
    func press(_ id: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastPress > 0.4 else { return }
        lastPress = now
        Haptics.play(.undo)
        undo(id)
    }

    func undo(_ id: Int) {
        let action = undoActions[id]
        remove(id)
        action?()
    }

    func open() {
        guard toasts.count > 1 else { return }
        isOpen = true
        for timer in timers.values { timer.cancel() }
        timers = [:]
    }

    /// Back to a pile, and each gets its few seconds again.
    func close() {
        guard isOpen else { return }
        isOpen = false
        for toast in toasts { expire(toast.id) }
    }

    func clear() {
        for toast in toasts { forget(toast.id) }
        isOpen = false
    }

    private func remove(_ id: Int) {
        forget(id)
        if toasts.count < 2 { close() }
    }

    private func forget(_ id: Int) {
        toasts.removeAll { $0.id == id }
        undoActions[id] = nil
        subjects[id] = nil
        timers.removeValue(forKey: id)?.cancel()
    }

    private func expire(_ id: Int) {
        // Long enough to find the button by ear.
        let lasts = UIAccessibility.isVoiceOverRunning ? max(lasts, .seconds(20)) : lasts
        timers[id]?.cancel()
        guard !isOpen else { return }
        timers[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: lasts)
            if !Task.isCancelled { self?.remove(id) }
        }
    }
}

/// The pile: the newest in front, the older ones as edges above it. A tap on the edges fans them out,
/// each with its own Undo.
struct UndoStack: View {
    let center: UndoCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = center.isOpen
        VStack(spacing: 0) {
            ForEach(Array(center.toasts.enumerated().reversed()), id: \.element.id) { item in
                let depth = CGFloat(item.offset)
                // Only its edge shows until the pile is fanned out, so it holds no words to hang out below.
                let waits = !open && item.offset > 0
                ToastLine(text: waits ? " " : item.element.line, id: item.offset == 0 ? "undo.toast" : "undo.toast.\(item.offset)",
                          actionTitle: item.element.canUndo && !waits ? "Undo" : nil,
                          action: { center.press(item.element.id) },
                          onShowAll: item.offset == 0 && !open && center.toasts.count > 1 ? { center.open() } : nil)
                .scaleEffect(open ? 1 : 1 - 0.05 * depth, anchor: .top)
                .opacity(open ? 1 : 1 - 0.3 * Double(depth))
                .allowsHitTesting(open || item.offset == 0)
                .accessibilityHidden(!open && item.offset > 0)
                // Piled up, each older one takes only the few points of it that show.
                .frame(height: open || item.offset == 0 ? nil : 9, alignment: .top)
                .padding(.bottom, open && item.offset > 0 ? Tokens.Space.s2 : 0)
                .zIndex(-Double(depth))
                .transition(reduceMotion ? .opacity : .offset(y: 24).combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { open ? center.close() : center.open() }
        .accessibilityElement(children: .contain)
    }
}
