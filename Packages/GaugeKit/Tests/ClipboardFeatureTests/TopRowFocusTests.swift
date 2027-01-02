import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins who gets the keys once a control of the top row was clicked, or has the focus after Tab.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct TopRowFocusTests {
    private typealias Harness = WindowHarness

    private func open(_ harness: Harness) async throws -> (panel: ClipPanel, lists: NSSegmentedControl) {
        try await harness.harness.fill()
        try await harness.open()
        let panel = try harness.panel
        return (panel, try #require(panel.contentView?.first(NSSegmentedControl.self)))
    }

    private func isInSearch(_ panel: ClipPanel) -> Bool {
        (panel.firstResponder as? NSText)?.delegate is NSSearchField
    }

    // MARK: Clicks

    @Test func aClickOnAListChoosesItAndTheSearchKeepsTheKeyboard() async throws {
        try await Harness.run { harness async throws in
            let (panel, lists) = try await open(harness)
            try await harness.whileClickable { panel in
                // Twice, as macOS goes another way once the control was used.
                for (segment, filter) in [(1, ClipFilter.pinned), (0, .all), (1, .pinned)] {
                    try withKeyboardNavigation {
                        try harness.click(lists.middle(of: segment), of: lists, in: panel)
                    }
                    #expect(harness.model.filter == filter && isInSearch(panel))
                }
            }
            await harness.model.settle()
            try harness.press("w", kVK_ANSI_W)
            try harness.press("a", kVK_ANSI_A)
            #expect(harness.model.search == "wa" && isInSearch(panel))
            await harness.model.settle()
            let found = try #require(harness.model.clips.first)
            #expect(found.isPinned)
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.harness.mac.log.contains("write") })
            #expect(!harness.controller.isOpen)
        }
    }

    @Test func aClickOnTheTypesLeavesTheKeyboardInTheSearch() async throws {
        try await Harness.run { harness async throws in
            let (_, _) = try await open(harness)
            try await harness.whileClickable { panel in
                let button = try #require(panel.contentView?.first(NSPopUpButton.self))
                let cell = SilentCell()
                button.cell = cell
                let area = try #require(button.superview)
                try withKeyboardNavigation {
                    #expect(button.acceptsFirstResponder)
                    for (point, view) in [(CGPoint(x: 20, y: 8), button as NSView), (CGPoint(x: 3, y: 18), area)] {
                        try harness.click(point, of: view, in: panel)
                        #expect(isInSearch(panel))
                    }
                    // Once the click is over it can be reached with Tab again.
                    #expect(button.acceptsFirstResponder)
                }
                #expect(cell.openings == 2 && cell.tookFocus != true)
            }
            try harness.press("w", kVK_ANSI_W)
            #expect(harness.model.search == "w")
        }
    }

    /// Tab can reach the lists right after a click elsewhere.
    @Test func onlyAClickOnItselfKeepsTheFocusAway() async throws {
        try await Harness.run { harness async throws in
            let (_, lists) = try await open(harness)
            try await harness.whileClickable { panel in
                #expect(lists.acceptsFirstResponder)
                try harness.click(lists.middle(of: 1), of: lists, in: panel)
                #expect(lists.acceptsFirstResponder)
                let other = Asking(lists)
                other.frame = CGRect(x: 0, y: 0, width: 20, height: 20)
                panel.contentView?.addSubview(other)
                try harness.click(CGPoint(x: 5, y: 5), of: other, in: panel)
                #expect(other.answer == true)
                // macOS 27 doesn't ask the lists during a click, so this does, from a view that lies over them.
                other.removeFromSuperview()
                other.frame = try #require(panel.contentView).convert(lists.bounds, from: lists)
                panel.contentView?.addSubview(other)
                try harness.click(CGPoint(x: 50, y: 18), of: other, in: panel)
                #expect(other.answer == false)
            }
        }
    }

    /// Asks a control whether it takes the focus, while it is clicked itself.
    private final class Asking: NSView {
        private let control: NSView
        private(set) var answer: Bool?

        init(_ control: NSView) {
            self.control = control
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func mouseDown(with event: NSEvent) { answer = control.acceptsFirstResponder }
    }

    /// The collections come a moment after the panel. The names mustn't share the room that two of them had.
    @Test func theRowHasRoomForTheCollectionsAtEachOpening() async throws {
        for opening in 1...8 {
            try await Harness.run { harness async throws in
                let (panel, lists) = try await open(harness)
                let scroller = try #require(lists.enclosing(ListScroller.self))
                let hasRoom = await waitUntil(timeout: .seconds(10), each: panel.layOut) {
                    lists.segmentCount == 4 && scroller.bounds.width >= scroller.fullSize.width
                }
                let sizes = "\(opening): \(Self.sizes(of: scroller))"
                #expect(hasRoom, "\(sizes)")
                #expect(lists.frame.width >= lists.intrinsicContentSize.width, "\(sizes)")
            }
        }
    }

    private static func sizes(of scroller: ListScroller) -> String {
        let (lists, widths) = (scroller.control, (0..<scroller.control.segmentCount).map(scroller.control.width))
        return """
            \(lists.segmentCount) lists, chosen \(lists.selectedSegment), names \(widths.reduce(0, +)), needed \
            \(lists.intrinsicContentSize), lists \(lists.frame), room \(scroller.bounds), \
            waits \(scroller.needsLayout), above \(scroller.superview?.frame ?? .zero)
            """
    }

    @Test func aClickWhileScrolledChoosesWhatIsThere() async throws {
        try await Harness.run { harness async throws in
            let many = (1...20).map { ("Collection \($0)", CollectionColor.mint) }
            try await harness.harness.fill(collections: many)
            try await harness.open()
            let lists = try #require(harness.panel.contentView?.first(NSSegmentedControl.self))
            let last = try #require(harness.model.collections.last)
            harness.model.filter = .collection(last.id)
            try await harness.whileClickable { panel in
                let scroller = try #require(lists.enclosing(ListScroller.self))
                // A window that nobody sees is laid out only when asked.
                let isScrolled = await waitUntil(each: panel.layOut) { scroller.bounds.minX > 0 }
                #expect(isScrolled, "\(harness.model.filter), \(Self.sizes(of: scroller))")
                let place = scroller.bounds.minX
                let segment = lists.segmentCount - 3
                try harness.click(lists.middle(of: segment), of: lists, in: panel)
                let wanted = harness.model.collections[segment - 2]
                #expect(harness.model.filter == .collection(wanted.id) && place > 0)
            }
        }
    }

    // MARK: Keys

    /// A button of SwiftUI has the focus through a view like this one. It takes it only with Keyboard Navigation on.
    private final class FocusedButton: NSView {
        private(set) var keys: [String] = []
        override var acceptsFirstResponder: Bool { true }
        override func keyDown(with event: NSEvent) { keys.append(event.characters ?? "") }
    }

    @Test func spacePressesTheButtonWithTheFocus() async throws {
        try await Harness.run { harness async throws in
            let (panel, _) = try await open(harness)
            let (button, content) = (FocusedButton(), try #require(panel.contentView))
            content.addSubview(button)
            #expect(panel.makeFirstResponder(button))
            try harness.press(" ", kVK_Space)
            await harness.finishActions()
            #expect(button.keys == [" "] && !harness.controller.quickLook.isOpen)
            // The arrows are for the cards, as no button needs them.
            let card = harness.model.selection
            try harness.press("\u{F703}", kVK_RightArrow, [.function, .numericPad])
            #expect(button.keys == [" "] && harness.model.selection != card)
            // The view around everything is no button.
            #expect(panel.makeFirstResponder(content))
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { harness.controller.quickLook.isOpen })
        }
    }

    @Test func lettersGoToTheSearchFromEveryControl() async throws {
        try await Harness.run { harness async throws in
            let (panel, lists) = try await open(harness)
            let button = FocusedButton()
            panel.contentView?.addSubview(button)
            let types = try #require(panel.contentView?.first(NSPopUpButton.self))
            var typed = ""
            for (control, letter) in zip([lists, types, button] as [NSView], ["r", "a", "i"]) {
                try withKeyboardNavigation { #expect(panel.makeFirstResponder(control)) }
                #expect(!isInSearch(panel))
                try harness.press(letter, kVK_ANSI_A, at: harness.uptime + 60)
                typed += letter
                // After what was there, and not in its place.
                #expect(harness.model.search == typed && isInSearch(panel))
            }
            #expect(button.keys.isEmpty && harness.model.filter == .all && harness.model.kind == nil)
        }
    }

    @Test func otherKeysStayAsTheyAreOnAControl() async throws {
        try await Harness.run { harness async throws in
            let (panel, lists) = try await open(harness)
            #expect(panel.makeFirstResponder(lists))
            #expect(try harness.press("a", kVK_ANSI_A, .command))
            #expect(harness.model.selection.count == harness.model.clips.count)
            try harness.press("\t", kVK_Tab, at: harness.uptime + 60)
            #expect(harness.model.search.isEmpty && harness.model.filter == .all)
            try harness.press("\u{1B}", kVK_Escape)
            #expect(!harness.controller.isOpen)
        }
    }
}

extension NSView {
    /// The nearest view of a type around this one.
    fileprivate func enclosing<Found: NSView>(_ type: Found.Type) -> Found? {
        superview as? Found ?? superview?.enclosing(type)
    }
}
