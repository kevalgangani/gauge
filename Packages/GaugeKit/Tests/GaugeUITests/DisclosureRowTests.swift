import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct DisclosureSelectionTests {
    @Test func onlyOneRowIsOpen() {
        let selection = DisclosureSelection()
        #expect(selection.openID == nil)
        selection.toggle("a")
        selection.toggle("b")
        #expect(selection.openID == "b")
        selection.toggle("b")
        #expect(selection.openID == nil)
    }

    @Test func closingClosesWhateverIsOpen() {
        let selection = DisclosureSelection(openID: "a")
        #expect(selection.openID == "a")
        selection.close()
        #expect(selection.openID == nil)
    }
}

@Suite(.survivesRunLoopStops) @MainActor struct DisclosureRowTests {
    /// As grey as a label's note, and not in the weight of a value.
    @Test func aValueThatSaysSomethingIsAwayIsQuiet() throws {
        func value(isAway: Bool) throws -> (strength: CGFloat, start: CGFloat) {
            let row = DisclosureRow(id: "row", canOpen: false, trailing: "Not connected", isAway: isAway) {
                Text(verbatim: "VPN")
            } detail: {
            }
            let image = try #require(ViewRenderer.image(of: row.font(.callout), width: 292, isDark: false))
            let strength = image.colors(columns: 150..<292).compactMap { $0?.alphaComponent }.max() ?? 0
            return (strength, try #require(image.drawnColumns(in: 100...291)).lowerBound)
        }
        let (here, away) = (try value(isAway: false), try value(isAway: true))
        #expect(away.strength < here.strength * 0.75, "\(away) \(here)")
        #expect(away.start > here.start, "\(away) \(here)")
    }

    private func row(_ id: String, canOpen: Bool = true) -> some View {
        DisclosureRow(id: id, canOpen: canOpen) {
            Text(verbatim: "Row \(id)")
        } trailing: {
            Text(verbatim: "58 °C")
        } detail: {
            VStack {
                Text(verbatim: "Detail \(id)")
                Button(String("Quit \(id)")) {}
            }
        }
    }

    private func rows(_ selection: DisclosureSelection?) -> some View {
        VStack(spacing: 7) {
            row("a")
            row("b")
        }
        .environment(\.disclosureSelection, selection)
    }

    @Test func theHeaderLineIsOneButtonThatSaysItsState() async throws {
        let tree = HostedView(rows(DisclosureSelection(openID: "b")))
        let elements = try await tree.elements()
        #expect(elements.map(\.spoken) == ["Row a, 58 °C, Collapsed", "Row b, 58 °C, Expanded", "Detail b", "Quit b"])
        // The detail's button is one of its own, not part of the header line.
        #expect(elements.map(\.isButton) == [true, true, false, true])
    }

    @Test func pressingARowOpensItAndClosesTheOther() async throws {
        let selection = DisclosureSelection()
        let tree = HostedView(rows(selection))
        try #require(try await tree.element("Row a")).press()
        #expect(selection.openID == "a")
        try #require(try await tree.element("Row b")).press()
        #expect(selection.openID == "b")
        #expect(try await tree.element("Row a")?.text == "Collapsed")
        try #require(try await tree.element("Row b")).press()
        #expect(selection.openID == nil)
    }

    @Test func aRowThatCannotOpenIsPlainText() async throws {
        let view = row("a", canOpen: false).environment(\.disclosureSelection, DisclosureSelection(openID: "a"))
        let elements = try await HostedView(view).elements()
        #expect(elements.map(\.spoken) == ["Row a, 58 °C"])
        #expect(elements.allSatisfy { !$0.isButton })
    }

    /// Without a selection above it, as in a Combined summary, a row has nothing to open with.
    @Test func aRowWithoutASelectionIsPlainText() async throws {
        let elements = try await HostedView(rows(nil)).elements()
        #expect(elements.map(\.spoken) == ["Row a, 58 °C", "Row b, 58 °C"])
        #expect(elements.allSatisfy { !$0.isButton })
    }

    @Test func controlsBesideTheLabelStayTheirOwn() async throws {
        let view = DisclosureRow(id: "a", trailingHasControls: true) {
            Text(verbatim: "Music")
        } trailing: {
            Button("Mute") {}
        } detail: {
            EmptyView()
        }
        .environment(\.disclosureSelection, DisclosureSelection())
        let elements = try await HostedView(view).elements()
        #expect(elements.map(\.spoken) == ["Music, Collapsed", "Mute"])
        #expect(elements.map(\.isButton) == [true, true])
    }

    // MARK: Where it reacts

    /// Rows in a section are 7 pt apart. Their buttons reach over that space and past the text on
    /// both sides, as far as an open row's background.
    @Test func theButtonIsAsLargeAsTheRowsBackground() async throws {
        let tree = HostedView(rows(DisclosureSelection(openID: "b")).padding(14))
        let first = try #require(try await tree.element("Row a")).frame
        let second = try #require(try await tree.element("Row b")).frame
        #expect(first.width >= 292 + 16)
        #expect(first.height >= 21)
        #expect(second.width == first.width)
        // No more than a hairline between them reacts to neither.
        #expect(abs(first.minY - second.maxY) <= 1)
    }

    /// The label's button leaves the controls beside it alone.
    @Test func controlsAreOutsideTheButton() async throws {
        let view = DisclosureRow(id: "a", trailingHasControls: true) {
            Text(verbatim: "Music")
        } trailing: {
            Button("Mute") {}
        } detail: {
            EmptyView()
        }
        .environment(\.disclosureSelection, DisclosureSelection())
        let tree = HostedView(view.padding(14))
        let label = try #require(try await tree.element("Music")).frame
        let control = try #require(try await tree.element("Mute")).frame
        #expect(label.maxX <= control.minX)
        #expect(label.height >= 21)
        // Up to the controls: no space between them that reacts to nothing.
        #expect(control.minX - label.maxX <= 8.5)
    }

    private func image(_ selection: DisclosureSelection) throws -> NSBitmapImageRep {
        let view = rows(selection).padding(.horizontal, 14)
        return try #require(ViewRenderer.image(of: view, width: 320, isDark: false))
    }

    /// Opening a row draws a background around it. Its text goes down by the room the background has
    /// above it, never sideways, and closed rows are as far apart as plain ones.
    @Test func openingMovesTheTextOnlyDown() throws {
        let closed = try image(DisclosureSelection())
        #expect(try #require(closed.drawnColumns(in: 0...319)).lowerBound >= 14)
        let open = try image(DisclosureSelection(openID: "a"))
        #expect(try #require(open.drawnColumns(in: 0...319)) == 6...313)
        func text(_ image: NSBitmapImageRep, from top: Int) -> ClosedRange<CGFloat>? {
            image.drawnColumns(in: 0...319, rows: top..<top + 14, above: 0.4)
        }
        #expect(text(closed, from: 0) == text(open, from: Int(OpenRow.inset - RowOutset.vertical)))
        #expect(open.size.height > closed.size.height + 30)
        let plain = VStack(spacing: 7) {
            ValueRow(label: "Row a", value: "58 °C")
            ValueRow(label: "Row b", value: "58 °C")
        }
        #expect(NSHostingView(rootView: plain).fittingSize.height == closed.size.height)
    }

    /// As much room above the row's line as below its detail, or it looks squeezed against the top.
    @Test func anOpenRowHasTheSameRoomAboveAndBelow() throws {
        let row = DisclosureRow(
            id: "a", label: { Color.red.frame(width: 60, height: 16) }, detail: { Color.red.frame(height: 40) }
        )
        .environment(\.disclosureSelection, DisclosureSelection(openID: "a"))
        let image = try #require(ViewRenderer.image(of: row.padding(20), width: 320, isDark: false))
        // Right of the label the background's edges are straight.
        func rows(x: CGFloat, above alpha: CGFloat) -> [CGFloat] {
            stride(from: 0, to: image.size.height, by: 0.5).filter {
                (image.color(x: x, y: $0)?.alphaComponent ?? 0) > alpha
            }
        }
        let background = rows(x: 200, above: 0.01)
        let content = rows(x: 30, above: 0.9)
        let above = try #require(content.first) - (try #require(background.first))
        let below = try #require(background.last) - (try #require(content.last))
        #expect(abs(below - OpenRow.inset) <= 0.5, "\(below)")
        // The line is a little higher than what stands in it.
        #expect(abs(above - below) <= 1, "\(above) \(below)")
    }

    @Test func openingIsInstantWithReduceMotion() {
        #expect(DisclosureMotion.animation(reduceMotion: true) == nil)
        #expect(DisclosureMotion.animation(reduceMotion: false) == .easeInOut(duration: 0.25))
    }

    /// A row such as "3 more sensors" has nothing at its right edge, and VoiceOver none to read.
    @Test func aRowWithoutAValueSaysNone() async throws {
        let row = DisclosureRow(id: "more", label: { Text(verbatim: "3 more") }, detail: { Text(verbatim: "All") })
            .environment(\.disclosureSelection, DisclosureSelection())
        let view = HostedView(row)
        try await view.resizeToFit()
        let elements = try await view.elements()
        #expect(elements.map(\.spoken) == ["3 more, Collapsed"])
        #expect(elements.allSatisfy { $0.frame.height > 10 }, "\(elements.map(\.frame))")
    }
}
