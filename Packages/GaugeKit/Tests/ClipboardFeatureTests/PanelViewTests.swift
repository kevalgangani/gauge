import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what the whole panel shows, and that all of it can be reached. One after the other: whole panels keep the main
/// actor busy, and other suites wait for it.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct PanelViewTests {
    static let size = CGSize(width: 1_412, height: 338)

    func host(_ model: PanelModel, width: CGFloat = size.width, height: CGFloat = size.height) -> HostedView {
        HostedView(PanelView(model: model).frame(height: height), width: width)
    }

    func cards(in elements: [AccessibilityElement]) -> [AccessibilityElement] {
        elements.filter { $0.label.contains(", from ") }
    }

    private func menuTitles(_ model: PanelModel) -> [String] {
        ClipMenu(model: model, ids: model.selection).menu().items.filter { !$0.isSeparatorItem }.map(\.title)
    }

    // MARK: Cards

    @Test func onlyCardsInSightAreBuilt() async throws {
        try await PanelHarness.run { harness async throws in
            for number in 1...1_000 { try await harness.store.save("Number \(number)", from: "Notes") }
            await harness.open()
            while harness.model.clips.count < 1_000 { await harness.model.loadMore() }
            let hosted = host(harness.model)
            let found = cards(in: try await hosted.elements())
            #expect(!found.isEmpty && found.count < 30)
            #expect(found.first?.label.hasPrefix("Text, Number 1000, ") == true)
        }
    }

    @Test func theEndOfTheListLoadsMore() async throws {
        try await PanelHarness.run { harness async throws in
            for number in 1...150 { try await harness.store.save("Number \(number)") }
            await harness.open()
            let model = harness.model
            let hosted = host(model)
            _ = try await hosted.elements()
            #expect(model.clips.count == 100)
            model.select(try #require(model.clips.last).id, extending: false, range: false)
            _ = try await hosted.elements { _ in model.clips.count == 150 }
            #expect(model.clips.count == 150)
        }
    }

    @Test func theStripFollowsTheSelection() async throws {
        try await PanelHarness.run { harness async throws in
            for number in 1...50 { try await harness.store.save("Number \(number)", from: "Notes") }
            await harness.open()
            let hosted = host(harness.model)
            _ = try await hosted.elements()
            harness.model.move(30)
            // It glides there.
            let sight = hosted.window.frame.insetBy(dx: 3, dy: 0)
            let found = try await hosted.elements {
                cards(in: $0).contains { $0.isSelected && sight.contains($0.frame) }
            }
            let marked = try #require(cards(in: found).first { $0.isSelected })
            #expect(marked.label.hasPrefix("Text, Number 20, "))
            #expect(hosted.window.frame.insetBy(dx: 3, dy: 0).contains(marked.frame))
        }
    }

    /// In both directions of writing.
    @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func aNewCopyDoesntMoveTheCardsInSight(_ direction: LayoutDirection) async throws {
        try await PanelHarness.run { harness async throws in
            for number in 1...50 { try await harness.store.save("Number \(number)", from: "Notes") }
            await harness.open()
            let view = PanelView(model: harness.model).frame(height: Self.size.height)
            let hosted = HostedView(view.environment(\.layoutDirection, direction), width: Self.size.width)
            _ = try await hosted.elements()
            harness.model.move(30)
            @MainActor func place(in found: [AccessibilityElement]) -> CGFloat? {
                cards(in: found).first { $0.label.hasPrefix("Text, Number 20, ") }?.frame.minX
            }
            // It glides there, and then stays for a while.
            var (before, turns): (CGFloat?, Int) = (nil, 0)
            _ = try await hosted.elements { found in
                let now = place(in: found)
                turns = now == before ? turns + 1 : 0
                before = now
                return now.map { (0..<Self.size.width).contains($0) } == true && turns == 15
            }
            try await harness.store.save("New", from: "Notes")
            #expect(await waitUntil { harness.model.clips.count == 51 })
            _ = try await hosted.elements()
            let after = place(in: try await hosted.elements { place(in: $0) == before })
            #expect(before != nil && before == after)
        }
    }

    @Test func theSelectedOnesSaySo() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            try harness.select("c", "a")
            let found = try await host(harness.model).elements()
            let marked = found.filter { $0.isSelected && $0.label.hasPrefix("Text, ") }
            #expect(marked.map { $0.label.prefix(7) } == ["Text, c", "Text, a"])
            // The one the keys move from is told from the others.
            #expect(marked.map(\.text) == ["", "current item"])
            #expect(found.contains { $0.text == "2 selected" })
        }
    }

    // MARK: What can be done

    @Test func everyActionIsOfferedToVoiceOver() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            harness.settings.linkPreviews = true
            await harness.open()
            let model = harness.model
            let hosted = host(model, width: 3_000)
            let found = cards(in: try await hosted.elements())
            #expect(found.count == model.clips.count)
            for (clip, card) in zip(model.clips, found) {
                let offered = model.actions(for: [clip.id])
                let names = offered.map { ClipMenu(model: model, ids: [clip.id]).name(of: $0) }
                #expect(Set(names).count == offered.count)
                #expect(card.actionNames.isSuperset(of: names), "\(clip.kind)")
            }
            let note = try #require(found.first { $0.label.contains("Ask about the venue") })
            #expect(note.perform("Pin"))
            #expect(await waitUntil { model.clips.contains { $0.kind == .text && $0.isPinned && $0.name == nil } })
        }
    }

    @Test func theMenuHasWhatTheMockupHas() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            #expect(
                menuTitles(model) == [
                    "Paste", "Paste as Plain Text", "Copy", "Add to Queue", "Edit…", "Rename…", "Open Link",
                    "Quick Look", "Pin", "Collection", "Travel", "Work", "New Collection…", "Delete",
                ])
            let menu = ClipMenu(model: model, ids: model.selection).menu()
            // Return and Space choose the line that is marked, and no other.
            #expect(
                !menu.items.contains { ["\r", " "].contains($0.keyEquivalent) && $0.keyEquivalentModifierMask.isEmpty })
            #expect(menu.items.filter { $0.state == .on }.map(\.title) == ["Travel"])
            model.select(model.clips[1].id, extending: true, range: false)
            #expect(menuTitles(model).first == "Paste 2 Items")
            harness.settings.pastes = false
            #expect(menuTitles(model).first == "Copy")
        }
    }

    /// Choosing the collection an item is in takes it out, as in the mockup.
    @Test func aCollectionIsChosenAndLeftInTheMenu() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            @MainActor func choose(_ title: String) throws {
                let menu = ClipMenu(model: model, ids: model.selection).menu()
                menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == title }))
            }
            try choose("Travel")
            #expect(await waitUntil { model.clips.first?.collectionID == nil })
            try choose("Work")
            #expect(await waitUntil { model.clips.first?.collectionID == model.collections.last?.id })
        }
    }

    @Test func clicksSelectAndTheMenuActsOnItsCard() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a", "b", "c", "d")
            let model = harness.model
            model.click(try harness.id("b"), [])
            #expect(harness.selected == ["b"])
            model.click(try harness.id("d"), .command)
            #expect(harness.selected == ["b", "d"])
            // A menu on one of those is for all of them.
            model.choose(for: try harness.id("b"))
            #expect(harness.selected == ["b", "d"])
            model.choose(for: try harness.id("a"))
            #expect(harness.selected == ["a"])
            model.click(try harness.id("c"), .shift)
            #expect(Set(harness.selected) == ["a", "b", "c"])
        }
    }

    /// A menu can stay open while something else gets selected.
    @Test func aMenuActsOnWhatItWasOpenedFor() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a", "b")
            let model = harness.model
            try harness.select("a")
            let menu = ClipMenu(model: model, ids: await model.idsForMenu()).menu()
            try harness.select("b")
            menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == "Delete" }))
            #expect(await waitUntil { model.clips.count == 1 })
            #expect(model.clips.map(\.excerpt) == ["b"])
        }
    }

    @Test func whatCantBeDoneIsOffAndSaysWhy() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            #expect(await waitUntil { !model.missing.isEmpty })
            let gone = try #require(model.missing.first)
            let items = ClipMenu(model: model, ids: [gone]).menu().items
            let off = items.filter { !$0.isEnabled && $0.action != nil }
            let names = ["Paste", "Paste as Plain Text", "Copy", "Add to Queue", "Show in Finder", "Quick Look"]
            #expect(off.map(\.title) == names)
            #expect(off.allSatisfy { $0.toolTip == "The files can't be found" })
            #expect(items.first { $0.title == "Delete" }?.isEnabled == true)
        }
    }

    // MARK: Top row

    @Test(arguments: [false, true]) func atTheNarrowestEveryButtonFits(_ isLong: Bool) async throws {
        try await PanelHarness.run { harness async throws in
            let names = ["Travel", "Work", "Recipes", "Reading", "Gifts"]
            let colors: [CollectionColor] = [.mint, .purple, .orange, .blue, .pink]
            let long = isLong ? " and everything else that belongs to it" : ""
            try await harness.fill(collections: zip(names, colors).map { ($0 + long, $1) })
            await harness.open()
            let hosted = host(harness.model, width: 996)
            let found = try await hosted.elements()
            let window = hosted.window.frame
            let roles = ["AXTextField", "AXSearchField", "AXPopUpButton", "AXMenuButton"]
            for label in ["Search copied items", "New Collection", "Type", "Queue", "Clipboard Settings", "History"] {
                let element = try #require(found.first { $0.label == label || $0.label.hasPrefix(label) }, "\(label)")
                #expect(window.contains(element.frame), "\(label)")
                #expect(element.frame.width > 20, "\(label)")
            }
            #expect(found.contains { roles.contains($0.role) })
        }
    }

    @Test func theTopRowChangesWhatIsListed() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            let hosted = host(model)
            try #require(await hosted.element("Pinned")).press { model.filter == .pinned }
            #expect(model.filter == .pinned)
            let travel = try #require(model.collections.first)
            try #require(await hosted.element("Travel")).press { model.filter == .collection(travel.id) }
            #expect(model.filter == .collection(travel.id))
            let found = try await hosted.elements()
            #expect(found.first { $0.label == "Travel" }?.isSelected == true)
            #expect(found.first { $0.label == "History" }?.isSelected == false)
            try #require(await hosted.element("New Collection")).press { model.dialog != nil }
            #expect(model.dialog == .newCollection(for: []))
        }
    }
}
