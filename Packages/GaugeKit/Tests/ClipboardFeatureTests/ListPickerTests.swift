import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins the control in the panel's top row that chooses the list: macOS's own, with one segment for each.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct ListPickerTests {
    private static let many = (1...20).map { ("Collection \($0)", CollectionColor.mint) }

    private func find<Found: NSView>(_ type: Found.Type, in view: NSView?) -> Found? {
        guard let view else { return nil }
        return view as? Found ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    private func host(
        _ model: PanelModel, width: CGFloat = 1_412, direction: LayoutDirection = .leftToRight
    ) async throws -> (view: HostedView, control: NSSegmentedControl) {
        let view = PanelView(model: model).frame(height: 338).environment(\.layoutDirection, direction)
        let hosted = HostedView(view, width: width)
        _ = try await hosted.elements()
        return (hosted, try #require(find(NSSegmentedControl.self, in: hosted.window.contentView)))
    }

    private func names(_ control: NSSegmentedControl) -> [String] {
        (0..<control.segmentCount).map { control.label(forSegment: $0) ?? "" }
    }

    private func chosen(_ control: NSSegmentedControl) -> String? {
        control.selectedSegment < 0 ? nil : control.label(forSegment: control.selectedSegment)
    }

    /// The segment of each list as VoiceOver has them, in reading order.
    private func segments(_ hosted: HostedView) async throws -> [AccessibilityElement] {
        try await hosted.elements().filter { $0.role == NSAccessibility.Role.radioButton.rawValue }
    }

    // MARK: What it shows

    @Test func itHasAllListsInOrder() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let (_, control) = try await host(harness.model)
            #expect(names(control) == ["History", "Pinned", "Travel", "Work"])
            #expect(control.trackingMode == .selectOne && chosen(control) == "History")
            // Only a collection has a color.
            #expect((0..<4).map { control.image(forSegment: $0) != nil } == [false, false, true, true])
        }
    }

    @Test func voiceOverHasTheNamesAndTheChosenOne() async throws {
        try await PanelHarness.run { harness async throws in
            let long = "Everything for the summer in the hills, and what has to be packed for it"
            try await harness.fill(collections: [("Travel", .mint), (long, .pink)])
            await harness.open()
            harness.model.filter = .collection(try #require(harness.model.collections.first).id)
            await harness.model.settle()
            let (hosted, control) = try await host(harness.model)
            let found = try await segments(hosted)
            #expect(try await hosted.elements().contains { $0.spoken == "Lists, Travel" })
            #expect(found.map(\.label) == ["History", "Pinned", "Travel", long])
            #expect(found.map(\.isChosenSegment) == [false, false, true, false])
            // Cut where it is shown, so the whole name is in its tooltip.
            #expect(control.toolTip(forSegment: 3) == long && control.toolTip(forSegment: 2) == nil)
            #expect(found[3].frame.width < 240)
        }
    }

    @Test func choosingMovesNothing() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let (hosted, _) = try await host(harness.model)
            let before = try await segments(hosted).map(\.frame)
            for filter in [.pinned] + harness.model.collections.map({ ClipFilter.collection($0.id) }) {
                harness.model.filter = filter
                await harness.model.settle()
                #expect(try await segments(hosted).map(\.frame) == before)
            }
        }
    }

    @Test func fromRightToLeftTheFirstIsOnTheRight() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill(collections: Self.many)
            await harness.open()
            let (hosted, _) = try await host(harness.model, direction: .rightToLeft)
            let found = try await segments(hosted)
            let (first, second) = (try #require(found.first { $0.label == "History" }), found[1])
            #expect(first.frame.minX > second.frame.minX)
            let search = try #require(await hosted.element("Search copied items"))
            #expect(search.frame.minX > first.frame.minX && hosted.window.frame.contains(first.frame))
        }
    }

    // MARK: Choosing

    @Test func aClickChoosesAndLeavesTheKeyboardInTheSearch() async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.harness.fill()
            try await harness.open()
            let panel = try harness.panel
            _ = try await HostedView.elements(in: try #require(panel.contentView)) { _ in true }
            let control = try #require(find(NSSegmentedControl.self, in: panel.contentView))
            control.selectedSegment = 1
            #expect(control.sendAction(control.action, to: control.target))
            #expect(harness.model.filter == .pinned)
            #expect((panel.firstResponder as? NSText)?.delegate is NSSearchField)
        }
    }

    /// With Keyboard Navigation on, Tab goes to the control. The arrows are then for it, and else for the cards.
    @Test func arrowsChooseWhileItHasTheFocus() async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.harness.fill()
            try await harness.open()
            let panel = try harness.panel
            let control = try #require(find(NSSegmentedControl.self, in: panel.contentView))
            let card = harness.model.selection
            #expect(panel.firstResponder is NSText)
            try harness.press("\u{F703}", kVK_RightArrow, [.function, .numericPad])
            #expect(harness.model.filter == .all && harness.model.selection != card)
            #expect(panel.makeFirstResponder(control))
            try harness.press("\u{F703}", kVK_RightArrow, [.function, .numericPad])
            #expect(harness.model.filter == .pinned)
            try harness.press("\u{F702}", kVK_LeftArrow, [.function, .numericPad])
            try harness.press(" ", kVK_Space)
            #expect(harness.model.filter == .all && harness.harness.requests.quickLooks.isEmpty)
            #expect(harness.controller.isOpen)
            // All other keys do what they always do.
            try harness.press("\u{1B}", kVK_Escape)
            #expect(!harness.controller.isOpen)
        }
    }

    // MARK: The kinds

    @Test func theMenuBesideItLimitsToOneKind() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            let (hosted, _) = try await host(model)
            let button = try #require(find(NSPopUpButton.self, in: hosted.window.contentView))
            let titles = ["All types", "", "Text", "Links", "Images", "Files", "Colors"]
            #expect(button.itemArray.map(\.title) == titles && button.titleOfSelectedItem == "All types")
            let width = button.frame.width
            for (title, kind) in [("Links", ClipKind.link), ("Colors", .color)] {
                button.menu?.performActionForItem(at: button.indexOfItem(withTitle: title))
                #expect(model.kind == kind)
            }
            _ = try await hosted.elements()
            // Whoever else changes it, as the button under "No matches" does.
            model.kind = nil
            _ = try await hosted.elements { _ in button.titleOfSelectedItem == "All types" }
            #expect(button.titleOfSelectedItem == "All types" && button.frame.width == width)
        }
    }

    // MARK: Many lists, and changes to them

    @Test func theChosenOneOfManyIsInSight() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill(collections: Self.many)
            await harness.open()
            let model = harness.model
            let (hosted, control) = try await host(model, width: 996)
            let clip = try #require(control.superview?.superview)
            let filters = [model.collections.last, model.collections.first].compactMap(\.self).map {
                ClipFilter.collection($0.id)
            }
            for filter in filters + [.all] {
                model.filter = filter
                await model.settle()
                let found = try await hosted.elements()
                let segment = try #require(found.first { $0.isChosenSegment })
                let sight = hosted.window.convertToScreen(clip.convert(clip.bounds, to: nil))
                #expect(sight.insetBy(dx: -1, dy: -1).contains(segment.frame), "\(segment.label)")
                let add = try #require(found.first { $0.label == "New Collection" })
                #expect(hosted.window.frame.contains(add.frame) && !sight.intersects(add.frame))
            }
        }
    }

    /// Also with the wheel of a mouse, which turns up and down. It ends at the last name.
    @Test func theOthersCanBeScrolledTo() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill(collections: Self.many)
            await harness.open()
            let (_, control) = try await host(harness.model, width: 996)
            let scroller = try #require(control.superview?.superview as? NSClipView)
            #expect(scroller.bounds.minX == 0)
            @MainActor func turn(_ lines: Int32) throws {
                let event = CGEvent(
                    scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)
                scroller.scrollWheel(with: try #require(event.flatMap { NSEvent(cgEvent: $0) }))
            }
            try turn(-5)
            let place = scroller.bounds.minX
            // Nothing takes it back to the chosen one.
            scroller.needsLayout = true
            scroller.layoutSubtreeIfNeeded()
            #expect(place > 0 && scroller.bounds.minX == place)
            for _ in 0..<100 { try turn(-50) }
            #expect(scroller.bounds.maxX == scroller.documentRect.maxX)
            for _ in 0..<100 { try turn(50) }
            #expect(scroller.bounds.minX == 0 && harness.model.filter == .all)
        }
    }

    @Test func itFollowsWhatHappensToTheChosenCollection() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let (model, store) = (harness.model, harness.store.store)
            let (hosted, control) = try await host(model)
            let travel = try #require(model.collections.first)
            model.filter = .collection(travel.id)
            _ = try await hosted.elements { _ in chosen(control) == "Travel" }
            #expect(chosen(control) == "Travel")
            _ = try await store.addCollection("Recipes", .orange)
            _ = try await hosted.elements { _ in control.segmentCount == 5 }
            #expect(names(control) == ["History", "Pinned", "Travel", "Work", "Recipes"])
            #expect(chosen(control) == "Travel")
            try await store.renameCollection(travel.id, to: "Holidays in the hills", .pink)
            _ = try await hosted.elements { _ in chosen(control) == "Holidays in the hills" }
            #expect(chosen(control) == "Holidays in the hills" && model.filter == .collection(travel.id))
            try await store.deleteCollection(travel.id)
            _ = try await hosted.elements { _ in chosen(control) == "History" }
            #expect(names(control) == ["History", "Pinned", "Work", "Recipes"])
            #expect(chosen(control) == "History" && model.filter == .all)
        }
    }
}
