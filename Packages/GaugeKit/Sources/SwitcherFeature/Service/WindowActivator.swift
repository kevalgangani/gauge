import AppKit
import ApplicationServices
import GaugeCore
import OSLog

/// Brings the chosen window forward: only that window, on its own Space, restored if it was
/// minimized and with its app unhidden.
@MainActor
final class WindowActivator {
    /// When to check again that the window really came forward.
    static let retryDelays: [TimeInterval] = [0.12, 0.38]

    private let queue = DispatchQueue(label: "io.github.gauge.switcher.activate", qos: .userInteractive)
    private let traveller = SpaceTraveller(desk: DesktopSpaces())
    private var generation = 0

    private nonisolated static let logger = Log.logger(category: "switcher")

    /// Switches to `entry`. `source` is the window that was in front.
    func activate(_ entry: SwitcherWindow, from source: SwitcherWindow?) {
        generation += 1
        traveller.cancel()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if entry.pid == ownPID {
            activateOwnWindow(entry)
            return
        }
        guard let app = NSRunningApplication(processIdentifier: entry.pid) else { return }
        // Unhiding an app that isn't hidden would bring all its windows forward.
        if app.isHidden { app.unhide() }
        guard let windowID = entry.windowID else {
            openApp(app)
            return
        }
        if entry.isOnOtherSpace && !entry.isMinimized {
            traveller.go(to: windowID) { [weak self] in self?.focus(entry, windowID: windowID) }
            return
        }
        focus(entry, windowID: windowID)
        scheduleChecks(entry, windowID: windowID, generation: generation)
    }

    /// Raises the window through Accessibility and makes it the front window, as a click on
    /// it would.
    func focus(_ entry: SwitcherWindow, windowID: CGWindowID) {
        let owner = entry.ownerPID
        let isWine = entry.bundleID == nil
        if owner != entry.pid, let host = NSRunningApplication(processIdentifier: entry.pid) {
            Self.activateCooperatively(host)
        }
        queue.async {
            let raised = Self.raise(pid: owner, windowID: windowID)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let fronted = WindowServer.front(window: windowID, of: owner, sendsClick: !isWine)
                    if !fronted || !raised, let app = NSRunningApplication(processIdentifier: owner) {
                        Self.activateCooperatively(app)
                    }
                }
            }
        }
    }

    /// Checks shortly after that the window came forward, and tries again if another window
    /// of the app took its place. Stops once something else has come to the front.
    private func scheduleChecks(_ entry: SwitcherWindow, windowID: CGWindowID, generation: Int) {
        for delay in Self.retryDelays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.generation == generation else { return }
                let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
                guard front == entry.pid || front == entry.ownerPID else { return }
                self.queue.async {
                    let focused = AXWindows.focusedWindow(of: entry.ownerPID)
                    guard focused != windowID else { return }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            guard self.generation == generation else { return }
                            self.focus(entry, windowID: windowID)
                        }
                    }
                }
            }
        }
    }

    /// Restores, focuses and raises the window. Runs off the main thread.
    private nonisolated static func raise(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let window = AXWindows.element(of: pid, windowID: windowID) else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, AXWindows.windowTimeout)
        var minimized: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized) == .success,
            (minimized as? Bool) == true
        {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(app, kAXMainWindowAttribute as CFString, window)
        AXUIElementSetAttributeValue(app, kAXFocusedWindowAttribute as CFString, window)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(window, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success
    }

    /// Hands activation to `app` the way macOS asks apps to: Gauge, which has no Dock icon,
    /// takes it first so it has something to hand over.
    static func activateCooperatively(_ app: NSRunningApplication, allWindows: Bool = false) {
        let options: NSApplication.ActivationOptions = allWindows ? [.activateAllWindows] : []
        NSApp.activate(ignoringOtherApps: true)
        NSApp.yieldActivation(to: app)
        if !app.activate(from: .current, options: options) { app.activate(options: options) }
    }

    /// Switches to an app with no open window: activates it and asks it to reopen, which opens
    /// a new window as clicking its Dock icon does.
    private func openApp(_ app: NSRunningApplication) {
        Self.activateCooperatively(app, allWindows: true)
        guard let url = app.bundleURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if let error { Self.logger.notice("Couldn't reopen an app: \(error.localizedDescription)") }
        }
    }

    private func activateOwnWindow(_ entry: SwitcherWindow) {
        guard let window = NSApp.windows.first(where: { OwnWindows.id(of: $0) == entry.windowID }) else {
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
