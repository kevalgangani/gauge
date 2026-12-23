import AppKit
import Observation

/// Watching keys, as the gate needs it. Tests use a made-up one.
protocol KeyWatching: AnyObject, Sendable {
    func start() -> Bool
    func stop()
    func setWatching(_ isWatching: Bool)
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
    /// Called when nothing can be learnt from apps any more: it was turned off, or the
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

    /// `readConditions` is asked when the switcher is turned on; later ones come through
    /// ``conditionsChanged(to:)``.
    init(keys: any KeyWatching, keeper: SystemShortcutKeeper, readConditions: @escaping () -> Conditions) {
        self.keys = keys
        self.keeper = keeper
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
        update()
    }

    private func update() {
        var reason = isEnabled ? conditions.reason(isOrdinary: isOrdinary) : nil
        let canStart = isEnabled && reason != .needsAccessibility
        if canStart, !hasStarted {
            hasStarted = keys.start()
            // With the permission it always works; without this it would look as if it did.
            if hasStarted { onStart?() } else { reason = .needsAccessibility }
        }
        if self.reason != reason { self.reason = reason }
        let isWatching = hasStarted && isEnabled && reason == nil
        if isWatching {
            // Gauge listens before macOS stops, so no key press falls between the two.
            if !self.isWatching {
                keys.setWatching(true)
                self.isWatching = true
            }
            shareShortcuts()
        } else {
            standAside()
        }
        if !canStart, hasStarted {
            // Without the permission, or while off, nothing of it stays registered with macOS.
            keys.stop()
            hasStarted = false
            onStop?()
        }
    }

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
        keeper.finish()
        keys.setWatching(false)
    }
}
