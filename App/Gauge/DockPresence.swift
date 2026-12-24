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

    private let setPolicy: @MainActor (NSApplication.ActivationPolicy) -> Void
    private let bringToFront: @MainActor (NSWindow) -> Void
    /// The windows shown so far that still exist, open or closed.
    private let windows = NSHashTable<NSWindow>.weakObjects()

    /// - Parameters:
    ///   - setPolicy: Gives Gauge a Dock icon or takes it away; tests pass one that only records.
    ///   - bringToFront: Shows a window in front of other apps; tests pass one that doesn't.
    init(
        setPolicy: @escaping @MainActor (NSApplication.ActivationPolicy) -> Void = { NSApp.setActivationPolicy($0) },
        bringToFront: @escaping @MainActor (NSWindow) -> Void = DockPresence.activateAndOrderFront
    ) {
        self.setPolicy = setPolicy
        self.bringToFront = bringToFront
    }

    /// Gives Gauge its Dock icon ahead of a window that something else opens and then passes to
    /// ``show(_:)``.
    func prepareForWindow() {
        setPolicy(.regular)
    }

    /// Shows `window` in front of other apps, and keeps Gauge a normal app until it closes.
    func show(_ window: NSWindow) {
        if !windows.contains(window) {
            windows.add(window)
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: window)
        }
        setPolicy(.regular)
        bringToFront(window)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let isOneOpen = windows.allObjects.contains { $0 !== closing && ($0.isVisible || $0.isMiniaturized) }
        if !isOneOpen { setPolicy(.accessory) }
    }

    /// Shows `window` in front of other apps without giving Gauge a Dock icon.
    static func activateAndOrderFront(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // An app that just got its Dock icon isn't always given the front; show the window anyway.
        window.orderFrontRegardless()
    }
}
