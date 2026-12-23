import AppKit
import Observation

/// Records new keys for one of the shortcuts.
///
/// Meanwhile no key reaches any app, so it ends at once when the window it was started from loses
/// focus or closes.
@MainActor
@Observable
final class ShortcutRecorder {
    /// The shortcut being recorded.
    private(set) var slot: ShortcutSlot?
    /// The shortcut that already has the keys last pressed, and the one they were pressed for.
    /// Only for as long as the wait goes on.
    private(set) var conflict: Conflict?

    struct Conflict: Equatable {
        let slot: ShortcutSlot
        let owner: ShortcutSlot
    }

    @ObservationIgnored private let settings: SwitcherSettings
    @ObservationIgnored private let gate: SwitcherGate
    @ObservationIgnored private let beep: () -> Void
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init(settings: SwitcherSettings, gate: SwitcherGate, beep: @escaping () -> Void) {
        self.settings = settings
        self.gate = gate
        self.beep = beep
        gate.onRecordingEnd = { [weak self] in self?.forgetWait() }
    }

    /// Whether recording can begin.
    var isAvailable: Bool { gate.isWatching }

    /// Waits for new keys for `slot`, for as long as `window` has focus.
    func begin(_ slot: ShortcutSlot, in window: NSWindow?) {
        end()
        guard gate.startRecording() else { return beep() }
        self.slot = slot
        for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: window, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.end() }
                })
        }
    }

    /// Ends the wait and keeps the keys as they are.
    func end() {
        gate.stopRecording()
    }

    private func forgetWait() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        slot = nil
        conflict = nil
    }

    /// Takes the keys that were pressed. When another shortcut has them, the wait goes on.
    func record(_ shortcut: SwitcherShortcut) {
        guard let slot, gate.isRecording else { return }
        if settings.setShortcut(shortcut, for: slot) {
            end()
        } else {
            conflict = settings.owner(of: shortcut, except: slot).map { Conflict(slot: slot, owner: $0) }
            beep()
        }
    }

    /// Keys were pressed that can't be a shortcut; the wait goes on.
    func refuse() {
        guard slot != nil else { return }
        beep()
    }
}
