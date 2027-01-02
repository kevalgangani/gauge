import AppKit
import QuickLookUI

/// What the panel's window asks the Mac, and how it hears that it is to close. Tests answer themselves.
@MainActor
struct PanelDesktop {
    /// A screen, and the part of it that neither the menu bar nor the Dock takes.
    struct Screen: Equatable {
        let id: CGDirectDisplayID
        let visible: CGRect
    }

    /// Puts the panel in front and gives it the keyboard. Tests don't: it would be taken from whoever uses the Mac.
    var takeKeys: (ClipPanel) -> Void = { panel in
        panel.orderFrontRegardless()
        panel.makeKey()
    }
    /// Closes the dropdown of Gauge that is open or about to close, and gives the focus back to the app that had it
    /// before. Returns that app, which comes forward a moment later; nil when there is nothing to give back.
    var giveBackFocus: () -> pid_t? = { nil }
    /// When the mouse button was pressed for the click that is being handled, in seconds since the Mac started; nil
    /// when it isn't a click.
    var clickBegan: () -> TimeInterval? = {
        guard NSApplication.shared.currentEvent?.type == .leftMouseUp else { return nil }
        let age = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return ProcessInfo.processInfo.systemUptime - age
    }
    /// Seconds since the Mac started, as events have them.
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Runs an action at each press of a mouse button that isn't on the panel, until what it returns is called. The
    /// click does what it always does.
    var watchClicks: @MainActor (ClipPanel, @escaping @MainActor () -> Void) -> @MainActor () -> Void = {
        PanelDesktop.watchClicks(beside: $0, $1)
    }
    /// Every screen there is.
    var screens: () -> [Screen] = { NSScreen.screens.compactMap(Screen.init) }
    /// The one with the pointer.
    var screenWithPointer: () -> Screen? = {
        let screens = NSScreen.screens
        let index = PanelDesktop.index(of: NSEvent.mouseLocation, in: screens.map(\.frame))
        return (index.map { screens[$0] } ?? .main).flatMap(Screen.init)
    }
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Whether the panel has the keyboard, or something that belongs to it.
    var hasKeys: (ClipPanel) -> Bool = { panel in
        NSApplication.shared.windows.contains { $0.isKeyWindow && ($0 is QLPreviewPanel || $0.isPart(of: panel)) }
    }
    /// Makes a window one of the panel, in front of it, which also shows it.
    var addWindow: (ClipPanel, NSWindow) -> Void = { $0.addChildWindow($1, ordered: .above) }
    /// Copies what is selected in a text.
    var copy: (NSText) -> Void = { $0.copy(nil) }
    /// Selects files in Finder.
    var showInFinder: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Opens Clipboard's page in Gauge's Settings.
    var openSettings: () -> Void = {}
    /// Opens a menu with its corner at a point of a view, and returns once it is closed.
    var popUp: @MainActor (NSMenu, CGPoint, NSView) -> Void = { PanelDesktop.popUp($0, at: $1, in: $2) }

    /// The windows on the screen that are as high as a menu, other than the panel and its Quick Look.
    var menuWindows: () -> [NSWindow] = {
        NSApplication.shared.windows.filter {
            $0.isVisible && $0.level >= .popUpMenu && !($0 is ClipPanel) && !($0 is QuickLookPanel)
        }
    }
    /// Begins to drag items out of a view, with the event of the mouse that it begins with.
    var drag: @MainActor (NSView, [NSDraggingItem], NSEvent, any NSDraggingSource) -> Void = {
        let session = $0.beginDraggingSession(with: $1, event: $2, source: $3)
        session.animatesToStartingPositionsOnCancelOrFail =
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Tells of windows, menus and screens, and of Gauge itself.
    var center = NotificationCenter.default
    /// Tells of other apps, Spaces and sleep.
    var workspace = NSWorkspace.shared.notificationCenter
    /// Tells that the screen was locked, and unlocked.
    var locks: NotificationCenter = DistributedNotificationCenter.default()

    /// Which of `frames`, those of the screens, has the pointer at `point`. Its lowest row can be told as the very
    /// bottom of the frame, which macOS's own rule gives to a screen below.
    static func index(of point: CGPoint, in frames: [CGRect]) -> Int? {
        frames.firstIndex { NSMouseInRect(point, $0, false) } ?? frames.firstIndex { $0.contains(point) }
    }

    /// With a little room below the point macOS would cut the menu off there and let it scroll. Only a menu that it
    /// opens for a click by itself is moved up as a whole.
    private static func popUp(_ menu: NSMenu, at point: CGPoint, in view: NSView) {
        guard let window = view.window, let visible = window.screen?.visibleFrame else {
            menu.popUp(positioning: nil, at: point, in: view)
            return
        }
        let corner = PanelPlacement.menuCorner(
            for: menu.size, at: window.convertPoint(toScreen: view.convert(point, to: nil)), in: visible,
            isMirrored: menu.userInterfaceLayoutDirection == .rightToLeft)
        menu.popUp(positioning: nil, at: view.convert(window.convertPoint(fromScreen: corner), from: nil), in: view)
    }

    private static func watchClicks(
        beside panel: ClipPanel, _ action: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let others = NSEvent.addGlobalMonitorForEvents(matching: clicks) { _ in MainActor.assumeIsolated(action) }
        let own = NSEvent.addLocalMonitorForEvents(matching: clicks) { event in
            MainActor.assumeIsolated { if event.window?.isPart(of: panel) != true { action() } }
            return event
        }
        return { [others, own].compactMap(\.self).forEach(NSEvent.removeMonitor) }
    }

    /// What macOS calls that, and its end. They have no constants.
    static let locked = Notification.Name("com.apple.screenIsLocked")
    static let unlocked = Notification.Name("com.apple.screenIsUnlocked")
}

extension PanelDesktop.Screen {
    fileprivate init?(_ screen: NSScreen) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let id = screen.deviceDescription[key] as? CGDirectDisplayID else { return nil }
        self.init(id: id, visible: screen.visibleFrame)
    }
}

extension NSWindow {
    /// Whether it is `window`, or a popover, menu or sheet of it.
    func isPart(of window: NSWindow) -> Bool {
        self === window || (sheetParent ?? parent)?.isPart(of: window) == true
    }
}
