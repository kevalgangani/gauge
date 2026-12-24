import AppKit
import GaugeCore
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
                    range: 0...1, stacked: true, format: { Formatters.percent($0) }, recordedAs: nil),
                label: "Memory history", loadState: .ready)
            return NSHostingView(rootView: section.frame(width: 292)).fittingSize.height
        }
        let item = LegendItem(color: .blue, label: "App", value: "40%")
        let line = NSHostingView(rootView: LegendRow(items: [item])).fittingSize.height
        // The line itself, and the 7 points a section leaves between its parts.
        #expect(height([item]) - height([]) == line + 7)
    }

    // MARK: Lines without areas

    /// How many of 20 places a little below the line are of its colour, in the live graph or a recorded
    /// range of a chart whose values are all 0.8.
    private func filledPlaces(isFilled: Bool, stacked: Bool = false, range: GraphRange) throws -> Int {
        let line = HistoryLine(seriesKey: "load", label: "1 min", color: .blue)
        let chart = HistoryChartSpec(
            id: "load", title: "Load average", layout: .lines([line]), scale: .fixed(0...1), isFilled: isFilled,
            format: { Formatters.percent($0) })
        guard let stored = range.stored else {
            let section = HistorySection(
                title: "Load average",
                graph: .parts(
                    [ChartSeries(id: "one", color: .blue, label: "1 min", values: Array(repeating: 0.8, count: 600))],
                    legend: [], range: 0...1, stacked: stacked, format: { Formatters.percent($0) }, recordedAs: chart),
                label: "Load average", loadState: .ready)
            // The graph is the last 60 points of the section.
            return try bluePlaces(section, below: 26, upFrom: 40)
        }
        let now = Date.now
        let points = (0..<Int(stored.retention / stored.resolution)).map {
            HistoryPoint(
                time: stored.bucketStart(Int64(now.timeIntervalSince1970)) - Int64($0) * stored.resolution, min: 0.2,
                average: 0.8, max: 0.9, count: 1)
        }
        let model = HistoryChartModel(spec: chart, range: stored, points: ["load": points.reversed()])
        return try bluePlaces(
            HistoryChartView(model: model, now: now, showsTitle: false, isCompact: true), below: 30, upFrom: nil)
    }

    /// Counts the places in a row of the picture, `below` points from its top or, with `upFrom`, so far
    /// from its lower edge.
    private func bluePlaces(_ view: some View, below: Double, upFrom: Double?) throws -> Int {
        let image = try #require(ViewRenderer.image(of: view.background(.white), width: 292, isDark: false))
        let row = upFrom.map { Double(image.size.height) - $0 } ?? below
        return stride(from: 41, to: 241, by: 10).count { x in
            // Three rows, so none is taken for one of the grid's dashes.
            [-3, 0, 3].allSatisfy { step in
                image.color(x: Double(x), y: row + Double(step)).map { $0.blueComponent - $0.redComponent > 0.1 }
                    ?? false
            }
        }
    }

    /// CPU's Load average: three lines that cross, of which none is part of another. They stay lines when
    /// a longer range is picked.
    @Test(arguments: [GraphRange.live, .hour, .day, .month])
    func aChartOfLinesHasNoAreasInAnyRange(range: GraphRange) throws {
        #expect(try filledPlaces(isFilled: true, range: range) == 20)
        #expect(try filledPlaces(isFilled: false, range: range) == 0)
    }

    /// Parts that lie on top of each other can't be told from lines without their areas.
    @Test func whatIsStackedIsFilled() throws {
        #expect(try filledPlaces(isFilled: false, stacked: true, range: .live) == 20)
    }

    @Test func theUsersColoursKeepTheChoice() {
        let chart = HistoryChartSpec(
            id: "load", title: "Load average", layout: .lines([]), scale: .fixed(0...1), isFilled: false,
            format: { Formatters.percent($0) })
        #expect(!chart.colored(by: DropdownPalette()).isFilled)
    }
}
