import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct OverviewSectionTests {
    private let rows = [
        OverviewRow(id: "load", symbolName: "waveform.path.ecg", value: "2.07", label: "Load average"),
        OverviewRow(id: "uptime", symbolName: "clock", value: "4 days, 18 hr", label: "Uptime"),
        OverviewRow(id: "chip", symbolName: "cpu", value: nil, label: "14 cores"),
        OverviewRow(id: "extra", symbolName: "bolt", value: "1", label: "Extra"),
    ]

    @Test func threeRowsBecomeTwoInASummary() {
        typealias Section = OverviewSection<EmptyView>
        #expect(Section.displayed(rows, isSummary: false).map(\.id) == ["load", "uptime", "chip"])
        #expect(Section.displayed(rows, isSummary: true).map(\.id) == ["load", "uptime"])
        #expect(Section.displayed([], isSummary: true).isEmpty)
    }

    @Test func aRowWithoutAValueReadsNoData() {
        #expect(rows[2].spokenValue == "No data")
        #expect(rows[0].spokenValue == "2.07")
    }

    /// The dropdown must not jump when the first reading arrives.
    @Test(arguments: [false, true])
    func aRowThatIsStillLoadingIsAsHighAsOneWithAValue(isSummary: Bool) {
        func height(_ value: String?) -> CGFloat {
            let rows = (1...2).map { OverviewRow(id: "\($0)", symbolName: "clock", value: value, label: "Uptime") }
            let view = OverviewSection(rows: rows) { EmptyView() }.environment(\.isDropdownSummary, isSummary)
            return NSHostingView(rootView: view.frame(width: 292)).fittingSize.height
        }
        #expect(height("") == height("4 days"))
        #expect(height(nil) == height("4 days"))
    }

    // MARK: What stands before the rows

    /// Where a red box that wants to be `width` wide is drawn beside a row, and where the row's symbol is.
    private func places(
        width: CGFloat, alignment: HorizontalAlignment, isSummary: Bool = false
    ) throws -> (box: ClosedRange<Double>?, rows: Double) {
        let reading = OverviewRow(
            id: "a", symbolName: "square.fill", value: "A long value, longer than its place", label: "A")
        let view = OverviewSection(rows: [reading], leadingAlignment: alignment) {
            // Text gives way, unlike a box with a fixed width.
            Color.red.frame(minWidth: 10, idealWidth: width, maxWidth: width, minHeight: 20, maxHeight: 20)
        }
        .environment(\.isDropdownSummary, isSummary)
        let image = try #require(ViewRenderer.image(of: view.background(.white), width: 292, isDark: false))
        let middle = Double(image.size.height) / 2 - (isSummary ? 0 : 4.5)
        // At the height of the row, below the hairline that runs from edge to edge.
        func columns(where matches: (NSColor) -> Bool) -> [Double] {
            stride(from: 0, to: 292, by: 0.5).filter { x in
                (-5...5).contains { image.color(x: x, y: middle + Double($0)).map(matches) ?? false }
            }
        }
        let box = columns { $0.redComponent > 0.8 && $0.greenComponent < 0.4 }
        let row = columns { max($0.redComponent, $0.greenComponent, $0.blueComponent) < 0.7 }
        return (box.first.flatMap { first in box.last.map { first...$0 } }, try #require(row.first))
    }

    /// Network's speeds. A ring stands in the middle of its column, and the rows begin at one place.
    @Test func aViewOfTheModulesOwnKeepsItsSizeAndItsEdge() throws {
        let centred = try places(width: 92, alignment: .center)
        #expect(centred.box == 14...105.5)
        let leading = try places(width: 92, alignment: .leading)
        #expect(leading.box == 0...91.5)
        #expect(leading.rows == centred.rows)
        // One that needs more takes it from the rows.
        let wide = try places(width: 134, alignment: .leading)
        #expect(wide.box == 0...133.5)
        #expect(wide.rows == centred.rows + 14)
    }

    /// The names of the modules stand under each other in the Combined dropdown.
    @Test func inASummaryTheColumnIsAsWideAsARing() throws {
        let ring = try places(width: 50, alignment: .center, isSummary: true)
        let small = try places(width: 30, alignment: .center, isSummary: true)
        #expect(ring.box == 0...49.5 && small.box == 10...39.5)
        #expect(small.rows == ring.rows)
    }

    // MARK: Warnings

    /// Where the picture of `row`, alone in an overview, is red or, with `isText`, as dark as text.
    private func columns(
        of row: OverviewRow, isSummary: Bool, isText: Bool = false
    ) throws -> ClosedRange<Double>? {
        let view = OverviewSection(rows: [row]) { Color.clear.frame(width: 50, height: 50) }
            .environment(\.isDropdownSummary, isSummary)
        let image = try #require(ViewRenderer.image(of: view.background(.white), width: 292, isDark: false))
        let found = stride(from: 0, to: 292, by: 0.5).filter { x in
            stride(from: 0, to: image.size.height, by: 0.5).contains { y in
                guard let color = image.color(x: x, y: y) else { return false }
                return isText
                    ? max(color.redComponent, color.greenComponent, color.blueComponent) < 0.3
                    : color.redComponent > 0.8 && color.greenComponent < 0.4
            }
        }
        return found.first.flatMap { first in found.last.map { first...$0 } }
    }

    private func pressure(_ warning: Color?) -> OverviewRow {
        OverviewRow(id: "pressure", symbolName: "square.fill", value: "High", label: "Pressure", warning: warning)
    }

    /// A coloured word is hard to read, a yellow one on white hardly at all: the symbol has the colour.
    @Test func aWarningColoursTheSymbolAndNotTheWord() throws {
        #expect(try columns(of: pressure(nil), isSummary: false) == nil)
        let red = try #require(try columns(of: pressure(.red), isSummary: false))
        let word = try #require(try columns(of: pressure(.red), isSummary: false, isText: true))
        #expect(red.upperBound < word.lowerBound)
        #expect(try word == columns(of: pressure(nil), isSummary: false, isText: true))
        #expect(pressure(.red).spokenValue == "High")
    }

    /// A summary has no symbols, so a triangle stands before the word.
    @Test func inASummaryATriangleWarns() async throws {
        #expect(try columns(of: pressure(nil), isSummary: true) == nil)
        let red = try #require(try columns(of: pressure(.red), isSummary: true))
        #expect(red.upperBound - red.lowerBound < 16)
        let image = HostedView(
            OverviewSection(rows: [pressure(.red)]) { EmptyView() }.environment(\.isDropdownSummary, true))
        #expect(try await image.elements().map(\.spoken) == ["Pressure, High"])
        // Right before the word, which ends at the edge.
        let word = ("High" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
        #expect((2...8).contains(292 - word.width - red.upperBound))
    }

    @Test func theSectionKeepsItsSavedID() {
        #expect(DropdownSection.overview.id == "overview")
        #expect(DropdownSection.overview.isShownByDefault)
    }

    @Test func aLongValueDoesNotWidenTheDropdown() {
        let long = OverviewRow(
            id: "long", symbolName: "clock", value: String(repeating: "Very long ", count: 8), label: "Uptime")
        let view = DropdownContainer(maxHeight: 600) {
            DropdownHeader(title: "CPU")
        } content: {
            OverviewSection(rows: [long]) {
                RingView(parts: [], valueText: "24%", label: "CPU load")
            }
        }
        #expect(NSHostingView(rootView: view).fittingSize.width == 320)
    }

    /// The French for the fastest fan is longer than its 131 points beside the ring. It gets smaller to
    /// fit: cut off, the two names here would look the same, as they differ only at the end.
    @Test func aLongNameBesideTheRingGetsSmallerAndIsNotCut() throws {
        let pictures = try ["Ventilateur 2, le plus rapide", "Ventilateur 2, le plus rapidO"].map { name in
            let row = OverviewRow(
                id: "fan", symbolName: "fan", value: "2 000",
                label: LocalizedStringResource(String.LocalizationValue(name)))
            let view = OverviewSection(rows: [row]) { Color.clear.frame(width: 50, height: 50) }
            let image = try #require(ViewRenderer.image(of: view.background(.white), width: 292, isDark: false))
            return try #require(image.tiffRepresentation)
        }
        #expect(pictures[0] != pictures[1])
    }

    /// A name made smaller keeps its line's height, or its row would stand off from the others.
    @Test func aNameMadeSmallerKeepsItsRowsHeight() throws {
        let heights = ["Fan", "Ventilateur 2, le plus rapide"].map { name in
            let row = OverviewRow(
                id: "fan", symbolName: "fan", value: "2 000",
                label: LocalizedStringResource(String.LocalizationValue(name)))
            let view = OverviewSection(rows: [row, pressure(nil)]) { Color.clear.frame(width: 50, height: 50) }
            return NSHostingView(rootView: view.frame(width: 292)).fittingSize.height
        }
        #expect(heights[0] == heights[1])
    }

    /// Set GAUGE_RENDER_DIR to write overview-{light,dark}.png and overview-summary-{light,dark}.png.
    @Test func rendersTheOverview() throws {
        let width = DropdownContainer<EmptyView, EmptyView>.width
        let image = try #require(ViewRenderer.image(of: OverviewPreviewData.dropdown, width: width, isDark: false))
        #expect(image.size.width == 320)
        try ViewRenderer.write(OverviewPreviewData.dropdown, named: "overview", width: width)
        try ViewRenderer.write(OverviewPreviewData.summaries, named: "overview-summary", width: width)
    }
}
