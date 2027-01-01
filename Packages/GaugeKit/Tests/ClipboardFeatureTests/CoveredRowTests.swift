import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that the top row can't be used while a dialog or Quick Look lies over it.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct CoveredRowTests {
    private typealias Harness = WindowHarness

    /// What can lie over the row.
    enum Cover: CaseIterable, Sendable { case edit, rename, newCollection, delete, quickLook }

    /// The views of the row that macOS could give something to.
    private struct Row {
        let lists: NSSegmentedControl
        let types: NSPopUpButton
        let cell: SilentCell
        /// The middle of each button of SwiftUI, in the window.
        let buttons: [CGPoint]
    }

    private func open(_ harness: Harness) async throws -> Row {
        try await harness.harness.fill()
        try await harness.open()
        let content = try #require(harness.panel.contentView)
        let names = ["New Collection", "Queue", "Clipboard Settings"]
        let all = try await HostedView.elements(in: content) { all in
            names.allSatisfy { name in all.contains { $0.label == name } }
        }
        let frames = names.compactMap { name in all.first { $0.label == name }?.frame }
        try #require(frames.count == names.count)
        let row = Row(
            lists: try #require(content.first(NSSegmentedControl.self)),
            types: try #require(content.first(NSPopUpButton.self)), cell: SilentCell(),
            buttons: try frames.map { try harness.panel.convertPoint(fromScreen: CGPoint(x: $0.midX, y: $0.midY)) })
        row.types.cell = row.cell
        return row
    }

    private func put(_ cover: Cover, over harness: Harness) async throws {
        let model = harness.model
        let text = try #require(model.clips.first { $0.kind == .text && !$0.isSecret })
        model.select(text.id, extending: false, range: false)
        if cover == .delete { model.selectAll() }
        switch cover {
        case .edit: await model.perform(.edit)
        case .rename: await model.perform(.rename)
        case .newCollection: model.dialog = .newCollection(for: [])
        case .delete: await model.perform(.delete)
        case .quickLook: model.quickLook(text)
        }
        #expect(await waitUntil { self.isCovered(harness) })
        // Once it is drawn.
        let signs = ["Cancel", "Close Quick Look"]
        _ = try await HostedView.elements(in: try #require(harness.panel.contentView)) { all in
            all.contains { signs.contains($0.label) }
        }
    }

    private func isCovered(_ harness: Harness) -> Bool {
        harness.model.form != nil || harness.controller.quickLook.isOpen
    }

    private func lies(in row: Row, _ responder: NSResponder?) -> Bool {
        responder === row.lists || responder === row.types || (responder as? NSText)?.delegate is NSSearchField
    }

    private func isInSearch(_ panel: ClipPanel) -> Bool { (panel.firstResponder as? NSText)?.delegate is NSSearchField }

    /// Presses Tab as often as it takes to go around, and says whether it came to something in the row.
    private func tabLeads(to row: Row, _ modifiers: NSEvent.ModifierFlags, _ harness: Harness) throws -> Bool {
        var leads = false
        for _ in 0..<12 {
            _ = try withKeyboardNavigation { try harness.press("\t", kVK_Tab, modifiers, at: harness.uptime + 60) }
            let focused = try harness.panel.firstResponder
            if lies(in: row, focused) { leads = true }
        }
        return leads
    }

    @Test(arguments: Cover.allCases) func noClickGetsThroughIt(_ cover: Cover) async throws {
        try await Harness.run { harness async throws in
            let row = try await open(harness)
            try await harness.whileClickable { panel in
                let content = try #require(panel.contentView)
                let places =
                    [
                        row.lists.convert(row.lists.middle(of: 1), to: nil),
                        row.types.convert(CGPoint(x: 20, y: 8), to: nil),
                    ] + row.buttons
                for place in places {
                    // A click beside Quick Look closes it.
                    if !isCovered(harness) { try await put(cover, over: harness) }
                    let dialog = harness.model.dialog
                    try harness.click(content.convert(place, from: nil), of: content, in: panel)
                    #expect(harness.model.filter == .all && harness.model.kind == nil && row.cell.openings == 0)
                    #expect(harness.model.dialog == dialog && harness.settingsAsked.isEmpty)
                    #expect(!lies(in: row, panel.firstResponder) || !isCovered(harness))
                }
                // The same click works once nothing is over it.
                harness.model.form?.cancel()
                harness.controller.quickLook.close()
                #expect(await waitUntil { row.lists.isEnabled && self.isInSearch(panel) })
                try harness.click(row.lists.middle(of: 1), of: row.lists, in: panel)
                #expect(harness.model.filter == .pinned)
            }
        }
    }

    @Test(arguments: Cover.allCases) func tabDoesntLeadBehindIt(_ cover: Cover) async throws {
        try await Harness.run { harness async throws in
            let row = try await open(harness)
            try await harness.whileClickable { _ in
                // While nothing is over it, it comes to the search, and the two others would take it.
                #expect(try tabLeads(to: row, [], harness))
                try withKeyboardNavigation {
                    #expect(row.lists.acceptsFirstResponder && row.types.acceptsFirstResponder)
                }
                try await put(cover, over: harness)
                // Tab in a text writes one, and Control goes on from there.
                for modifiers in [NSEvent.ModifierFlags(), .shift, .control] {
                    #expect(try !tabLeads(to: row, modifiers, harness), "\(modifiers)")
                }
                try withKeyboardNavigation {
                    #expect(!row.lists.acceptsFirstResponder && !row.types.acceptsFirstResponder)
                }
            }
        }
    }

    @Test(arguments: Cover.allCases) func noKeyGetsBehindIt(_ cover: Cover) async throws {
        try await Harness.run { harness async throws in
            let row = try await open(harness)
            // As after Tab, or with a menu opened from there.
            let hadFocus = try withKeyboardNavigation { try harness.panel.makeFirstResponder(row.lists) }
            #expect(hadFocus)
            try await put(cover, over: harness)
            for view in [nil, row.lists, row.types] as [NSView?] {
                // Whatever gave it the focus.
                try withKeyboardNavigation { _ = try harness.panel.makeFirstResponder(view) }
                try harness.press("x", kVK_ANSI_X, at: harness.uptime + 60)
                try harness.press("\u{F703}", kVK_RightArrow, [.function, .numericPad], at: harness.uptime + 60)
                try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad], at: harness.uptime + 60)
                #expect(isCovered(harness) && harness.model.search.isEmpty)
                #expect(harness.model.filter == .all, "\(String(describing: view))")
                #expect(harness.model.kind == nil && row.cell.openings == 0)
            }
        }
    }

    /// The button beside the lists asks for a name, and the new one is there at once. What is shown stays.
    @Test func aNewCollectionIsInTheLists() async throws {
        try await Harness.run { harness async throws in
            let row = try await open(harness)
            try await harness.whileClickable { panel in
                let content = try #require(panel.contentView)
                try harness.click(content.convert(row.buttons[0], from: nil), of: content, in: panel)
                #expect(await waitUntil { harness.model.dialog == .newCollection(for: []) })
            }
            let form = try #require(harness.model.form)
            // Typed at once, it is the name and no search.
            for (letter, code) in [("H", kVK_ANSI_H), ("i", kVK_ANSI_I)] { try harness.press(letter, code) }
            #expect(await waitUntil { form.name == "Hi" } && harness.model.search.isEmpty)
            form.color = .orange
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.model.dialog == nil && row.lists.segmentCount == 5 })
            let added = try #require(harness.model.collections.first { $0.name == "Hi" })
            #expect(added.color == .orange && harness.model.filter == .all && row.lists.selectedSegment == 0)
            let place = try #require((0..<5).first { row.lists.label(forSegment: $0) == "Hi" })
            #expect(try color(of: row.lists.image(forSegment: place)) == .orange)
        }
    }

    /// The one that the middle of the dot is nearest to.
    private func color(of dot: NSImage?) throws -> CollectionColor? {
        let picture = try #require(dot?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        let middle = picture.colorAt(x: picture.pixelsWide / 2, y: picture.pixelsHigh / 2)
        let found = try #require(middle?.usingColorSpace(.sRGB))
        func distance(_ color: CollectionColor) -> CGFloat {
            guard let color = color.native.usingColorSpace(.sRGB) else { return .infinity }
            return abs(found.redComponent - color.redComponent) + abs(found.greenComponent - color.greenComponent)
                + abs(found.blueComponent - color.blueComponent)
        }
        return CollectionColor.allCases.min { distance($0) < distance($1) }
    }
}
