import AppKit

/// Gauge's own windows. Gauge can't ask itself through Accessibility, since the main thread would
/// have to answer, so they are read from AppKit.
@MainActor
enum OwnWindows {
    static let pid = ProcessInfo.processInfo.processIdentifier

    /// Gauge as an app to list its windows under.
    static var app: RunningApp {
        let current = NSRunningApplication.current
        return RunningApp(
            pid: pid, bundleID: current.bundleIdentifier,
            name: current.localizedName ?? ProcessInfo.processInfo.processName, isHidden: NSApp?.isHidden ?? false)
    }

    /// The window's number for the window server. Nil for one that was never shown: its number
    /// is then zero or less, which no other window can have.
    static func id(of window: NSWindow) -> CGWindowID? {
        CGWindowID(exactly: window.windowNumber).flatMap { $0 == 0 ? nil : $0 }
    }

    /// Whether `window` is one to list: titled and at the ordinary level, unlike menu bar
    /// dropdowns, sheets and alerts, and not closed.
    static func isListed(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.titled) && window.level == .normal && !window.isSheet
            && (window.isVisible || window.isMiniaturized || NSApp?.isHidden == true)
    }

    /// What Accessibility would say about them. Nil without a window to list, since Gauge itself
    /// has no Dock icon.
    static func report(on windows: [NSWindow]) -> AppReport? {
        let facts = windows.filter(isListed).compactMap(facts)
        guard !facts.isEmpty else { return nil }
        let focused = windows.first(where: \.isKeyWindow).flatMap(id)
        return AppReport(
            hasAnswered: true, windows: Dictionary(facts.map { ($0.id, $0) }) { first, _ in first }, focused: focused)
    }

    private static func facts(on window: NSWindow) -> WindowFacts? {
        id(of: window).map { id in
            WindowFacts(
                id: id, kind: .standard, title: window.title, isMinimized: window.isMiniaturized,
                isFullscreen: window.styleMask.contains(.fullScreen),
                canMinimize: window.styleMask.contains(.miniaturizable),
                hasCloseButton: window.styleMask.contains(.closable))
        }
    }

    /// The window with the number `id`.
    static func window(_ id: CGWindowID) -> NSWindow? {
        NSApp?.windows.first { self.id(of: $0) == id }
    }
}
