import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what closes the panel, and what doesn't.
@MainActor
@Suite(.survivesRunLoopStops) struct ClipPanelClosingTests {
    typealias Harness = WindowHarness

    private func settle() async { for _ in 0..<50 { await Task.yield() } }

    @Test func withoutTheKeyboardItCloses() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            // It went to something of its own, such as Quick Look.
            harness.center.post(name: NSWindow.didResignKeyNotification, object: try harness.panel)
            await settle()
            #expect(harness.controller.isOpen)
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.controller.isOpen })
            #expect(!harness.model.isOpen)
        }
    }

    @Test func whileAMenuIsOpenItStays() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.center.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            await settle()
            #expect(harness.controller.isOpen)
            harness.center.post(name: NSMenu.didEndTrackingNotification, object: nil)
            #expect(await waitUntil { !harness.controller.isOpen })
        }
    }

    /// Counts how often it was told to go.
    private final class Menu: NSMenu {
        nonisolated(unsafe) var cancellations = 0
        override func cancelTracking() { cancellations += 1 }
    }

    @Test func anOpenMenuGoesWithIt() async throws {
        try await Harness.run { harness async throws in
            let (menu, closed) = (Menu(), Menu())
            try await harness.open()
            harness.center.post(name: NSMenu.didBeginTrackingNotification, object: closed)
            harness.center.post(name: NSMenu.didEndTrackingNotification, object: closed)
            harness.center.post(name: NSMenu.didBeginTrackingNotification, object: menu)
            harness.controller.close()
            #expect(menu.cancellations == 1 && closed.cancellations == 0)
        }
    }

    @Test func hidingGaugeClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.center.post(name: NSApplication.didHideNotification, object: nil)
            #expect(!harness.controller.isOpen && !harness.model.isOpen)
        }
    }

    /// A dropdown of Gauge was open, so Gauge is the active app until the one before it has the focus again.
    @Test func openedOverADropdownItBelongsToTheAppBefore() async throws {
        try await Harness.run { harness async throws in
            harness.harness.mac.front = getpid()
            harness.givenBack = PanelHarness.app
            try await harness.open()
            #expect(harness.model.app == PanelHarness.app && harness.keyTakings == 1)
            // Gauge gives the focus away, and with it the panel loses the keyboard.
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            await settle()
            #expect(harness.controller.isOpen)
            harness.harness.mac.front = PanelHarness.app
            harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            harness.center.post(name: NSApplication.didResignActiveNotification, object: nil)
            #expect(await waitUntil { harness.keyTakings == 2 })
            #expect(harness.controller.isOpen)
            harness.hasKeys = true
            await settle()
            // From now on it is as always.
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.controller.isOpen })
            #expect(harness.keyTakings == 2)
        }
    }

    @Test func anotherAppThanTheOneBeforeClosesItToo() async throws {
        try await Harness.run { harness async throws in
            harness.harness.mac.front = getpid()
            harness.givenBack = PanelHarness.app
            try await harness.open()
            harness.harness.mac.front = 7
            harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            #expect(!harness.controller.isOpen)
        }
    }

    /// Pressing the mouse button on the icon can take the keyboard away already. Letting go mustn't open it again.
    @Test func aClickOnTheIconDoesntOpenWhatItClosed() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.clickBegan = ProcessInfo.processInfo.systemUptime
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.controller.isOpen })
            harness.controller.iconClicked()
            #expect(!harness.controller.isOpen)
            // The next click does.
            harness.clickBegan = ProcessInfo.processInfo.systemUptime
            harness.controller.iconClicked()
            #expect(harness.controller.isOpen)
            harness.controller.iconClicked()
            #expect(!harness.controller.isOpen)
            // Closed by the click itself, or opened by VoiceOver, which doesn't click.
            harness.clickBegan = nil
            harness.controller.iconClicked()
            #expect(harness.controller.isOpen)
        }
    }

    @Test func anotherAppClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            // macOS can tell late of the app it was opened from.
            harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            #expect(harness.controller.isOpen)
            harness.harness.mac.front = 7
            harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            #expect(!harness.controller.isOpen && !harness.model.isOpen)
        }
    }

    @Test(arguments: [
        NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.willSleepNotification,
        NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
    ])
    func anotherSpaceAndSleepCloseIt(_ name: Notification.Name) async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.workspace.post(name: name, object: nil)
            #expect(!harness.controller.isOpen)
        }
    }

    @Test func lockingTheScreenClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.locks.post(name: PanelDesktop.locked, object: nil)
            #expect(!harness.controller.isOpen)
        }
    }

    @Test func itClosesWithItsScreenAndFollowsItsSize() async throws {
        try await Harness.run { harness async throws in
            let name = NSApplication.didChangeScreenParametersNotification
            harness.pointer = Harness.second
            try await harness.open()
            let smaller = PanelDesktop.Screen(id: 2, visible: CGRect(x: 1440, y: 0, width: 1280, height: 700))
            harness.screens = [Harness.first, smaller]
            harness.center.post(name: name, object: nil)
            #expect(try harness.panel.frame == PanelPlacement.frame(in: smaller.visible))
            harness.screens = [Harness.first]
            harness.center.post(name: name, object: nil)
            #expect(!harness.controller.isOpen)
        }
    }

    /// Once closed it listens to nothing: what comes then is for the next opening.
    @Test func aClosedOneListensToNothing() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.controller.close()
            harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            harness.center.post(name: NSMenu.didBeginTrackingNotification, object: nil)
            try await harness.open()
            #expect(harness.controller.isOpen)
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.controller.isOpen })
        }
    }

    @Test func itsPopoversAndSheetsBelongToIt() {
        let (panel, child, other) = (ClipPanel(), NSWindow(), NSWindow())
        panel.addChildWindow(child, ordered: .above)
        #expect(panel.isPart(of: panel) && child.isPart(of: panel) && !other.isPart(of: panel))
        panel.removeChildWindow(child)
    }
}
