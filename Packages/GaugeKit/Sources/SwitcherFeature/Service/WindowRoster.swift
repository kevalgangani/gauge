import AppKit
import SystemKit

/// Knows every app and window at any moment: what apps say about their windows, which were used
/// when, and which app is in front.
///
/// While the switcher is closed it only listens. Opening it reads macOS's own list and combines
/// it with what is already known, so no app has to answer first.
@MainActor
final class WindowRoster: WindowSource {
    /// Called when something that is listed may have changed.
    var onChange: (() -> Void)?
    /// Called with a window that closed.
    var onClose: ((CGWindowID) -> Void)?

    let history: FocusHistory
    private(set) var watchers: [pid_t: AppWatcher] = [:]
    private var apps: [pid_t: NSRunningApplication] = [:]
    /// The app each helper process with a window works for.
    private var owners: [pid_t: pid_t] = [:]
    private let places = BundlePlaces()
    /// The window last chosen in the switcher, and the processes that may come forward for it: its
    /// own, and those before, of which macOS can tell late.
    private var chosen: (window: ListedWindow, processes: Set<pid_t>)?
    private var observers: [NSObjectProtocol] = []

    init(history: FocusHistory = FocusHistory()) {
        self.history = history
        // Which app a helper works for may be another now. The list asks for that itself.
        places.onChange = { [weak self] in self?.onChange?() }
    }

    // MARK: - Starting and stopping

    func start() {
        guard observers.isEmpty else { return }
        let surfaces = SurfaceList.onScreen()
        syncApps(surfaces: surfaces)
        // Nothing says which apps were used before now, but how windows lie on each other hints at it.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let stacked = surfaces.filter { $0.level == 0 }.map { owners[$0.pid] ?? $0.pid }
        var seen: Set<pid_t> = []
        history.start(
            with: ([front].compactMap { $0 } + stacked).filter { apps[$0] != nil && seen.insert($0).inserted })
        observe()
    }

    func stop() {
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        for watcher in watchers.values { watcher.stop() }
        watchers = [:]
        apps = [:]
        owners = [:]
        chosen = nil
        history.forgetEverything()
    }

    private func observe() {
        let workspace = NSWorkspace.shared.notificationCenter
        on(NSWorkspace.didLaunchApplicationNotification, from: workspace) { roster, _ in roster.syncApps() }
        on(NSWorkspace.didTerminateApplicationNotification, from: workspace) { roster, notification in
            if let pid = Self.app(in: notification)?.processIdentifier { roster.appEnded(pid) }
        }
        on(NSWorkspace.didActivateApplicationNotification, from: workspace) { roster, notification in
            if let app = Self.app(in: notification) { roster.appCameForward(app) }
        }
        on(NSWorkspace.activeSpaceDidChangeNotification, from: workspace) { roster, _ in
            roster.lookForUnknownWindows(among: SurfaceList.onScreen())
        }
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            on(name, from: workspace) { roster, _ in roster.onChange?() }
        }
        on(NSWindow.didBecomeKeyNotification, from: .default) { roster, notification in
            guard let window = notification.object as? NSWindow, OwnWindows.isListed(window) else { return }
            roster.history.focusMoved(to: OwnWindows.id(of: window))
        }
        for name in [
            NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
        ] {
            // Told once the window has changed, not just before.
            on(name, from: .default) { roster, _ in Task { roster.onChange?() } }
        }
    }

    private func on(
        _ name: Notification.Name, from center: NotificationCenter,
        do action: @escaping @MainActor (WindowRoster, Notification) -> Void
    ) {
        observers.append(
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                nonisolated(unsafe) let notification = notification
                MainActor.assumeIsolated { if let self { action(self, notification) } }
            })
    }

    private static func app(in notification: Notification) -> NSRunningApplication? {
        notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    }

    // MARK: - Apps

    /// Watches the apps there are now and stops watching those that ended.
    private func syncApps(surfaces: [Surface] = []) {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != OwnWindows.pid
        }
        apps = Dictionary(running.map { ($0.processIdentifier, $0) }) { first, _ in first }
        if !surfaces.isEmpty { owners = owners(of: surfaces, among: running) }
        let wanted = Set(apps.keys).union(owners.filter { apps[$0.value] != nil }.keys)
        for (pid, watcher) in watchers where !wanted.contains(pid) {
            watcher.stop()
            watchers[pid] = nil
        }
        for pid in wanted where watchers[pid] == nil { watch(pid) }
    }

    private func watch(_ pid: pid_t) {
        let watcher = AppWatcher(pid: pid, probe: AppProbe(pid: pid))
        watcher.isAppHidden = { [weak self] in self?.app(of: pid)?.isHidden ?? false }
        watcher.onChange = { [weak self] in self?.onChange?() }
        watcher.onFocus = { [weak self] window in
            guard let self, isInFront(pid) else { return }
            history.focusMoved(to: window)
        }
        watcher.onClose = { [weak self] window in
            self?.history.forget(window: window)
            self?.onClose?(window)
        }
        watchers[pid] = watcher
        watcher.start()
    }

    private func appEnded(_ pid: pid_t) {
        for window in watchers[pid]?.report.windows.keys.sorted() ?? [] { onClose?(window) }
        syncApps()
        history.forget(app: pid)
        onChange?()
    }

    private func appCameForward(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        // The user has gone to a third app since choosing a window.
        if chosen?.processes.contains(pid) == false { history.stopExpecting() }
        if apps[pid] == nil { syncApps(surfaces: SurfaceList.onScreen()) }
        if let owner = apps[pid] == nil ? owners[pid] : pid { history.appCameForward(owner) }
        // Its focused window may be the same as before, which is no change it would announce.
        watchers[pid]?.askFocus()
        if watchers[pid]?.report.hasAnswered == false { watchers[pid]?.lookAgain() }
    }

    private func app(of process: pid_t) -> NSRunningApplication? { apps[owners[process] ?? process] }

    private func isInFront(_ process: pid_t) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        return front == process || front == owners[process]
    }

    /// The app that each process with a surface but no Dock icon works for: the one whose
    /// bundle its program is in, the innermost if several are.
    private func owners(of surfaces: [Surface], among running: [NSRunningApplication]) -> [pid_t: pid_t] {
        let bundles = running.compactMap { app in
            app.bundleURL.map { (path: places.path(of: $0) + "/", pid: app.processIdentifier) }
        }
        let regular = Set(running.map(\.processIdentifier))
        let others = Set(surfaces.lazy.filter { $0.level == 0 }.map(\.pid)).subtracting(regular)
        return others.reduce(into: [:]) { owners, pid in
            guard pid != OwnWindows.pid, let path = ProcessOwner.executablePath(pid) else { return }
            owners[pid] = bundles.filter { path.hasPrefix($0.path) }.max { $0.path.count < $1.path.count }?.pid
        }
    }

    // MARK: - The moment the switcher opens

    func currentOrder() -> UseOrder {
        history.settleNow()
        return history.order
    }

    func chose(_ window: ListedWindow) {
        let before = [NSWorkspace.shared.frontmostApplication?.processIdentifier, arriving?.process, arriving?.app.pid]
        chosen = (window, Set(before.compactMap { $0 } + [window.process, window.app.pid]))
        history.chose(window.id)
    }

    /// The window chosen a moment ago, while its app hasn't said that it has focus.
    private var arriving: ListedWindow? { chosen?.window.id == history.expected ? chosen?.window : nil }

    var isFocusExpected: Bool { arriving != nil }

    /// The app in front; the app it works for if it is a helper.
    var frontApp: pid_t? {
        if let arriving { return arriving.app.pid }
        return NSWorkspace.shared.frontmostApplication.map { owners[$0.processIdentifier] ?? $0.processIdentifier }
    }

    /// The window that typing goes to, if the front app has said.
    var focusedWindow: CGWindowID? {
        // What a slow app said before the choice doesn't count any more.
        if let arriving { return arriving.id }
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        if front == OwnWindows.pid { return OwnWindows.report(on: NSApp.windows)?.focused }
        return watchers[front]?.report.focused
            ?? owners.first { $0.value == front && watchers[$0.key]?.report.focused != nil }
            .flatMap { watchers[$0.key]?.report.focused }
    }

    /// Everything known now. Apps that started without macOS telling are noticed here too.
    func survey() -> WindowSurvey {
        var survey = WindowSurvey(surfaces: SurfaceList.everything())
        syncApps(surfaces: survey.surfaces)
        survey.apps = apps.values.map { app in
            RunningApp(
                pid: app.processIdentifier, bundleID: app.bundleIdentifier,
                name: app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "",
                isHidden: app.isHidden)
        }
        .sorted { $0.pid < $1.pid }
        survey.owners = owners
        survey.reports = watchers.mapValues(\.report)
        if let own = OwnWindows.report(on: NSApp?.windows ?? []) {
            survey.apps.append(OwnWindows.app)
            survey.reports[OwnWindows.pid] = own
        }
        survey.spaces = WindowServer.spaces
        survey.topology = SpaceTopology(managedDisplaySpaces: WindowServer.managedDisplaySpaces())
        survey.displays = SurfaceList.displays()
        survey.namesAreReadable = SurfaceList.namesAreReadable(in: survey.surfaces)
        return survey
    }

    /// Asks apps for what may have been missed: titles that changed, windows on screen that
    /// weren't announced, and apps that haven't answered. Answers arrive through ``onChange``.
    func catchUp(with surfaces: [Surface]) {
        for watcher in watchers.values {
            watcher.refreshTitles()
            if !watcher.report.hasAnswered { watcher.lookAgain() }
        }
        lookForUnknownWindows(among: surfaces)
    }

    /// Asks the apps that have a window on screen they never mentioned. Many apps only say what
    /// is on the Spaces showing, so that is how windows on other Spaces become known.
    private func lookForUnknownWindows(among surfaces: [Surface]) {
        var asked: Set<pid_t> = []
        for surface in surfaces where surface.isOnScreen && surface.level == 0 {
            guard let watcher = watchers[surface.pid], watcher.report.windows[surface.id] == nil,
                surface.frame.width >= WindowJudge.smallestUnconfirmed.width,
                surface.frame.height >= WindowJudge.smallestUnconfirmed.height,
                asked.insert(surface.pid).inserted
            else { continue }
            watcher.lookAgain()
        }
    }
}
