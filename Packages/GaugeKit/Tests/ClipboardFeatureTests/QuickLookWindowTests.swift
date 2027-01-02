import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins the window of Quick Look: where it lies, that it never has the keyboard, and that it goes with the panel.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct QuickLookWindowTests {
    private typealias Harness = WindowHarness

    private func window(_ harness: Harness) -> QuickLookPanel { harness.controller.quickLookWindow.panel }

    private func isInSearch(_ harness: Harness) -> Bool {
        (harness.controller.panel?.firstResponder as? NSText)?.delegate is NSSearchField
    }

    private func open(_ harness: Harness, _ text: String) async throws {
        try harness.press(" ", kVK_Space)
        #expect(await waitUntil { harness.controller.quickLook.content == .text(text, isWhole: true) })
        // It gets the size for the text a moment after the text.
        let size = QuickLookSize.size(for: .text(text, isWhole: true), within: CGSize(width: 1_000, height: 1_000))
        #expect(await waitUntil { window(harness).frame.size == size })
    }

    // MARK: Where it lies

    /// All of it is on the screen, and nothing of it over the cards.
    @Test(arguments: [
        CGRect(x: 0, y: 80, width: 1440, height: 790), CGRect(x: 1440, y: 0, width: 1920, height: 1055),
        CGRect(x: -3840, y: -900, width: 3840, height: 2130), CGRect(x: 0, y: 70, width: 1024, height: 540),
        CGRect(x: 0, y: 0, width: 800, height: 300),
    ]) func itLiesOverThePanel(_ visible: CGRect) {
        let panel = PanelPlacement.frame(in: visible)
        let most = PanelPlacement.mostForQuickLook(in: visible)
        for size in [most, CGSize(width: 300, height: min(100, most.height))] {
            let frame = PanelPlacement.quickLook(size, in: visible)
            #expect(visible.contains(frame) && abs(frame.midX - panel.midX) <= 1)
            // The top row is 52 pt high, and the cards begin below it.
            #expect(frame.minY >= min(panel.maxY - 52, visible.maxY - 14))
            if visible.height > 700 { #expect(frame.minY == panel.maxY + 10) }
        }
        #expect(most.width <= visible.width * 0.8 && most.height <= visible.height * 0.8)
    }

    @Test func itIsAsLargeAsWhatItShows() throws {
        let most = CGSize(width: 1_200, height: 700)
        func size(_ content: QuickLook.Content) -> CGSize { QuickLookSize.size(for: content, within: most) }
        func picture(_ width: Int, _ height: Int) throws -> QuickLook.Content {
            let data = try PictureHelperTests.picture(width, height)
            return .picture(try #require(NSBitmapImageRep(data: data)?.cgImage))
        }
        let short = size(.text("a", isWhole: true))
        let long = size(.text(String(repeating: "b\n", count: 20), isWhole: true))
        #expect(short.height < long.height && long.height < most.height && short.width == long.width)
        #expect(size(.text(String(repeating: "b\n", count: 5_000), isWhole: false)).height == most.height)
        // A bar that is always shown has room beside the lines.
        let text = QuickLook.Content.text("a", isWhole: true)
        let side = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        let over = QuickLookSize.size(for: text, within: most, bars: .overlay)
        let beside = QuickLookSize.size(for: text, within: most, bars: .legacy)
        #expect(side > 0 && beside == CGSize(width: over.width + side, height: over.height))
        // The shape of the picture stays.
        let wide = size(try picture(1_800, 600))
        #expect(wide.width == most.width && abs((wide.width - 20) / (wide.height - 61) - 3) < 0.01)
        let tall = size(try picture(600, 1_800))
        #expect(tall.height == most.height && tall.width == 360)
        #expect(size(try picture(500, 400)) == CGSize(width: 520, height: 461))
        for content in [QuickLook.Content.hidden, .gone, .failed, .color("#FF0000"), try picture(1, 1)] {
            #expect(size(content).width >= 360 && size(content).height >= 240)
        }
    }

    @Test func itGoesAlongWithThePanel() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await open(harness, "b")
            let window = window(harness)
            #expect(try window.parent === harness.panel && !window.frame.isEmpty)
            #expect(try window.frame.minY == harness.panel.frame.maxY + 10)
            harness.screens[0] = PanelDesktop.Screen(id: 1, visible: CGRect(x: 0, y: 0, width: 1280, height: 740))
            harness.center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            // A screen with one pixel to the point has no halves.
            #expect(abs(window.frame.midX - 640) <= 0.5)
            #expect(window.frame.minY == 14 + 338 + 10 && window.frame.maxY <= 740 - 14)
            harness.screens = [Harness.second]
            harness.center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            #expect(!harness.controller.isOpen && window.parent == nil && window.contentView == nil)
        }
    }

    /// It is there before the content is, and was on another screen the last time.
    @Test func itOpensAtItsPlaceAtOnce() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(harness, "a")
            harness.controller.close()
            harness.pointer = Harness.second
            harness.controller.open()
            #expect(await waitUntil { harness.model.hasLoaded })
            try await open(harness, "a")
            let (first, second) = (harness.addedPlaces[0], harness.addedPlaces[1])
            #expect(Harness.first.visible.contains(first) && Harness.second.visible.contains(second))
            // The size for a content that isn't there yet.
            #expect(second.size == first.size && second.minY == 14 + 338 + 10)
        }
    }

    // MARK: The keyboard

    @Test func itNeverGetsTheKeyboard() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            #expect(await waitUntil { isInSearch(harness) })
            let focused = try harness.panel.firstResponder
            try await open(harness, "b")
            let window = window(harness)
            #expect(!window.canBecomeKey && !window.canBecomeMain)
            #expect(try window.styleMask.contains(.nonactivatingPanel) && window.isPart(of: harness.panel))
            #expect(try harness.panel.firstResponder === focused && harness.keyTakings == 1)
            try harness.press(" ", kVK_Space)
            #expect(window.parent == nil && !window.isVisible && window.contentView == nil)
            #expect(await waitUntil { isInSearch(harness) })
            try harness.press("x", kVK_ANSI_X)
            #expect(await waitUntil { harness.model.search == "x" })
        }
    }

    /// The panel has the keyboard, and the text that is selected is in the other window.
    @Test func whatIsSelectedInItIsCopied() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "some words")
            try await open(harness, "some words")
            let content = try #require(window(harness).contentView)
            _ = try await HostedView.elements(in: content) { _ in content.first(NSTextView.self) != nil }
            let text = try #require(content.first(NSTextView.self))
            #expect(text.acceptsFirstMouse(for: nil))
            #expect(window(harness).makeFirstResponder(text))
            text.setSelectedRange(NSRange(location: 5, length: 5))
            #expect(try harness.press("c", kVK_ANSI_C, .command))
            #expect(harness.copied == ["words"] && harness.harness.written.isEmpty && harness.controller.isOpen)
            // With nothing selected it is the item, as always.
            text.setSelectedRange(NSRange(location: 0, length: 0))
            #expect(try harness.press("c", kVK_ANSI_C, .command))
            #expect(await waitUntil { harness.harness.written == ["some words"] })
            #expect(harness.copied == ["words"])
        }
    }

    // MARK: Clicks

    /// The cards below it can be used, and it shows the one that is clicked.
    @Test func aClickOnACardShowsThatOneAndOneBesideClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await open(harness, "b")
            let look = harness.controller.quickLook
            try await harness.whileClickable { panel in
                let content = try #require(panel.contentView)
                let id = try harness.harness.id("a")
                let card = try #require(CardMenuView.find(id, in: content))
                // Another suite's window can have come to the front, and the first click only changes that.
                for _ in 0..<5 where harness.model.selection != [id] {
                    try harness.click(CGPoint(x: 60, y: 100), of: card, in: panel)
                    try await Task.sleep(for: .milliseconds(100))
                }
                #expect(await waitUntil { look.content == .text("a", isWhole: true) })
                #expect(harness.model.selection == [id])
                // Right of the last card.
                try harness.click(CGPoint(x: content.bounds.maxX - 40, y: content.bounds.midY), of: content, in: panel)
                #expect(!look.isOpen && harness.controller.isOpen)
            }
        }
    }

    /// Only what isn't about the cards closes it: nobody means that by missing a card by a little, or by scrolling.
    @Test func aPressBetweenCardsOrOnTheScrollBarKeepsIt() async throws {
        try await Harness.run { harness async throws in
            for number in 1...20 { try await harness.harness.store.save("Number \(number)") }
            try await harness.open(with: "a")
            try await open(harness, "a")
            let content = try #require(harness.panel.contentView)
            let first = try #require(CardMenuView.find(harness.harness.id("a"), in: content))
            let strip = try #require(first.enclosingScrollView)
            strip.scrollerStyle = .legacy
            strip.autohidesScrollers = false
            strip.layoutSubtreeIfNeeded()
            let card = first.convert(first.bounds, to: nil)
            let bar = try #require(strip.horizontalScroller)
            let onBar = bar.convert(CGPoint(x: bar.bounds.midX, y: bar.bounds.midY), to: nil)
            for place in [
                CGPoint(x: card.maxX + 6, y: card.midY), CGPoint(x: card.minX - 4, y: card.midY),
                CGPoint(x: card.midX, y: card.maxY + 3), onBar,
            ] {
                #expect(CardMenuView.card(at: place, in: content) == nil)
                try press(place, harness)
                #expect(harness.controller.quickLook.isOpen, "\(place)")
            }
            // The line of keys below, and the top row.
            try press(CGPoint(x: card.midX, y: 10), harness)
            #expect(!harness.controller.quickLook.isOpen)
        }
    }

    /// Not by the window: a scroll bar would wait for the release itself.
    private func press(_ place: CGPoint, _ harness: Harness) throws {
        let event = NSEvent.mouseEvent(
            with: .leftMouseDown, location: place, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)
        _ = harness.controller.followMouse(try #require(event))
    }

    /// Its own window is the one that is clicked. That never has the keyboard, and takes the first click all the same.
    @Test func itsButtonClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(harness, "a")
            let look = harness.controller.quickLook
            let window = window(harness)
            let content = try #require(window.contentView)
            #expect(content.acceptsFirstMouse(for: nil))
            let found = try await HostedView.elements(in: content) { all in
                all.contains { $0.label == "Close Quick Look" && !$0.frame.isEmpty }
            }
            let button = try #require(found.first { $0.label == "Close Quick Look" })
            // At the start, as in every window.
            #expect(button.frame.midX < window.frame.minX + 40)
            let title = try #require(found.first { $0.spoken == "Text" && $0.frame.height < 30 })
            #expect(abs(title.frame.midX - window.frame.midX) < 2)
            let place = window.convertPoint(fromScreen: CGPoint(x: button.frame.midX, y: button.frame.midY))
            // Beside every screen. Gauge isn't active and the window has no keyboard, as it always is.
            try await Harness.inTurn {
                window.setFrameOrigin(CGPoint(x: -6_000, y: 200))
                ActiveApp.show(window)
                try await ActiveApp.click(place, in: window)
            }
            #expect(!look.isOpen)
            #expect(harness.controller.isOpen)
        }
    }

    // MARK: Who sees it

    /// As the panel, before it is seen and as soon as the setting changes.
    @Test func itIsHiddenFromCaptureAsThePanelIs() async throws {
        try await Harness.run { harness async throws in
            let settings = harness.harness.settings
            try await harness.open(with: "a")
            let window = window(harness)
            // Whatever it had.
            window.sharingType = .readOnly
            #expect(settings.hidesFromCapture)
            try await open(harness, "a")
            #expect(window.sharingType == .none && harness.added == [.none])
            settings.hidesFromCapture = false
            #expect(await waitUntil { window.sharingType == .readOnly })
            settings.hidesFromCapture = true
            #expect(await waitUntil { window.sharingType == .none })
        }
    }

    @Test(arguments: [NSWorkspace.willSleepNotification, NSWorkspace.activeSpaceDidChangeNotification, nil])
    func nothingOfItIsLeftWhenNobodyIsThere(_ name: Notification.Name?) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(harness, "a")
            if let name {
                harness.workspace.post(name: name, object: nil)
            } else {
                harness.locks.post(name: PanelDesktop.locked, object: nil)
            }
            let window = window(harness)
            #expect(!harness.controller.isOpen && !harness.controller.quickLook.isOpen)
            #expect(window.parent == nil && !window.isVisible && window.contentView == nil)
        }
    }

    /// A dialog is for the same item, and comes in its place.
    @Test func aDialogClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(harness, "a")
            await harness.model.perform(.rename)
            #expect(harness.model.form != nil && !harness.controller.quickLook.isOpen)
            #expect(window(harness).parent == nil)
        }
    }
}

extension QuickLookWindowTests {
    /// What counts is what the window server has, which decides what others see. Quick Look was open before the setting
    /// changes, or opens then for the first time.
    @Test(arguments: [true, false]) func theWindowServerKnowsWhetherItIsHidden(wasOpen: Bool) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let (look, clip) = (harness.controller.quickLook, try #require(harness.model.clips.first))
            let (window, hidden) = (harness.controller.quickLookWindow.panel, NSWindow.SharingType.none)
            try await harness.whileClickable { panel in
                if wasOpen {
                    look.show(clip)
                    #expect(await waitUntil { Self.sharing(of: window) == hidden })
                    look.close()
                }
                harness.harness.settings.hidesFromCapture = false
                #expect(await waitUntil { Self.sharing(of: panel) == .readOnly })
                look.show(clip)
                #expect(await waitUntil { Self.sharing(of: window) == .readOnly })
                harness.harness.settings.hidesFromCapture = true
                #expect(await waitUntil { [panel, window].allSatisfy { Self.sharing(of: $0) == hidden } })
            }
        }
    }

    private static func sharing(of window: NSWindow) -> NSWindow.SharingType? {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(max(0, window.windowNumber)))
        let state = (list as? [[String: Any]])?.first?[kCGWindowSharingState as String] as? UInt
        return state.flatMap(NSWindow.SharingType.init)
    }
}
