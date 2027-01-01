import AppKit

/// The AppKit calls that bring a dropdown to the front, behind a protocol so tests can
/// check their order.
@MainActor
protocol DropdownActivating {
    /// Makes Gauge the active app.
    func activateApp()
    /// Makes the dropdown's window key.
    func makeKey(_ window: NSWindow?)
    /// Gives focus back to the app that was frontmost before `activateApp`, if Gauge still
    /// has it. Returns that app's process, which comes forward a moment later; nil when nothing is given back.
    @discardableResult
    func returnFocus() -> pid_t?
}

/// Opens dropdowns active, in one click.
///
/// Clicking a status item doesn't activate its app, so a popover shown from it stays in
/// an inactive app: it draws with the inactive material, SwiftUI hover reports nothing and
/// Esc goes nowhere until a second click inside activates Gauge. `open` activates the app
/// first, shows the popover, then makes its window key. When the dropdown closes,
/// `returnFocus` hands focus back to the app the user was in.
@MainActor
enum DropdownActivation {
    static func open(
        with activator: any DropdownActivating, show: () -> Void, window: () -> NSWindow?
    ) {
        activator.activateApp()
        show()
        activator.makeKey(window())
    }
}

/// The live activator.
///
/// `NSApp.activate()` is cooperative on macOS 14 and later: it asks the active app to yield,
/// and a status item click doesn't count as a request to switch, so the system declines.
/// `activate(from:options:)` activates with the frontmost app's context instead, which the
/// system grants for this user-initiated click, without the deprecated
/// `activate(ignoringOtherApps:)`.
@MainActor
final class AppDropdownActivator: DropdownActivating {
    /// The app that was frontmost when a dropdown opened; focus goes back to it on close.
    private var previous: NSRunningApplication?

    func activateApp() {
        guard !TestHost.isRunning else { return }
        guard let front = NSWorkspace.shared.frontmostApplication, front != .current else {
            NSApp.activate()
            return
        }
        previous = front
        NSRunningApplication.current.activate(from: front, options: [])
    }

    func makeKey(_ window: NSWindow?) {
        window?.makeKey()
    }

    /// Does nothing if the user already switched to another app (Gauge is no longer
    /// active), the previous app quit, or Settings is open (Gauge is then a regular app
    /// that keeps focus).
    func returnFocus() -> pid_t? {
        guard let previous else { return nil }
        self.previous = nil
        guard NSApp.isActive, NSApp.activationPolicy() == .accessory, !previous.isTerminated else {
            return nil
        }
        NSApp.yieldActivation(to: previous)
        previous.activate(from: .current, options: [])
        return previous.processIdentifier
    }
}
