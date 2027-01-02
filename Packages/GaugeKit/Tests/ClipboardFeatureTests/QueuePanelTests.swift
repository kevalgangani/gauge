import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins where the box is, when it shows and that it leaves the keyboard alone. Nothing shows on a screen.
@MainActor
@Suite(.survivesRunLoopStops) struct QueuePanelTests {
    typealias Harness = QueueHarness

    /// The box of a queue that was just opened.
    private func opened(_ harness: Harness) async throws -> QueuePanel {
        let shown = harness.desktop.shown
        harness.tool.isQueueOpen.toggle()
        #expect(await waitUntil { harness.desktop.shown == shown + 1 })
        return try #require(harness.tool.queueBox?.panel)
    }

    @Test(arguments: [
        CGRect(x: 0, y: 70, width: 1_280, height: 700), CGRect(x: -1_920, y: 300, width: 1_920, height: 1_055),
        CGRect(x: 0, y: 60, width: 1_024, height: 560),
    ])
    func itIsAtTheTopRightAndLeavesRoomForThePanel(visible: CGRect) {
        let limit = QueuePanel.limit(in: visible)
        let frame = QueuePanel.frame(height: limit, in: visible)
        #expect(frame.maxX == visible.maxX - 14 && frame.maxY == visible.maxY - 14 && frame.width == 272)
        #expect(limit >= 200 && limit <= 334)
        // The panel is 338 high and 14 from the edge.
        if visible.height >= 600 { #expect(frame.minY >= visible.minY + 14 + 338) }
        #expect(QueuePanel.limit(in: CGRect(x: 0, y: 0, width: 800, height: 150)) == 122)
    }

    @Test func itNeverTakesTheKeyboard() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            #expect(!panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel))
            #expect(!panel.hidesOnDeactivate && !panel.isMovable)
            let behavior = panel.collectionBehavior
            #expect(behavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]))
            #expect(panel.level > .floating)
        }
    }

    @Test func othersSeeItOnlyWhenTheSettingSaysSo() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            #expect(panel.sharingType == .none)
            harness.panel.settings.hidesFromCapture = false
            #expect(await waitUntil { panel.sharingType == .readOnly })
            harness.panel.settings.hidesFromCapture = true
            #expect(await waitUntil { panel.sharingType == .none })
        }
    }

    @Test func itGrowsWithItsItemsAndThenScrolls() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            let (empty, top) = (panel.frame.height, panel.frame.maxY)
            await harness.copy("1")
            await harness.copy("2")
            await harness.copy("3")
            #expect(await waitUntil { panel.frame.height != empty })
            let three = panel.frame.height
            await harness.copy("4")
            #expect(await waitUntil { panel.frame.height == three + 34 })
            for number in 5...30 { await harness.copy("\(number)") }
            let limit = QueuePanel.limit(in: MadeUpDesktop.first.visible)
            #expect(await waitUntil { panel.frame.height == limit })
            #expect(panel.frame.maxY == top)
            harness.queue.clear()
            #expect(await waitUntil { panel.frame.height == empty })
        }
    }

    @Test func itStaysOnItsScreenUntilThatIsGone() async throws {
        try await Harness.run { harness async throws in
            let (first, second) = (MadeUpDesktop.first, MadeUpDesktop.second)
            harness.desktop.withPointer = second
            let panel = try await opened(harness)
            #expect(panel.frame.maxX == second.visible.maxX - 14)
            harness.desktop.withPointer = first
            await harness.copy("a")
            #expect(panel.frame.maxX == second.visible.maxX - 14)
            // The Dock grew there.
            let smaller = QueueDesktop.Screen(id: 2, visible: second.visible.insetBy(dx: 80, dy: 0))
            harness.desktop.changeScreens(to: [first, smaller])
            #expect(panel.frame.maxX == smaller.visible.maxX - 14)
            harness.desktop.changeScreens(to: [first])
            #expect(panel.frame.maxX == first.visible.maxX - 14)
            #expect(panel.frame.maxY == first.visible.maxY - 14)
        }
    }

    @Test func itClosesWithTheQueue() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            await harness.copy("a")
            harness.tool.isQueueOpen.toggle()
            #expect(await waitUntil { panel.contentView == nil })
            // It stays out of sight.
            await harness.queue.pasteNext()
            #expect(harness.desktop.shown == 1 && !panel.isVisible)
            _ = try await opened(harness)
            harness.tool.isEnabled = false
            #expect(await waitUntil { panel.contentView == nil })
        }
    }

    @Test func itsRowsAreDragged() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            await harness.line(up: "a", "b", "c")
            ActiveApp.show(panel)
            defer { panel.orderOut(nil) }
            for (from, to, order) in [("1, a", "3, c", ["b", "c", "a"]), ("3, a", "2, c", ["b", "a", "c"])] {
                let (start, end) = try await middles(of: from, to, in: panel)
                // Nothing of another test can come between.
                Mouse.dragAtOnce(from: start, to: end, in: panel)
                #expect(await waitUntil { harness.texts == order }, "\(harness.texts)")
            }
        }
    }

    /// The middles of two rows, as VoiceOver calls them, once both stay where they are: the window grows with the rows,
    /// and they slide after a drag.
    private func middles(of from: String, _ to: String, in panel: QueuePanel) async throws -> (CGPoint, CGPoint) {
        let host = try #require(panel.contentView)
        var (places, times): ([CGPoint], Int) = ([], 0)
        let isStill = await waitUntil(each: panel.layOut) {
            let all = AccessibilityElement(of: host).all
            let now = [from, to].compactMap { label in all.first { $0.label == label && !$0.frame.isEmpty } }
                .map { panel.convertFromScreen($0.frame) }.map { CGPoint(x: $0.midX, y: $0.midY) }
            times = now.count == 2 && now == places ? times + 1 : 0
            places = now
            return times == 10
        }
        try #require(isStill, "\(places)")
        return (places[0], places[1])
    }

    /// Another app is the active one, and the box isn't even the window with the keyboard.
    @Test func itsButtonsTakeTheFirstClick() async throws {
        try await Harness.run { harness async throws in
            let panel = try await opened(harness)
            await harness.line(up: "a", "b")
            ActiveApp.show(panel)
            defer { panel.orderOut(nil) }
            let host = try #require(panel.contentView)
            @MainActor func middle(of label: String) async throws -> CGPoint {
                var found: CGRect?
                #expect(
                    await waitUntil {
                        found = AccessibilityElement(of: host).all.first { $0.label == label }?.frame
                        return found.map { !$0.isEmpty } == true
                    })
                let frame = panel.convertFromScreen(try #require(found))
                return CGPoint(x: frame.midX, y: frame.midY)
            }
            try await ActiveApp.click(try await middle(of: "Remove from queue"), in: panel)
            #expect(await waitUntil { harness.texts == ["b"] })
            try await ActiveApp.click(try await middle(of: "Paste Next"), in: panel)
            #expect(await waitUntil { harness.written == ["b"] && harness.presses == 1 })
            #expect(NSApplication.shared.keyWindow !== panel)
        }
    }
}
