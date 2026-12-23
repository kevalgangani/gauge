import AppKit
import Observation

/// Watching keys, as the gate needs it. Tests use a made-up one.
protocol KeyWatching: AnyObject, Sendable {
    func start() -> Bool
    func stop()
    @discardableResult func setWatching(_ isWatching: Bool) -> Bool
    @discardableResult func revive() -> Bool
    func use(_ table: ShortcutTable)
    func setRecording(_ isRecording: Bool)
    func close(session: Int)
}

extension EventWatcher: KeyWatching {}

/// Decides who has the shortcuts' keys, Gauge or macOS, and sees to it that it is always
/// exactly one of them.
///
/// Gauge takes them only while the switcher is on, may watch keys, and no password field or game
/// needs them.
@MainActor
@Observable
final class SwitcherGate {
    /// Whether the switcher is meant to be on.
    private(set) var isEnabled = false
    /// Why it isn't working although it is on; nil when it is working.
    private(set) var reason: StandingAside?
    /// Whether keys are being watched now.
    private(set) var isWatching = false
    /// Whether the next keys are a new shortcut.
    private(set) var isRecording = false

    /// Called when the switcher can work after it couldn't see any app's windows: it was turned
    /// on, or Accessibility was allowed.
    @ObservationIgnored var onStart: (() -> Void)?
    /// Called when nothing can be learned from apps any more: it was turned off, or the
    /// permission withdrawn.
    @ObservationIgnored var onStop: (() -> Void)?
    /// Called when it stops watching keys for whatever reason.
    @ObservationIgnored var onStandAside: (() -> Void)?
    /// Called when the recording of a shortcut ended, by whatever.
    @ObservationIgnored var onRecordingEnd: (() -> Void)?
    /// Whether a surface that covers a display is an ordinary window to its app.
    @ObservationIgnored var isOrdinary: (CGWindowID) -> Bool = { _ in false }

    @ObservationIgnored private let keys: any KeyWatching
    @ObservationIgnored private let keeper: SystemShortcutKeeper
    @ObservationIgnored private let readConditions: () -> Conditions
    @ObservationIgnored private var conditions = Conditions()
    @ObservationIgnored private var table = ShortcutTable([:])
    @ObservationIgnored private var replacesSystemShortcuts = false
    /// Whether the watching is registered with macOS and apps are being followed.
    @ObservationIgnored private var hasStarted = false
    /// The wait before keys that macOS refused are tried again, and how long the next one is.
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var retryPause = SwitcherGate.firstRetryPause
    @ObservationIgnored private let pause: (Duration) async throws -> Void

    /// A permission just given can take a moment to apply, so the first try is soon. Each wait is
    /// twice as long as the one before: if macOS let the watching start and stopped it again each
    /// time, ⌘Tab would be nobody's for the quarter of a second until that is noticed.
    static let firstRetryPause: Duration = .seconds(1)
    /// Nobody waits longer than this in front of the switch after putting the permission right.
    static let longestRetryPause: Duration = .seconds(30)

    /// `readConditions` is asked when the switcher is turned on; later ones come through
    /// ``conditionsChanged(to:)``.
    init(
        keys: any KeyWatching, keeper: SystemShortcutKeeper,
        pause: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        readConditions: @escaping () -> Conditions
    ) {
        self.keys = keys
        self.keeper = keeper
        self.pause = pause
        self.readConditions = readConditions
    }

    /// Matches the settings: whether the switcher is on, its shortcuts, and whether macOS's own on
    /// the same keys give way.
    func apply(isEnabled: Bool, table: ShortcutTable, replacesSystemShortcuts: Bool) {
        if isEnabled, !self.isEnabled { conditions = readConditions() }
        if table != self.table { keys.use(table) }
        self.isEnabled = isEnabled
        self.table = table
        self.replacesSystemShortcuts = replacesSystemShortcuts
        update()
    }

    func conditionsChanged(to conditions: Conditions) {
        self.conditions = conditions
        if isWatching, !conditions.canWatchKeys { tryLater() }
        update()
    }

    /// Something about the windows there are has changed. What was taken for a game may turn out
    /// to be an ordinary window, once its app has described it.
    func windowsChanged() {
        if reason == .game { update() }
    }

    /// Looks whether macOS's shortcuts are still as they should be. Another switcher that quits, or
    /// a second copy of Gauge, turns them on without anyone telling.
    func checkShortcuts() {
        if isWatching { shareShortcuts() }
    }

    private func update() {
        // Another chance at once for a permission given anew, and when it is turned on again.
        if !isEnabled || !conditions.isTrusted { forgetRefusals() }
        var reason = isEnabled ? conditions.reason(isOrdinary: isOrdinary) : nil
        if isEnabled, reason?.stopsEverything != true, retry != nil || !startKeys(isWatching: reason == nil) {
            reason = .keysRefused
        }
        if self.reason != reason { self.reason = reason }
        if isEnabled, reason == nil {
            // Gauge listens by now, so no key press falls between the two.
            shareShortcuts()
        } else {
            standAside()
        }
        if hasStarted, !isEnabled || reason?.stopsEverything == true {
            // Without the permission, or while off, nothing of it stays registered with macOS.
            keys.stop()
            hasStarted = false
            onStop?()
        }
    }

    // MARK: - Starting to watch

    /// Registers the watching of keys with macOS and, if `isWatching`, begins it. False when macOS
    /// refuses although the permission reads as granted; it is tried again later.
    private func startKeys(isWatching: Bool) -> Bool {
        let isNew = !hasStarted
        guard hasStarted || keys.start() else {
            tryLater()
            return false
        }
        if isWatching, !self.isWatching {
            guard keys.setWatching(true) else {
                if isNew { keys.stop() }
                tryLater()
                return false
            }
            self.isWatching = true
        }
        if isNew {
            hasStarted = true
            onStart?()
        }
        return true
    }

    private func tryLater() {
        guard retry == nil else { return }
        let wait = retryPause
        retryPause = min(wait * 2, Self.longestRetryPause)
        retry = Task { [weak self, pause] in
            do { try await pause(wait) } catch { return }
            guard let self, !Task.isCancelled else { return }
            retry = nil
            update()
        }
    }

    private func forgetRefusals() {
        retry?.cancel()
        retry = nil
        retryPause = Self.firstRetryPause
    }

    // MARK: - Whose turn it is

    private func standAside() {
        // macOS listens again before Gauge stops.
        keeper.handBack()
        guard isWatching else { return }
        isWatching = false
        stopRecording()
        keys.setWatching(false)
        onStandAside?()
    }

    private func shareShortcuts() {
        if isRecording {
            keeper.takeOverAll()
        } else if replacesSystemShortcuts {
            keeper.takeOver(for: table)
        } else {
            keeper.handBack()
        }
    }

    // MARK: - Recording a shortcut

    /// Takes every key for a new shortcut, ⌘Tab included. False when keys can't be watched.
    func startRecording() -> Bool {
        guard isWatching else { return false }
        isRecording = true
        keys.setRecording(true)
        shareShortcuts()
        return true
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        keys.setRecording(false)
        if isWatching { shareShortcuts() }
        onRecordingEnd?()
    }

    /// Hands everything back for good.
    func finish() {
        forgetRefusals()
        keeper.finish()
        keys.setWatching(false)
    }
}
