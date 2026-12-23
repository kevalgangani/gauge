import AppKit
import Carbon.HIToolbox

/// Everything behind ``AppSwitcher``, joined together: who has the keys, which windows there are,
/// and the open switcher.
///
/// Creating it starts nothing and changes nothing.
@MainActor
final class SwitcherEngine {
    let settings: SwitcherSettings
    let gate: SwitcherGate
    let recorder: ShortcutRecorder
    let permissions = SwitcherPermissions()
    private let keys: any KeyWatching
    private let keeper: SystemShortcutKeeper
    private let roster = WindowRoster()
    private let pictures = WindowPictures()
    let controller: SwitcherController
    private let signals = SignalRelay()
    private var poller: ConditionsPoller?
    /// Hands macOS's shortcuts back when Gauge is told to stop, for as long as the switcher is on.
    private var termination: TerminationGuard?
    private var layoutObserver: LayoutObserver?
    private var observers: [any NSObjectProtocol] = []
    private var appsObserver: NSKeyValueObservation?
    private var layout: KeyboardLayout?
    private var hasLaunched = false

    init(
        settings: SwitcherSettings, keeper: SystemShortcutKeeper = SystemShortcutKeeper(),
        keys: (any KeyWatching)? = nil,
        readConditions: @escaping () -> Conditions = {
            ConditionsPoller.now(front: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        }
    ) {
        self.settings = settings
        self.keeper = keeper
        let keys = keys ?? EventWatcher(table: ShortcutTable([:])) { [signals] in signals.send($0) }
        self.keys = keys
        gate = SwitcherGate(keys: keys, keeper: keeper, readConditions: readConditions)
        recorder = ShortcutRecorder(settings: settings, gate: gate) { NSSound.beep() }
        let desk = RealWindowDesk { [roster] in roster.watchers[$0]?.probe as? AppProbe }
        controller = SwitcherController(
            settings: settings,
            parts: .init(
                windows: roster, keys: keys, panel: PanelController(), pictures: pictures,
                activator: WindowActivator(desk: desk, traveller: SpaceTraveller(desk: DesktopSpaces())),
                closer: WindowCloser(desk: desk)))
        connect()
    }

    private func connect() {
        signals.receive = { [weak self] in self?.handle($0) }
        roster.onChange = { [controller, weak gate] in
            controller.windowsChanged()
            gate?.windowsChanged()
        }
        roster.onClose = { [pictures] in pictures.forget($0) }
        gate.onStart = { [roster] in roster.start() }
        gate.onStandAside = { [controller] in controller.close() }
        gate.onStop = { [roster, pictures] in
            roster.stop()
            pictures.forgetAll()
        }
        gate.isOrdinary = { [roster] window in
            roster.watchers.values.contains { watcher in
                guard let kind = watcher.report.windows[window]?.kind else { return false }
                return kind != .unknown && kind != .other
            }
        }
    }

    func handle(_ signal: KeySignal) {
        switch signal {
        case .recorded(let shortcut): recorder.record(shortcut)
        case .recordingRefused: recorder.refuse()
        case .recordingEnded: recorder.end()
        // One that was on its way as Gauge stood aside comes too late: a switcher opened now would
        // stay open, as nothing would tell that the keys were let go of.
        default: if gate.isWatching { controller.handle(signal) }
        }
    }

    // MARK: - Matching the settings

    /// Starts or stops everything to match the settings. The first time, macOS's shortcuts that an
    /// earlier run left off are turned on again, whether or not the switcher is on.
    func apply() {
        if !hasLaunched {
            hasLaunched = true
            keeper.repair()
            settings.onChange = { [weak self] in self?.apply() }
        }
        if settings.isEnabled { startObserving() }
        let layout = settings.isEnabled ? layout ?? .current() : layout
        self.layout = layout
        let table = ShortcutTable(settings.activeShortcuts, backtickKeys: layout?.backtickKeys ?? [])
        if let layout { controller.sessionKeys = SessionKeys(table: table, layout: layout) }
        gate.apply(
            isEnabled: settings.isEnabled, table: table, replacesSystemShortcuts: settings.replacesSystemSwitcher)
        if !settings.isEnabled { stopObserving() }
    }

    private func startObserving() {
        guard poller == nil else { return }
        let poller = ConditionsPoller(
            checkKeys: { [keys] in keys.revive() },
            onChange: { [weak self] conditions in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.gate.conditionsChanged(to: conditions) } }
            })
        poller.start(front: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        self.poller = poller
        termination = TerminationGuard { [keeper] in keeper.finish() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(
                workspace.addObserver(forName: name, object: nil, queue: .main) { [poller] _ in
                    poller.frontChanged(to: NSWorkspace.shared.frontmostApplication?.processIdentifier)
                })
        }
        observers.append(
            workspace.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.gate.checkShortcuts() } })
        // No notification tells of the end of an app without a Dock icon, as most other switchers
        // are, but the list of apps does.
        appsObserver = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.gate.checkShortcuts() } }
        }
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification, object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.gate.finish() } })
        layoutObserver = LayoutObserver { [weak self] in
            self?.layout = .current()
            self?.apply()
        }
    }

    private func stopObserving() {
        poller?.stop()
        poller = nil
        termination = nil
        layoutObserver = nil
        appsObserver = nil
        layout = nil
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }
}

/// Brings signals from the thread that watches keys to the main one, in their order.
final class SignalRelay: Sendable {
    @MainActor var receive: ((KeySignal) -> Void)?

    init() {}

    func send(_ signal: KeySignal) {
        // Not a task each: those may overtake one another.
        DispatchQueue.main.async { MainActor.assumeIsolated { self.receive?(signal) } }
    }
}

/// Tells when the user changes to another keyboard layout.
private final class LayoutObserver: NSObject {
    private let onChange: @MainActor () -> Void

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        super.init()
        // At once, even though Gauge is hardly ever the active app: normally such notifications
        // are held back until it is.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(layoutChanged),
            name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil,
            suspensionBehavior: .deliverImmediately)
    }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    @objc private func layoutChanged() {
        DispatchQueue.main.async { [onChange] in MainActor.assumeIsolated { onChange() } }
    }
}
