import AppKit
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins that a hover popover isn't shown for a dropdown whose content has gone meanwhile: AppKit
/// raises an exception then, inside the task that waited for the pointer to rest.
@Suite(.serialized) @MainActor struct HoverPopoverShowTests {
    @Test(arguments: [false, true])
    func itOpensOnlyWhileTheDropdownIsThere(goes: Bool) async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 200, height: 200), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        defer { window.close() }
        let anchor = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
        window.contentView?.addSubview(anchor)
        window.orderFrontRegardless()
        var wasAsked = false
        let controller = HoverPopoverController(prefers: .right) { [unowned window] _ in
            wasAsked = true
            // As a dropdown that is given another module's content.
            if goes { window.contentView = NSView() }
            return Color.gray.frame(width: 80, height: 40)
        }
        defer { controller.dismiss() }
        // Noted when it happens: a hover popover of another suite would close this one.
        var hasOpened = false
        controller.onVisibilityChange = { if $0 { hasOpened = true } }
        controller.anchorHovered(true, anchor: anchor)
        for _ in 0..<100 where !wasAsked { try await Task.sleep(for: .milliseconds(10)) }
        #expect(wasAsked)
        #expect(hasOpened == !goes)
    }
}
