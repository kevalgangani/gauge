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

    /// False in tests, which would otherwise take the keyboard from whoever uses the Mac.
    var isOnScreen = true
    /// Every screen there is.
    var screens: () -> [Screen] = { NSScreen.screens.compactMap(Screen.init) }
    /// The one with the pointer.
    var screenWithPointer: () -> Screen? = {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        return (screen ?? .main).flatMap(Screen.init)
    }
    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Whether the panel has the keyboard, or something that belongs to it.
    var hasKeys: (ClipPanel) -> Bool = { panel in
        NSApplication.shared.windows.contains { $0.isKeyWindow && ($0 is QLPreviewPanel || $0.isPart(of: panel)) }
    }
    /// Selects files in Finder.
    var showInFinder: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }

    /// Tells of windows, menus and screens.
    var center = NotificationCenter.default
    /// Tells of other apps, Spaces and sleep.
    var workspace = NSWorkspace.shared.notificationCenter
    /// Tells that the screen was locked.
    var locks: NotificationCenter = DistributedNotificationCenter.default()

    /// What macOS calls that. It has no constant.
    static let locked = Notification.Name("com.apple.screenIsLocked")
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
