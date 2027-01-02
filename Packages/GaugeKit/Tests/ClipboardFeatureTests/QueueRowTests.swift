import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what a row of the queue offers: its button while the pointer is over it, and its menu. Nothing shows on a
/// screen.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct QueueRowTests {
    typealias Harness = QueueHarness

    /// Runs `body` with the box of three items, laid out in its window.
    private func run(_ body: @MainActor (Harness, QueuePanel, NSView) async throws -> Void) async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b", "c")
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            let panel = try #require(harness.tool.queueBox?.panel)
            ActiveApp.show(panel)
            defer { panel.orderOut(nil) }
            try await body(harness, panel, try #require(panel.contentView))
        }
    }

    /// The places of all rows' buttons in `panel`, from the top, as VoiceOver has them.
    private func buttons(_ count: Int, in panel: QueuePanel, _ host: NSView) async throws -> [CGRect] {
        var found: [CGRect] = []
        let areThere = await waitUntil(each: panel.layOut) {
            let now = AccessibilityElement(of: host).all
                .filter { $0.isButton && $0.label == "Remove from Queue" && !$0.frame.isEmpty }
                .map { panel.convertFromScreen($0.frame) }.sorted { $0.minY > $1.minY }
            defer { found = now }
            return now.count == count && now == found
        }
        try #require(areThere, "\(found)")
        return found
    }

    /// Whether something is drawn in the middle of `frame`.
    private func isDrawn(_ frame: CGRect, in host: NSView) throws -> Bool {
        host.layoutSubtreeIfNeeded()
        let image = try #require(ViewRenderer.image(of: host))
        let area = frame.insetBy(dx: 7, dy: 7)
        var grays: Set<Int> = []
        for x in Int(area.minX * 2)..<Int(area.maxX * 2) {
            for y in Int((host.bounds.height - area.maxY) * 2)..<Int((host.bounds.height - area.minY) * 2) {
                let color = try #require(image.colorAt(x: x, y: y))
                grays.insert(Int(color.brightnessComponent * 20 + color.alphaComponent * 100))
            }
        }
        return grays.count > 2
    }

    /// As macOS tells of it. It tells once that the pointer comes in.
    static func movePointer(to place: CGPoint, in panel: QueuePanel, entering: Bool = false) throws {
        let host = try #require(panel.contentView)
        let time = ProcessInfo.processInfo.systemUptime
        if entering {
            let area = try #require(host.trackingAreas.first { $0.options.contains(.mouseMoved) })
            let crossing = NSEvent.enterExitEvent(
                with: .mouseEntered, location: place, modifierFlags: [], timestamp: time,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                trackingNumber: Int(bitPattern: ObjectIdentifier(area)), userData: nil)
            host.mouseEntered(with: try #require(crossing))
        }
        let move = NSEvent.mouseEvent(
            with: .mouseMoved, location: place, modifierFlags: [], timestamp: time, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
        host.mouseMoved(with: try #require(move))
    }

    /// The title has no ground of its own, so they would be seen there.
    @Test func scrolledRowsEndBelowTheTitle() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            for number in 1...14 { try await harness.add(Clips.text("Stop \(number) of the walk")) }
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            let panel = try #require(harness.tool.queueBox?.panel)
            let host = try #require(panel.contentView)
            let limit = QueuePanel.limit(in: MadeUpDesktop.first.visible)
            try #require(await waitUntil(each: panel.layOut) { panel.frame.height == limit })
            /// Each point from the top, over the whole width: whether it is as in `other`.
            func rows(like other: NSBitmapImageRep, _ image: NSBitmapImageRep) -> [Bool] {
                (0..<image.pixelsHigh / 2).map { row in
                    stride(from: 0, to: image.pixelsWide, by: 1).allSatisfy {
                        image.colorAt(x: $0, y: row * 2) == other.colorAt(x: $0, y: row * 2)
                    }
                }
            }
            let before = try #require(ViewRenderer.image(of: host))
            let list = try #require(host.first(NSScrollView.self))
            list.contentView.scroll(to: CGPoint(x: 0, y: 52))
            list.reflectScrolledClipView(list.contentView)
            host.layoutSubtreeIfNeeded()
            let same = rows(like: before, try #require(ViewRenderer.image(of: host)))
            #expect(same.prefix(20).allSatisfy { $0 })
            // And they have moved.
            #expect(same.dropFirst(Int(QueuePanel.titleHeight)).contains(false))
        }
    }

    /// As the texts beside them, over white in light and black in dark.
    @Test(arguments: [false, true]) func itsSymbolsCanBeSeen(isDark: Bool) throws {
        let symbols: [(String, AnyView)] = [
            ("x", AnyView(SmallButton(symbolName: "xmark", size: 9, name: Text(verbatim: "x")) {})),
            ("text", AnyView(QueueIcon(clip: QueueBoxTests.clip(.text, "a")))),
            ("link", AnyView(QueueIcon(clip: QueueBoxTests.clip(.link, "https://x.y")))),
            ("files", AnyView(QueueIcon(clip: QueueBoxTests.clip(.files, "a.txt")))),
        ]
        for (name, symbol) in symbols {
            let view = symbol.frame(width: 24, height: 24).background(isDark ? Color.black : .white)
            let picture = try #require(ViewRenderer.image(of: view, width: 24, height: 24, isDark: isDark))
            let contrast = try #require(picture.contrast(in: CGRect(x: 0, y: 0, width: 48, height: 48)))
            #expect(contrast >= 4.5, "\(name): \(contrast)")
        }
    }

    /// Whether macOS shows the pointer. It hides it when somebody types, until the mouse moves, and SwiftUI then tells
    /// no view of it. Swift can't name the function.
    private nonisolated static var isPointerShown: Bool {
        guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGCursorIsVisible") else { return true }
        return unsafeBitCast(found, to: (@convention(c) () -> Int32).self)() != 0
    }

    /// VoiceOver and Voice Control have all of them all the time.
    @Test(.enabled(if: isPointerShown, "The pointer is hidden, as it is after typing, until the mouse moves."))
    func itsButtonIsDrawnOnlyUnderThePointer() async throws {
        try await run { _, panel, host in
            let frames = try await buttons(3, in: panel, host)
            for frame in frames { #expect(try !isDrawn(frame, in: host)) }
            // Over the text of the second.
            try Self.movePointer(to: CGPoint(x: 120, y: frames[1].midY), in: panel, entering: true)
            #expect(await waitUntil { (try? isDrawn(frames[1], in: host)) == true })
            #expect(try !isDrawn(frames[0], in: host) && !isDrawn(frames[2], in: host))
            // Nothing moves for it.
            #expect(try await buttons(3, in: panel, host) == frames)
            try Self.movePointer(to: CGPoint(x: 120, y: frames[2].midY), in: panel)
            #expect(await waitUntil { (try? isDrawn(frames[1], in: host)) == false })
            #expect(await waitUntil { (try? isDrawn(frames[2], in: host)) == true })
            try Self.movePointer(to: CGPoint(x: 120, y: 4), in: panel)
            #expect(await waitUntil { (try? isDrawn(frames[2], in: host)) == false })
        }
    }

    /// Pressing it needs no pointer over it.
    @Test func itsButtonWorksWhileItIsNotDrawn() async throws {
        try await run { harness, panel, host in
            _ = try await buttons(3, in: panel, host)
            let button = AccessibilityElement(of: host).all.filter { $0.label == "Remove from Queue" && $0.isButton }
            try #require(button.count == 3)
            button[1].press { harness.texts == ["a", "c"] }
        }
    }

    /// The menu of a right click, or a click with Control, on each row.
    private func menus(in panel: QueuePanel, _ host: NSView) async throws -> [NSMenu] {
        let frames = try await buttons(3, in: panel, host)
        return try frames.map { frame in
            let place = CGPoint(x: 120, y: frame.midY)
            let found = NSEvent.mouseEvent(
                with: .rightMouseDown, location: place, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)
            let event = try #require(found)
            let view = host.hitTest(host.superview?.convert(place, from: nil) ?? place) ?? host
            return try #require(view.menu(for: event) ?? host.menu(for: event))
        }
    }

    @Test func itsMenuHasWhatCanBeDone() async throws {
        try await run { _, panel, host in
            let all = try await menus(in: panel, host)
            for menu in all {
                menu.update()
                #expect(menu.items.map(\.title) == ["Move Up", "Move Down", "", "Remove from Queue"])
            }
            // As in the system's menus, what can't be done now is there and off.
            #expect(all.map { $0.items.map(\.isEnabled)[0] } == [false, true, true])
            #expect(all.map { $0.items.map(\.isEnabled)[1] } == [true, true, false])
        }
    }

    /// The row, the line of its menu, and what comes of it.
    @Test(arguments: [(1, 0, ["b", "a", "c"]), (0, 1, ["b", "a", "c"]), (2, 3, ["a", "b"])])
    func itsMenuDoesWhatItSays(row: Int, line: Int, texts: [String]) async throws {
        try await run { harness, panel, host in
            try await menus(in: panel, host)[row].performActionForItem(at: line)
            #expect(await waitUntil { harness.texts == texts })
        }
    }
}
