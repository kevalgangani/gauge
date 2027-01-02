import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// The queue's window and Quick Look's, which can both be open.
extension PanelQueueTests {
    /// So narrow that Quick Look would lie over the queue if it were in the middle.
    private static let narrow = PanelDesktop.Screen(id: 1, visible: CGRect(x: 0, y: 70, width: 1_152, height: 650))
    private static let middle = narrow.visible.midX

    /// A screen with one pixel to the point has no halves.
    private static func isInTheMiddle(_ look: NSPanel) -> Bool { abs(look.frame.midX - middle) <= 0.5 }

    /// Runs `body` with a long text in Quick Look, and the same in the queue. Both are open.
    private func withBoth(
        _ body: @MainActor (Harness, _ look: NSPanel, _ queue: NSPanel) async throws -> Void
    ) async throws {
        try await run(on: Self.narrow) { harness in
            try await harness.open(with: String(repeating: "a\n", count: 100))
            harness.panel.quickLook.show(try #require(harness.model.clips.first))
            let look = harness.panel.quickLookWindow.panel
            #expect(await waitUntil { look.frame.width > 600 && Self.isInTheMiddle(look) })
            harness.queue.add(harness.model.clips)
            harness.tool.isQueueOpen = true
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            try await body(harness, look, try #require(harness.tool.queueBox?.panel))
        }
    }

    /// The queue lies at the top right. Quick Look goes to its left, and gets narrower only when it has to.
    @Test(arguments: [800, 1_024, 1_152, 1_280, 1_440, 1_728, 2_560], [500, 700, 1_055])
    func quickLookLiesBesideTheQueue(
        _ width: CGFloat, _ height: CGFloat
    ) {
        let visible = CGRect(x: 100, y: 70, width: width, height: height)
        let queue = QueuePanel.frame(height: QueuePanel.limit(in: visible), in: visible)
        let most = PanelPlacement.mostForQuickLook(in: visible, beside: queue)
        let usual = PanelPlacement.mostForQuickLook(in: visible)
        #expect(most.height == usual.height && most.width <= usual.width && most.width >= 360)
        for size in [most, CGSize(width: 360, height: min(240, most.height))] {
            let frame = PanelPlacement.quickLook(size, in: visible, beside: queue)
            #expect(frame.size == size && visible.contains(frame) && !frame.intersects(queue))
            let middle = PanelPlacement.quickLook(size, in: visible)
            #expect(frame.minY == middle.minY && frame.minX <= middle.minX)
            if !middle.insetBy(dx: -10, dy: -10).intersects(queue) { #expect(frame == middle) }
        }
    }

    /// The user can put the queue anywhere. Quick Look goes to the nearer side that has room, and covers the queue only
    /// when neither has.
    @Test(arguments: [800, 1_152, 1_728], [0, 0.25, 0.5, 0.75, 1]) func quickLookLiesBesideTheQueueAnywhere(
        _ width: CGFloat, _ place: CGFloat
    ) {
        let visible = CGRect(x: 100, y: 70, width: width, height: 800)
        let limit = QueuePanel.limit(in: visible)
        for top in [visible.maxY, visible.maxY - 100, visible.midY, visible.minY] {
            let corner = CGPoint(x: visible.minX + (width - QueuePanel.width) * place, y: top)
            let queue = QueuePanel.frame(height: limit, at: corner, in: visible)
            let most = PanelPlacement.mostForQuickLook(in: visible, beside: queue)
            let usual = PanelPlacement.mostForQuickLook(in: visible)
            #expect(most.height == usual.height && most.width <= usual.width && most.width >= 360)
            let room = max(queue.minX - visible.minX, visible.maxX - queue.maxX) - 24
            for size in [most, CGSize(width: 360, height: 240)] {
                let frame = PanelPlacement.quickLook(size, in: visible, beside: queue)
                let middle = PanelPlacement.quickLook(size, in: visible)
                #expect(frame.size == size && frame.minY == middle.minY && visible.contains(frame))
                if middle.insetBy(dx: -10, dy: -10).intersects(queue), room >= 360 {
                    #expect(!frame.insetBy(dx: -9, dy: -9).intersects(queue))
                } else {
                    #expect(frame == middle)
                }
            }
        }
    }

    /// Where there is no room beside it, or the queue is on another screen, it lies as it does without one.
    @Test func quickLookStaysInTheMiddleWithoutRoomBesideTheQueue() {
        for (width, x) in [(600.0, 0.0), (1_152, 1_152)] {
            let visible = CGRect(x: 0, y: 0, width: width, height: 700)
            let queue = QueuePanel.frame(height: 320, in: visible.offsetBy(dx: x, dy: 0))
            let most = PanelPlacement.mostForQuickLook(in: visible, beside: queue)
            #expect(most == PanelPlacement.mostForQuickLook(in: visible))
            #expect(
                PanelPlacement.quickLook(most, in: visible, beside: queue)
                    == PanelPlacement.quickLook(most, in: visible))
        }
    }

    @Test func neitherTheQueueNorQuickLookCoversTheOther() async throws {
        try await withBoth { harness, look, queue in
            let panel = try #require(harness.panel.panel)
            #expect(await waitUntil { !look.frame.intersects(queue.frame) })
            #expect(Self.narrow.visible.contains(look.frame) && !look.frame.intersects(panel.frame))
            // It stays there when the queue gets longer.
            let place = look.frame
            for _ in 0..<12 { harness.queue.add(harness.model.clips) }
            #expect(await waitUntil { queue.frame.height == QueuePanel.limit(in: Self.narrow.visible) })
            #expect(look.frame == place && !look.frame.intersects(queue.frame))
            harness.tool.isQueueOpen = false
            #expect(await waitUntil { Self.isInTheMiddle(look) })
            // And when the queue is there first.
            harness.panel.quickLook.close()
            harness.tool.isQueueOpen = true
            #expect(await waitUntil { queue.contentView != nil })
            harness.panel.quickLook.show(try #require(harness.model.clips.first))
            #expect(look.parent != nil && !look.frame.intersects(queue.frame))
        }
    }

    /// A hand that trembles doesn't make it go back and forth, neither a small one nor one as wide as there is room.
    @Test(arguments: [true, false]) func inTheMiddleQuickLookStaysOnItsSide(isWide: Bool) async throws {
        try await run(on: WindowHarness.first) { harness in
            try await harness.open(with: isWide ? String(repeating: "a\n", count: 100) : "a")
            harness.panel.quickLook.show(try #require(harness.model.clips.first))
            let look = harness.panel.quickLookWindow.panel
            harness.tool.isQueueOpen = true
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            let queue = try #require(harness.tool.queueBox?.panel)
            /// Where Quick Look is with the middle of the queue so far to the right of that of the screen.
            @MainActor func side(_ distance: CGFloat) -> String {
                let place = CGPoint(x: WindowHarness.first.visible.midX + distance - queue.frame.width / 2, y: 500)
                harness.desktop.drag(queue, to: place, isHeld: true)
                #expect(!look.frame.intersects(queue.frame))
                return look.frame.maxX <= queue.frame.minX ? "left" : "right"
            }
            #expect([30, 4, -4, 4, -8, 8, -8].map(side) == Array(repeating: "left", count: 7))
            #expect([-12, -4, 4, -4, 8, -8, 8].map(side) == Array(repeating: "right", count: 7))
            #expect(side(12) == "left")
        }
    }

    /// Also before the user lets go, and when the queue is opened again there.
    @Test func quickLookGoesByWhereTheQueueWasMoved() async throws {
        try await withBoth { harness, look, queue in
            let (desktop, visible) = (harness.desktop, Self.narrow.visible)
            let corner = look.frame
            #expect(corner.maxX <= queue.frame.minX - 10)
            desktop.drag(queue, to: CGPoint(x: 20, y: queue.frame.minY), isHeld: true)
            #expect(look.frame.minX >= queue.frame.maxX + 10 && visible.contains(look.frame))
            // It isn't taken out of the hand for that.
            #expect(queue.frame.minX == 20)
            desktop.drag(queue, to: CGPoint(x: 60, y: queue.frame.minY), isHeld: true)
            #expect(look.frame.minX >= queue.frame.maxX + 10)
            desktop.release()
            let place = look.frame
            #expect(place.minX >= queue.frame.maxX + 10)
            harness.tool.isQueueOpen = false
            #expect(await waitUntil { Self.isInTheMiddle(look) })
            harness.tool.isQueueOpen = true
            #expect(await waitUntil { look.frame == place })
            #expect(queue.frame.minX == 60)
            // Over the panel it is in nobody's way.
            desktop.drag(queue, to: CGPoint(x: 400, y: visible.minY))
            #expect(Self.isInTheMiddle(look))
            // Its screen has another shape now, and the queue keeps its place there.
            desktop.drag(queue, to: CGPoint(x: 20, y: 500))
            desktop.changeScreens(to: [.init(id: 1, visible: visible.insetBy(dx: 40, dy: 0))])
            #expect(queue.frame.minX == 40 && look.frame.minX >= queue.frame.maxX + 10)
            #expect(harness.panel.isOpen && look.parent != nil && !look.canBecomeKey)
        }
    }

    @Test func aClickInOneLeavesTheOtherAlone() async throws {
        try await withBoth { harness, look, queue in
            let takings = harness.window.keyTakings
            for window in [queue, look] {
                let point = CGPoint(x: window.frame.width / 2, y: window.frame.height - 60)
                ActiveApp.clickAtOnce(point, in: window)
                for _ in 0..<50 { await Task.yield() }
                #expect(harness.panel.isOpen && harness.panel.quickLook.isOpen && look.parent != nil)
                #expect(harness.queue.isOpen && harness.queue.entries.count == 1 && queue.contentView != nil)
                #expect(harness.window.keyTakings == takings && !look.canBecomeKey && !queue.canBecomeKey)
            }
            // What is pasted from the queue goes to the app in front, so both of the panel's windows close.
            await harness.queue.pasteNext()
            #expect(harness.window.harness.written.count == 1 && !harness.panel.isOpen && look.parent == nil)
            #expect(harness.queue.isOpen)
        }
    }

    @Test func bothAreHiddenFromScreenSharing() async throws {
        try await withBoth { harness, look, queue in
            let settings = harness.window.harness.settings
            for hides in [true, false] {
                settings.hidesFromCapture = hides
                let type: NSWindow.SharingType = hides ? .none : .readOnly
                #expect(await waitUntil { look.sharingType == type && queue.sharingType == type })
            }
        }
    }
}
