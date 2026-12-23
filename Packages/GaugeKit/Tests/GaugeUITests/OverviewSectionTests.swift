import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct RingViewTests {
    private func ends(_ fractions: [Double], gap: Double = 0) -> [Double] {
        RingView.arcs(fractions.map { RingPart(fraction: $0, color: .blue) }, gap: gap).map(\.end)
    }

    @Test func partsFollowEachOther() throws {
        let arcs = RingView.arcs(
            [RingPart(fraction: 0.08, color: .red), RingPart(fraction: 0.16, color: .blue)], gap: 0)
        #expect(arcs.map(\.start) == [0, 0.08])
        #expect(abs(try #require(arcs.last).end - 0.24) < 1e-9)
        #expect(arcs.map(\.color) == [.red, .blue])
    }

    @Test func partsAreClampedAndNeverPassAFullRing() {
        #expect(ends([1.7]) == [1])
        #expect(ends([0.6, 0.7]) == [0.6, 1])
        // Nothing is left for the third part.
        #expect(ends([0.6, 0.7, 0.2]) == [0.6, 1])
    }

    @Test func partsWithoutAShareAreLeftOut() {
        #expect(ends([-0.3, .nan, 0, 0.5]) == [0.5])
        #expect(ends([]).isEmpty)
    }

    @Test func aGapFollowsAPartOnlyWhenAnotherComesAfterIt() throws {
        // The last part ends where its value does, so the ring reads right.
        #expect(ends([0.25, 0.25], gap: 0.05) == [0.2, 0.5])
        // An empty part isn't something to keep a distance from.
        #expect(ends([0.25, 0], gap: 0.05) == [0.25])
        // A full ring comes round to its first part.
        #expect(ends([0.5, 0.5], gap: 0.05) == [0.45, 0.95])
        #expect(ends([1], gap: 0.05) == [1])
    }

    @Test func aPartSmallerThanTheGapStillShows() {
        #expect(ends([0.02, 0.5], gap: 0.05).first == 0.01)
    }

    @Test func voiceOverReadsTheValueText() {
        #expect(RingView.spokenValue("24%", isAvailable: true) == "24%")
        #expect(RingView.spokenValue(nil, isAvailable: true) == "No data")
        #expect(RingView.spokenValue("24%", isAvailable: false) == "No data")
    }

    @Test func theRingIsSmallerInASummary() {
        let ring = RingView(parts: [RingPart(fraction: 0.24, color: .blue)], valueText: "24%", label: "CPU load")
        #expect(NSHostingView(rootView: ring).fittingSize == CGSize(width: 92, height: 92))
        let small = ring.environment(\.isDropdownSummary, true)
        #expect(NSHostingView(rootView: small).fittingSize == CGSize(width: 50, height: 50))
    }

    /// The colour drawn at a point of a 92 pt ring filled clockwise from the top to 40%.
    private func color(
        atX x: Double, _ y: Double, isDark: Bool = false, contrast: ColorSchemeContrast = .standard
    ) throws -> NSColor {
        let ring = RingView(parts: [RingPart(fraction: 0.4, color: .blue)], valueText: "", label: "CPU load")
            // The only way to set it: the public value is read-only and follows the Mac's setting.
            .environment(\._colorSchemeContrast, contrast)
        let image = try #require(ViewRenderer.image(of: ring, width: 92, height: 92, isDark: isDark))
        let scale = Double(image.pixelsWide) / 92
        return try #require(image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB))
    }

    @Test(arguments: [false, true])
    func theArcIsDrawnClockwiseFromTheTop(isDark: Bool) throws {
        let part = try color(atX: 87, 46, isDark: isDark)
        #expect(part.blueComponent > part.redComponent + 0.3 && part.alphaComponent > 0.9)
        let track = try color(atX: 4.5, 46, isDark: isDark)
        #expect(track.alphaComponent > 0.02 && abs(track.blueComponent - track.redComponent) < 0.1)
        #expect(try color(atX: 46, 46, isDark: isDark).alphaComponent == 0)
    }

    @Test func increaseContrastMakesTheTrackEasierToSee() throws {
        let normal = try color(atX: 4.5, 46).alphaComponent
        #expect(try color(atX: 4.5, 46, contrast: .increased).alphaComponent > normal * 1.5)
    }
}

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
