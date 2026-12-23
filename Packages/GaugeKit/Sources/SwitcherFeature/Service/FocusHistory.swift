import CoreGraphics
import Foundation

/// Turns the stream of focus changes into the order in which windows were used.
///
/// One click in the Dock can give focus to each of an app's windows in turn, ending with the
/// front one. Only the window that focus rests on counts as used.
@MainActor
final class FocusHistory {
    /// How long focus has to rest on a window. Windows passed over get a few hundredths of a
    /// second each; nobody uses one and leaves it again within a fifth.
    static let settling: Duration = .milliseconds(200)
    /// How long a window chosen in the switcher may take to get focus. Until then, focus on any
    /// other window is taken for its app sorting itself out, not for use.
    static let arrival: Duration = .seconds(1)

    private(set) var order = UseOrder()
    private var candidate: CGWindowID?
    /// The window chosen in the switcher that doesn't have focus yet as far as is known.
    private(set) var expected: CGWindowID?
    /// What had focus last while another window was expected.
    private var passedOver: CGWindowID?
    private var arrivalLimit: Task<Void, Never>?
    private var settle: Task<Void, Never>?
    private let pause: @Sendable (Duration) async throws -> Void

    init(pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.pause = pause
    }

    /// The app `pid` came forward.
    func appCameForward(_ pid: pid_t) {
        order.use(app: pid)
    }

    /// Focus is on `window` now, or on no window: then none is used, and the order stays.
    func focusMoved(to window: CGWindowID?) {
        if let expected, window != expected {
            passedOver = window
            return
        }
        forgetExpected()
        guard window != candidate || window == nil else { return }
        settle?.cancel()
        candidate = window
        guard window != nil else { return }
        settle = Task { [weak self, pause] in
            do { try await pause(Self.settling) } catch { return }
            guard !Task.isCancelled else { return }
            self?.settleNow()
        }
    }

    /// Counts the window that has focus as used without waiting any longer, because the order is
    /// wanted now.
    func settleNow() {
        settle?.cancel()
        settle = nil
        if let candidate { order.use(window: candidate) }
        candidate = nil
    }

    /// The user chose `window` in the switcher, which counts at once.
    func chose(_ window: CGWindowID) {
        settleNow()
        forgetExpected()
        order.use(window: window)
        expected = window
        arrivalLimit = Task { [weak self, pause] in
            do { try await pause(Self.arrival) } catch { return }
            if !Task.isCancelled { self?.stopExpecting() }
        }
    }

    /// The chosen window hasn't come and won't: what has focus instead is what is used.
    func stopExpecting() {
        let instead = passedOver
        forgetExpected()
        if let instead { focusMoved(to: instead) }
    }

    private func forgetExpected() {
        arrivalLimit?.cancel()
        arrivalLimit = nil
        expected = nil
        passedOver = nil
    }

    /// Puts the apps not used yet behind those that were, in the order given.
    func start(with apps: [pid_t]) {
        for pid in apps.reversed() { order.use(app: pid) }
    }

    func forgetEverything() {
        settle?.cancel()
        candidate = nil
        forgetExpected()
        order = UseOrder()
    }

    func forget(window: CGWindowID) {
        if candidate == window { candidate = nil }
        if expected == window { forgetExpected() }
        order.forget(window: window)
    }

    func forget(app pid: pid_t) {
        order.forget(app: pid)
    }
}
