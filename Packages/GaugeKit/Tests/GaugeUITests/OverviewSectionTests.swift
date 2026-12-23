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
