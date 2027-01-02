import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// The box as a utility panel of the system, which the user can move and close.
extension QueuePanelTests {
    private var first: CGRect { MadeUpDesktop.first.visible }
    private var second: CGRect { MadeUpDesktop.second.visible }

    @Test func itIsAUtilityPanel() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            #expect(panel.styleMask.contains([.titled, .closable, .utilityWindow, .nonactivatingPanel]))
            #expect(panel.title == "Paste Queue" && panel.titleVisibility == .visible)
            let close = try #require(panel.standardWindowButton(.closeButton))
            #expect(close.isEnabled && !close.isHidden)
            for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] {
                #expect(panel.standardWindowButton(button)?.isHidden != false)
            }
            // Only by its title: a drag in it is for its rows.
            #expect(panel.isMovable && !panel.isMovableByWindowBackground)
            #expect(panel.level == .statusBar)
        }
    }

    @Test func itsCloseButtonClosesTheQueueAndKeepsTheItems() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            await harness.line(up: "a", "b")
            let button = try #require(panel.standardWindowButton(.closeButton))
            button.performClick(nil)
            #expect(!harness.queue.isOpen)
            #expect(await waitUntil { panel.contentView == nil })
            #expect(harness.texts == ["a", "b"])
            _ = try await opened(harness)
            #expect(harness.texts == ["a", "b"])
        }
    }

    /// Beside the title, and not in it: macOS draws that pale in a window that never has the keyboard.
    @Test func theNumberIsBesideTheTitle() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            try #require(panel.styleMask.contains(.titled))
            let count = try #require(panel.titlebarAccessoryViewControllers.first)
            #expect(count.layoutAttribute == .trailing)
            #expect(!AccessibilityElement(of: count.view).all.contains { !$0.label.isEmpty })
            await harness.line(up: "a", "b")
            #expect(
                await waitUntil(each: panel.layOut) {
                    AccessibilityElement(of: count.view).all.contains { $0.spoken.hasPrefix("2 items") }
                })
            #expect(count.view.frame.width > 30 && count.view.frame.height == QueuePanel.titleHeight)
        }
    }

    @Test func itStaysWhereTheUserPutIt() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            harness.desktop.drag(panel, to: CGPoint(x: 300, y: 400))
            let (corner, height) = (CGPoint(x: 300, y: panel.frame.maxY), panel.frame.height)
            @MainActor func isThere() -> Bool { panel.frame.minX == corner.x && panel.frame.maxY == corner.y }
            #expect(isThere())
            await harness.line(up: "1", "2", "3", "4")
            #expect(await waitUntil { panel.frame.height > height })
            #expect(isThere())
            harness.desktop.changeScreens(to: [MadeUpDesktop.first])
            #expect(isThere())
            // Also when it is opened again, with the pointer on another screen.
            harness.desktop.changeScreens(to: [MadeUpDesktop.first, MadeUpDesktop.second])
            harness.desktop.withPointer = MadeUpDesktop.second
            harness.tool.isQueueOpen.toggle()
            #expect(await waitUntil { panel.contentView == nil })
            let again = try await opened(harness)
            #expect(again === panel && isThere())
        }
    }

    /// It can be dragged over the edge, and comes back once the user lets go.
    @Test(arguments: [
        CGPoint(x: -200, y: 300), CGPoint(x: 400, y: -100), CGPoint(x: 400, y: 740), CGPoint(x: 3_100, y: 1_000),
        // On no screen at all.
        CGPoint(x: -9_000, y: 9_000),
    ])
    func itIsAlwaysWithinAScreen(place: CGPoint) async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            harness.desktop.drag(panel, to: place, isHeld: true)
            #expect(panel.frame.origin == place)
            harness.desktop.release()
            #expect([first, second].contains { $0.contains(panel.frame) }, "\(panel.frame)")
        }
    }

    /// What is copied meanwhile doesn't take it out of the hand.
    @Test func itGrowsOnlyAfterTheDrag() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            let height = panel.frame.height
            harness.desktop.drag(panel, to: CGPoint(x: -50, y: 300), isHeld: true)
            await harness.line(up: "1", "2", "3", "4")
            for _ in 0..<50 { await Task.yield() }
            #expect(panel.frame.origin == CGPoint(x: -50, y: 300) && panel.frame.height == height)
            harness.desktop.release()
            #expect(panel.frame.minX == 0 && panel.frame.height > height && panel.frame.maxY == 300 + height)
        }
    }

    /// Near the bottom it grows upwards, and goes back to its place when there is room.
    @Test func itMakesRoomForItsRows() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            harness.desktop.drag(panel, to: CGPoint(x: 300, y: first.minY + 10))
            let (top, height) = (panel.frame.maxY, panel.frame.height)
            await harness.line(up: "1", "2", "3", "4", "5", "6")
            #expect(await waitUntil { panel.frame.height > height + 20 && panel.frame.minY == first.minY })
            harness.queue.clear()
            #expect(await waitUntil { panel.frame.height == height })
            #expect(panel.frame.maxY == top)
        }
    }

    /// Then the place it had there says nothing any more.
    @Test func itGoesToTheCornerWhenItsScreenIsGone() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            harness.desktop.drag(panel, to: CGPoint(x: 2_000, y: 500))
            #expect(panel.frame.origin == CGPoint(x: 2_000, y: 500))
            harness.desktop.changeScreens(to: [MadeUpDesktop.first])
            #expect(panel.frame.maxX == first.maxX - 14 && panel.frame.maxY == first.maxY - 14)
            harness.desktop.changeScreens(to: [MadeUpDesktop.first, MadeUpDesktop.second])
            #expect(panel.frame.maxX == first.maxX - 14)
        }
    }

    /// macOS can move windows by itself when a screen goes away, before it tells of that or while it does. That is no
    /// choice of the user.
    @Test(arguments: [true, false]) func aMoveByMacOSIsNotRemembered(isToldFirst: Bool) async throws {
        try await Harness.run { harness async throws in
            let (panel, desktop) = (try await opened(harness), harness.desktop)
            desktop.drag(panel, to: CGPoint(x: 2_000, y: 500))
            if !isToldFirst {
                // The list is the old one yet, so this looks like a drag.
                desktop.drag(panel, to: CGPoint(x: 400, y: 200), isHeld: true)
            }
            desktop.screens = [MadeUpDesktop.first]
            if isToldFirst { desktop.drag(panel, to: CGPoint(x: 400, y: 200)) }
            desktop.changeScreens(to: [MadeUpDesktop.first])
            let corner = CGPoint(x: first.maxX - 14, y: first.maxY - 14)
            #expect(CGPoint(x: panel.frame.maxX, y: panel.frame.maxY) == corner)
            desktop.release()
            #expect(CGPoint(x: panel.frame.maxX, y: panel.frame.maxY) == corner)
            harness.tool.isQueueOpen.toggle()
            #expect(await waitUntil { panel.contentView == nil })
            _ = try await opened(harness)
            #expect(CGPoint(x: panel.frame.maxX, y: panel.frame.maxY) == corner)
            // And the user can still move it.
            desktop.drag(panel, to: CGPoint(x: 300, y: 300))
            #expect(panel.frame.origin == CGPoint(x: 300, y: 300))
            await harness.line(up: "a", "b", "c", "d")
            #expect(panel.frame.minX == 300)
        }
    }

    /// macOS would move one with a title by itself, by the real screens.
    @Test func onlyGaugeHoldsItWithinTheScreen() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            let frame = CGRect(x: -6_000, y: 200, width: 272, height: 150)
            #expect(panel.constrainFrameRect(frame, to: NSScreen.screens.first) == frame)
        }
    }
}
