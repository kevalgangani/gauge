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

    /// How many points of the picture are of the warning's red.
    private func redPoints(_ row: OverviewRow, isSummary: Bool) throws -> Int {
        let view = OverviewSection(rows: [row]) { Color.clear.frame(width: 50, height: 50) }
            .environment(\.isDropdownSummary, isSummary)
        let image = try #require(ViewRenderer.image(of: view.background(.white), width: 292, isDark: false))
        return stride(from: 0, to: 292, by: 0.5).reduce(0) { count, x in
            count
                + stride(from: 0, to: image.size.height, by: 0.5).count { y in
                    image.color(x: x, y: y).map { $0.redComponent > 0.8 && $0.greenComponent < 0.4 } ?? false
                }
        }
    }

    /// Memory pressure that is high. VoiceOver hears the word, so the colour only adds to it.
    @Test func aWarningColoursTheValueAndItsSymbol() throws {
        func row(_ warning: Color?) -> OverviewRow {
            OverviewRow(id: "pressure", symbolName: "square.fill", value: "High", label: "Pressure", warning: warning)
        }
        #expect(try redPoints(row(nil), isSummary: false) == 0)
        #expect(try redPoints(row(nil), isSummary: true) == 0)
        let overview = try redPoints(row(.red), isSummary: false)
        let summary = try redPoints(row(.red), isSummary: true)
        #expect(summary > 0)
        // The overview has the symbol too, a square of about 14 points, drawn at two pixels a point.
        #expect(overview > summary + 400)
        #expect(row(.red).spokenValue == "High")
    }

    @Test func theSectionKeepsItsSavedID() {
        #expect(DropdownSection.overview.id == "overview")
        #expect(DropdownSection.overview.isShownByDefault)
    }

    @Test func aLongValueDoesNotWidenTheDropdown() {
        let long = OverviewRow(
            id: "long", symbolName: "clock", value: String(repeating: "Very long ", count: 8), label: "Uptime")
        let view = DropdownContainer(maxHeight: 600) {
            DropdownHeader(title: "CPU", context: nil, value: nil, unit: nil)
        } content: {
            OverviewSection(rows: [long]) {
                RingView(parts: [], valueText: "24%", label: "CPU load")
            }
        }
        #expect(NSHostingView(rootView: view).fittingSize.width == 320)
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
