import AppKit
import Testing

@testable import Gauge

/// Pins that the Settings window can be resized. SwiftUI takes `.resizable` off a
/// `Settings` scene's window after configuring it, whatever its content allows, so the
/// window was stuck at one height; the tracker puts the style back.
@MainActor
@Suite(.serialized)
struct SettingsWindowTrackerTests {
    @Test func theWindowStaysResizable() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 514), styleMask: [.titled, .closable],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let tracker = SettingsWindowTrackerView(sizer: SettingsWindowSizer(), content: SettingsWindowContent())
        window.contentView?.addSubview(tracker)
        #expect(window.styleMask.contains(.resizable))
        // As SwiftUI does once it has configured the window.
        window.styleMask.remove(.resizable)
        #expect(window.styleMask.contains(.resizable))
        // Out of the window, it stops putting the style back.
        tracker.removeFromSuperview()
        window.styleMask.remove(.resizable)
        #expect(!window.styleMask.contains(.resizable))
    }
}
