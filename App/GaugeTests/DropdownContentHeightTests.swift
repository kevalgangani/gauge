import AppKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the dropdown's fixed content height: as tall as the tallest screen, and taller again
/// when a taller screen is connected, so no dropdown outgrows the view the popover clips.
@MainActor
struct DropdownContentHeightTests {
    /// Screen heights the test changes, as connecting or removing displays would.
    private final class Screens {
        var heights: [CGFloat]
        init(_ heights: [CGFloat]) { self.heights = heights }
    }

    private func makeController(_ screens: Screens) -> DropdownPopoverController {
        let content = PopoverContent(
            detail: AnyView(Color.clear.frame(width: 200, height: 100)), menuItems: [], dismiss: {})
        return DropdownPopoverController(
            content: NSHostingController(rootView: content), popover: NSPopover(), screenHeights: { screens.heights })
    }

    @Test func contentIsAsTallAsTheTallestScreen() {
        let controller = makeController(Screens([900, 1440]))
        controller.loadViewIfNeeded()
        #expect(controller.content.view.frame.height == 1440)
    }

    @Test func contentFollowsTheScreensWhenTheyChange() {
        let screens = Screens([900])
        let controller = makeController(screens)
        controller.loadViewIfNeeded()
        screens.heights = [900, 2160]
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        #expect(controller.content.view.frame.height == 2160)
    }
}
