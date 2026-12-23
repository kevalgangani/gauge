import AppKit
import CoreGraphics

/// Real windows and apps, for ``WindowActivator`` and ``WindowCloser``.
@MainActor
struct RealWindowDesk: ActivationDesk, ClosingDesk {
    /// Gives whom to ask about a process; nil when it isn't followed.
    let probe: (pid_t) -> AppProbe?

    func pause(_ duration: Duration) async throws { try await Task.sleep(for: duration) }

    func beep() { NSSound.beep() }

    // MARK: - Bringing forward

    var frontProcess: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    var sinceLastClick: Duration {
        min(since(.leftMouseDown), since(.rightMouseDown), since(.otherMouseDown))
    }

    var sinceLastKey: Duration { since(.keyDown) }

    private func since(_ type: CGEventType) -> Duration {
        .seconds(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type))
    }

    func focusedWindow(of process: pid_t) async -> CGWindowID? { await probe(process)?.focus()?.focused }

    func isHidden(_ app: pid_t) -> Bool { NSRunningApplication(processIdentifier: app)?.isHidden ?? false }

    func unhide(_ app: pid_t) { NSRunningApplication(processIdentifier: app)?.unhide() }

    func restore(_ window: CGWindowID, of process: pid_t) async { await probe(process)?.restore(window) }

    func focus(_ window: CGWindowID, of process: pid_t) -> Bool {
        WindowServer.activate(process, for: window) && WindowServer.focus(window, of: process)
    }

    func focusByAsking(_ window: CGWindowID, of process: pid_t) async {
        await probe(process)?.makeMain(window)
        if !WindowServer.activate(process) { await probe(process)?.comeForward() }
    }

    func reopen(_ app: RunningApp) {
        guard let running = NSRunningApplication(processIdentifier: app.pid), !running.isTerminated else { return }
        guard let url = running.bundleURL else {
            // A program without a bundle can't be opened again, only made active.
            if !WindowServer.activate(app.pid) { Task { await probe(app.pid)?.comeForward() } }
            return
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        options.addsToRecentItems = false
        options.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: url, configuration: options)
    }

    func focusOwn(_ window: CGWindowID) {
        guard let window = OwnWindows.window(window), let app = NSApp else { return }
        if app.isHidden { app.unhideWithoutActivation() }
        if window.isMiniaturized { window.deminiaturize(nil) }
        // Since macOS 14, an app that isn't active only gets to be when the active one agrees.
        // The switcher is used from other apps, so it can't ask nicely.
        if !WindowServer.activate(OwnWindows.pid, for: CGWindowID(window.windowNumber)) {
            app.activate(ignoringOtherApps: true)
        }
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Closing and quitting

    /// The slide out of fullscreen takes most of a second; more than this and it isn't coming.
    private static let fullscreenLooks = 30

    func leaveFullscreen(_ window: CGWindowID, of process: pid_t) async {
        if process == OwnWindows.pid {
            OwnWindows.window(window)?.toggleFullScreen(nil)
        } else {
            await probe(process)?.leaveFullscreen(window)
        }
        for _ in 0..<Self.fullscreenLooks {
            guard (try? await pause(WindowCloser.look)) != nil else { return }
            if await hasLeftFullscreen(window, of: process) { return }
        }
    }

    private func hasLeftFullscreen(_ window: CGWindowID, of process: pid_t) async -> Bool {
        if process == OwnWindows.pid {
            return OwnWindows.window(window)?.styleMask.contains(.fullScreen) != true
        }
        guard let probe = probe(process) else { return true }
        guard await probe.isFullscreen(window) != true else { return false }
        return await probe.canClose(window)
    }

    func pressClose(_ window: CGWindowID, of process: pid_t) async -> Bool {
        guard process == OwnWindows.pid else { return await probe(process)?.pressClose(window) ?? false }
        guard let window = OwnWindows.window(window), window.styleMask.contains(.closable) else { return false }
        window.performClose(nil)
        return true
    }

    func quit(_ app: pid_t) -> Bool { NSRunningApplication(processIdentifier: app)?.terminate() ?? false }

    func isOpen(_ window: CGWindowID) -> Bool {
        if let spaces = WindowServer.spaces(of: window) { return !spaces.isEmpty }
        return SurfaceList.everything().contains { $0.id == window }
    }

    func isRunning(_ app: pid_t) -> Bool { NSRunningApplication(processIdentifier: app)?.isTerminated == false }

    func surfaces(of process: pid_t) -> Set<CGWindowID> {
        let smallest = WindowJudge.smallestUnconfirmed
        return Set(
            SurfaceList.onScreen().lazy.filter {
                $0.pid == process && $0.opacity >= WindowJudge.faintest && $0.frame.width >= smallest.width
                    && $0.frame.height >= smallest.height
            }
            .map(\.id))
    }
}
