import AppKit
import GaugeTestSupport
import Testing

/// Finds the popover a press brings up. SwiftUI shows none in a window that isn't on screen.
@MainActor
enum OpenedPopover {
    /// Presses with `open` and returns the window of the popover it brings up over `window`. Nobody sees it: it is
    /// transparent before it is on screen.
    static func window(over window: NSWindow, _ open: () throws -> Void) async throws -> NSWindow {
        window.orderBack(nil)
        let before = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
        let observer = NotificationCenter.default.addObserver(
            forName: NSPopover.willShowNotification, object: nil, queue: nil
        ) { notification in
            let popover = notification.object as? NSPopover
            MainActor.assumeIsolated { popover?.contentViewController?.view.window?.alphaValue = 0 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try open()
        let opened = { NSApp.windows.first { $0.isVisible && !before.contains($0.windowNumber) } }
        #expect(await waitUntil { opened() != nil })
        return try #require(opened())
    }
}
