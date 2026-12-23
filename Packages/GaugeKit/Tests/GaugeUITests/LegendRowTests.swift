import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins that a legend shows every value whole, on more lines when one is too short.
@Suite @MainActor struct LegendRowTests {
    private func height(_ count: Int, label: LocalizedStringResource = "Sensor", width: CGFloat = 292) -> CGFloat {
        let items = (0..<count).map { _ in LegendItem(color: .blue, label: label, value: "59 °C") }
        let host = NSHostingController(rootView: LegendRow(items: items))
        return host.sizeThatFits(in: CGSize(width: width, height: 1_000)).height
    }

    @Test func aLegendThatFitsTakesOneLine() {
        #expect(height(1) == height(2))
    }

    /// Sensors has four temperatures, which don't fit beside each other in a dropdown.
    @Test func moreValuesThanFitGoOnAnotherLine() {
        #expect(height(4) > height(2) * 1.9)
        #expect(height(4) < height(2) * 3)
    }

    /// One too long for a whole line is cut, not drawn past the edge.
    @Test func aValueWiderThanTheLineStaysOnIt() throws {
        let label: LocalizedStringResource = "A sensor with a name much longer than a dropdown is wide, by a lot"
        #expect(height(1, label: label) == height(1))
        let legend = LegendRow(items: [LegendItem(color: .blue, label: label, value: "59 °C")])
            .frame(width: 292, alignment: .leading)
            .frame(width: 400, alignment: .leading)
        let image = try #require(ViewRenderer.image(of: legend, width: 400, isDark: false))
        #expect(image.drawnColumns(in: 0...291) != nil)
        #expect(image.drawnColumns(in: 294...399) == nil)
    }

    /// The figures of the history window stand beside a legend, which leaves them their room.
    @Test func theLegendTakesTheWidthItIsGiven() {
        let host = NSHostingController(
            rootView: LegendRow(items: [LegendItem(color: .blue, label: "Total", value: "36%")]))
        #expect(host.sizeThatFits(in: CGSize(width: 292, height: 1_000)).width == 292)
    }

    /// "—" would read "em dash".
    @Test func aMissingValueReadsNoData() async throws {
        let tree = HostedView(
            LegendRow(items: [
                LegendItem(color: .blue, label: "User", value: "—"),
                LegendItem(color: .red, label: "System", value: "12%"),
            ]))
        #expect(try await tree.elements().map(\.spoken) == ["User, No data", "System, 12%"])
    }
}
