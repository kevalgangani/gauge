import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins how a module chooses to draw the live graph of its ``HistorySection``.
@Suite @MainActor struct HistoryLiveGraphTests {
    /// Memory names the parts of its graph elsewhere, and has no legend here.
    @Test func aGraphWithoutALegendLeavesNoSpaceForOne() {
        func height(_ legend: [LegendItem]) -> CGFloat {
            let section = HistorySection(
                title: "Usage history",
                graph: .parts(
                    [ChartSeries(id: "app", color: .blue, label: "App", values: [0.2, 0.4])], legend: legend,
                    range: 0...1, stacked: true, format: HistoryChart.percentText, recordedAs: nil),
                label: "Memory history", isAvailable: true)
            return NSHostingView(rootView: section.frame(width: 292)).fittingSize.height
        }
        let item = LegendItem(color: .blue, label: "App", value: "40%")
        let line = NSHostingView(rootView: LegendRow(items: [item])).fittingSize.height
        // The line itself, and the 7 points a section leaves between its parts.
        #expect(height([item]) - height([]) == line + 7)
    }

    /// CPU's Load average: three lines that cross, of which none is part of another.
    @Test func linesCanBeDrawnWithoutTheirAreas() throws {
        func bluePointsBelowTheLine(isFilled: Bool) throws -> Int {
            let section = HistorySection(
                title: "Load average",
                graph: .parts(
                    [ChartSeries(id: "one", color: .blue, label: "1 min", values: Array(repeating: 0.8, count: 600))],
                    legend: [], range: 0...1, stacked: false, isFilled: isFilled, format: HistoryChart.percentText,
                    recordedAs: nil),
                label: "Load average", isAvailable: true)
            let image = try #require(ViewRenderer.image(of: section.background(.white), width: 292, isDark: false))
            // A quarter of the graph's height above its lower edge, which is the end of the section.
            return stride(from: 40, to: 250, by: 10).count { x in
                (20...45).contains { up in
                    let color = image.color(x: Double(x), y: Double(image.size.height) - Double(up))
                    return color.map { $0.blueComponent - $0.redComponent > 0.15 } ?? false
                }
            }
        }
        #expect(try bluePointsBelowTheLine(isFilled: true) == 21)
        #expect(try bluePointsBelowTheLine(isFilled: false) == 0)
    }
}
