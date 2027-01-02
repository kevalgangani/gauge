import AppKit

/// Makes Gauge a normal app while one of its windows is open, although it is a menu-bar-only
/// (`LSUIElement`) app. Settings and the history window share this one rule.
///
/// An accessory app is never frontmost by itself, so a window it opens can land behind other apps and
/// has no Dock icon or app switcher entry to get it back. A dropdown that closes also gives focus back
/// to the app before it, unless Gauge is a regular app by then (``AppDropdownActivator``). So Gauge
/// becomes one before the window shows, and an accessory again when the last of its windows closes.
@MainActor
final class DockPresence: NSObject {
    static let shared = DockPresence()

    /// How long the icon stays when it was given up just before. The Dock takes an icon away half a second
    /// after the app gave it up. One that was taken back and given up again by then it forgets: that stays in
    /// the Dock for good, with no app behind it (macOS 27.3).
    static let dockTime: Duration = .milliseconds(800)

    /// The time, and how to wait; tests move it on by hand.
    struct Time {
        private static let start = ContinuousClock.now
        var now: @MainActor () -> Duration = { ContinuousClock.now - start }
        var after: @MainActor (Duration, @escaping @MainActor () -> Void) -> Void = { delay, action in
            let seconds = delay / .seconds(1)
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(action) }
        }
    }

    private let setPolicy: @MainActor (NSApplication.ActivationPolicy) -> Void
    private let bringToFront: @MainActor (NSWindow) -> Void
    private let time: Time
    /// The windows shown so far that still exist, open or closed.
    private let windows = NSHashTable<NSWindow>.weakObjects()
    /// When the icon was last given up.
    private var lastGoodbye: Duration?
    /// Whether the icon goes once the Dock is done with the last time.
    private var isGoingSoon = false

    /// - Parameters:
    ///   - setPolicy: Gives Gauge a Dock icon or takes it away; tests pass one that only records.
    ///   - bringToFront: Shows a window in front of other apps; tests pass one that doesn't.
    ///   - time: What tells the time.
    init(
        setPolicy: @escaping @MainActor (NSApplication.ActivationPolicy) -> Void = DockPresence.setAppPolicy,
        bringToFront: @escaping @MainActor (NSWindow) -> Void = DockPresence.activateAndOrderFront,
        time: Time = Time()
    ) {
        self.setPolicy = setPolicy
        self.bringToFront = bringToFront
        self.time = time
    }

    /// Gives Gauge its Dock icon ahead of a window that something else opens and then passes to
    /// ``show(_:)``.
    func prepareForWindow() {
        takeIcon()
    }

    /// Shows `window` in front of other apps, and keeps Gauge a normal app until it closes.
    func show(_ window: NSWindow) {
        if !windows.contains(window) {
            windows.add(window)
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: window)
        }
        takeIcon()
        bringToFront(window)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        if !isAnyOpen(besides: notification.object as? NSWindow) { giveIconUp() }
    }

    private func isAnyOpen(besides closing: NSWindow? = nil) -> Bool {
        windows.allObjects.contains { $0 !== closing && ($0.isVisible || $0.isMiniaturized) }
    }

    private func takeIcon() {
        isGoingSoon = false
        setPolicy(.regular)
    }

    /// At once, unless that was done just before: then after ``dockTime``, if no window opened meanwhile.
    private func giveIconUp() {
        let now = time.now()
        if let lastGoodbye, now - lastGoodbye < Self.dockTime {
            guard !isGoingSoon else { return }
            isGoingSoon = true
            time.after(Self.dockTime - (now - lastGoodbye)) { [weak self] in
                guard let self, isGoingSoon else { return }
                isGoingSoon = false
                if !isAnyOpen() { giveIconUp() }
            }
        } else {
            lastGoodbye = now
            setPolicy(.accessory)
        }
    }

    private static func setAppPolicy(_ policy: NSApplication.ActivationPolicy) {
        guard !TestHost.isRunning else { return }
        NSApp.setActivationPolicy(policy)
    }

    /// Makes Gauge the active app, but not as the host of its tests.
    static func activateApp() {
        guard !TestHost.isRunning else { return }
        NSApp.activate()
    }

    /// Shows `window` in front of other apps without giving Gauge a Dock icon. The windows of the tests go
    /// behind them, and nobody sees them.
    static func activateAndOrderFront(_ window: NSWindow) {
        guard !TestHost.isRunning else {
            window.alphaValue = 0
            return window.orderBack(nil)
        }
        activateApp()
        window.makeKeyAndOrderFront(nil)
        // An app that just got its Dock icon isn't always given the front; show the window anyway.
        window.orderFrontRegardless()
    }
}
