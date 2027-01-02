import AppKit

/// What opening at the edge asks the Mac, and how it hears of changes. Tests answer themselves.
@MainActor
struct EdgeDesktop {
    /// A screen, and the part of it that neither the menu bar nor the Dock takes.
    struct Screen: Equatable {
        let frame: CGRect
        let visible: CGRect
    }

    /// How the Dock is set.
    struct Dock: Equatable {
        var autohides = false
        var isAtBottom = true
    }

    var screens: () -> [Screen] = { NSScreen.screens.map { Screen(frame: $0.frame, visible: $0.visibleFrame) } }
    /// Where the pointer is, from the bottom left of the first screen.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    var isButtonHeld: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    var dock: () -> Dock
    /// What stands in the Dock; nil when its settings can't be read.
    var dockTiles: () -> DockTiles?
    /// Seconds since a mouse button last went down or up.
    var sinceButton: () -> TimeInterval = {
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        ]
        return types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }
    /// Seconds since the Mac started.
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Waits this long, or until the task is cancelled.
    var sleep: (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    /// Runs an action each time the pointer moves with no button held, until what it returns is called.
    var watchMoves: @MainActor (@escaping @MainActor () -> Void) -> @MainActor () -> Void = {
        EdgeDesktop.watchMoves($0)
    }
    /// Runs an action each time the Dock's settings change, for as long as what it returns is kept.
    var watchDock: @MainActor (@escaping @MainActor () -> Void) -> AnyObject
    /// Whether the Mac is locked; nil when macOS doesn't tell.
    var isLocked: () -> Bool? = {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        // The key is there only while it is locked.
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
    /// Tells of changed screens, also when the Dock takes more or less of one.
    var center = NotificationCenter.default
    /// Tells of sleep and other Spaces.
    var workspace = NSWorkspace.shared.notificationCenter
    /// Tells that the screen was locked, and unlocked.
    var locks: NotificationCenter = DistributedNotificationCenter.default()

    private static func watchMoves(_ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        let others = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in MainActor.assumeIsolated(action) }
        // The other one isn't told while the pointer is over a window of Gauge.
        let own = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
            MainActor.assumeIsolated(action)
            return event
        }
        return { [others, own].compactMap(\.self).forEach(NSEvent.removeMonitor) }
    }
}

extension EdgeDesktop {
    /// The real Mac. The Dock's settings are opened once and kept: macOS keeps what is read from them up to date.
    init(openDockSettings: () -> UserDefaults? = { UserDefaults(suiteName: "com.apple.dock") }) {
        let settings = openDockSettings()
        self.init(
            dock: {
                // Without a value it is at the bottom, and always there.
                Dock(
                    autohides: settings?.dockAutohides == true,
                    isAtBottom: (settings?.dockOrientation ?? "bottom") == "bottom")
            },
            dockTiles: {
                let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
                return DockTiles(setting: { settings?.object(forKey: $0) }, running: apps.map(\.bundleIdentifier))
            },
            watchDock: { DockObserver(settings, action: $0) })
    }
}

/// Hears when the Dock's settings change, from whichever app changes them, until it is let go.
private final class DockObserver {
    private let settings: UserDefaults?
    private var observations: [NSKeyValueObservation] = []

    init(_ settings: UserDefaults?, action: @escaping @MainActor () -> Void) {
        self.settings = settings
        // Nothing says on which thread this comes.
        let tell: @Sendable () -> Void = { Task { @MainActor in action() } }
        observations = [
            settings?.observe(\.dockAutohides) { _, _ in tell() },
            settings?.observe(\.dockOrientation) { _, _ in tell() },
        ].compactMap(\.self)
    }
}

/// The Dock's settings. Observing them takes properties with the very names they are saved under.
extension UserDefaults {
    @objc(autohide) fileprivate dynamic var dockAutohides: Bool { bool(forKey: "autohide") }
    /// The side it is at: "left", "bottom" or "right".
    @objc(orientation) fileprivate dynamic var dockOrientation: String? { string(forKey: "orientation") }
}
