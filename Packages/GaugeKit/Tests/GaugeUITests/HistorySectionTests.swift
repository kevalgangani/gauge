import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct HistorySectionTests {
    private func source(
        _ result: HistoryLoadResult? = nil, selection: HistoryRangeSelection = HistoryRangeSelection(),
        openWindow: @escaping @MainActor () -> Void = {}
    ) -> DropdownHistorySource {
        DropdownHistorySource(
            feature: "cpu", charts: HistoryPreviewData.charts, selection: selection,
            load: { _, range in result ?? .points(HistoryPreviewData.points(range, now: .now)) },
            openWindow: openWindow, openSettings: {})
    }

    private func section(chartID: String? = "cpu", values: [Double] = [0.1, 0.24]) -> HistorySection {
        HistorySection(
            title: "Usage history", chartID: chartID,
            live: .lines(
                [ChartSeries(id: "user", color: .blue, label: "User", values: values)], range: 0...1, stacked: true),
            legend: [LegendItem(color: .blue, label: "User", value: "24%")], label: "CPU history",
            format: HistoryChart.percentText, isAvailable: true)
    }

    private func spoken(_ view: some View) async throws -> [String] {
        try await AccessibilityTree(view).elements().map(\.spoken)
    }

    // MARK: The menu

    @Test func theMenuListsEveryRangeWhileHistoryIsRecorded() {
        #expect(section().ranges(in: source()) == GraphRange.allCases)
    }

    @Test func withoutHistoryThereAreOnlyTenMinutes() {
        #expect(section().ranges(in: nil) == [.live])
        // A graph nothing is recorded for, and one the module doesn't list.
        #expect(section(chartID: nil).ranges(in: source()) == [.live])
        #expect(section(chartID: "gone").ranges(in: source()) == [.live])
    }

    @Test func aStoredRangeIsShownAsLiveOnceHistoryIsOff() {
        let selection = HistoryRangeSelection()
        selection.setRange(.week, of: "cpu")
        #expect(section().range(in: source(selection: selection)) == .week)
        #expect(section().range(in: nil) == .live)
        #expect(section(chartID: "gone").range(in: source(selection: selection)) == .live)
    }

    // MARK: The graph

    @Test func liveIsTheDefault() async throws {
        let texts = try await spoken(section().environment(\.historySource, source()))
        #expect(texts.contains("CPU history, User: 24%"))
        #expect(texts.contains("Time range, Last 10 min"))
        #expect(texts.contains("User, 24%"))
    }

    @Test func aStoredRangeReplacesTheGraphAndItsLegend() async throws {
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "cpu")
        let texts = try await spoken(section().environment(\.historySource, source(selection: selection)))
        #expect(texts.contains { $0.hasPrefix("CPU history, last 24 hours, Total: average") })
        #expect(texts.contains("Time range, Last 24 hours"))
        #expect(texts.contains { $0.hasPrefix("Total, ") })
        #expect(!texts.contains("User, 24%"))
    }

    @Test func aStoredRangeWithoutDataSaysWhy() async throws {
        let selection = HistoryRangeSelection()
        selection.setRange(.month, of: "cpu")
        let empty = section().environment(\.historySource, source(.points([:]), selection: selection))
        #expect(try await spoken(empty).contains("No History Yet"))
        let broken = section().environment(\.historySource, source(.unavailable, selection: selection))
        #expect(try await spoken(broken).contains("History Isn't Available"))
    }

    /// The modules keep 600 samples; the graph shows ten minutes of them.
    @Test func theLiveGraphShowsTenMinutes() {
        let samples = (0..<600).map(Double.init)
        #expect(HistorySection.recent(samples, count: 300) == samples.suffix(300).map { $0 })
        // Until there are ten minutes, the time before the first sample stays empty.
        let short = HistorySection.recent([1, 2], count: 4)
        #expect(short.count == 4)
        #expect(short[0].isNaN && short[1].isNaN && short[2...] == [1, 2])
    }

    // MARK: Colours

    @Test func aStoredLineTakesTheUsersColour() throws {
        let line = HistoryLine(seriesKey: "a", label: "A", color: .blue, wellID: "user")
        let plain = HistoryLine(seriesKey: "b", label: "B", color: .green)
        let palette = DropdownPalette(overrides: ["user": RGBAColor(red: 1, green: 0, blue: 0, alpha: 1)])
        for layout in [HistoryChartSpec.Layout.lines([line, plain]), .mirrored(up: line, down: plain)] {
            let spec = HistoryChartSpec(id: "x", title: "X", layout: layout, scale: .fixed(0...1), format: { "\($0)" })
            let colored = spec.colored(by: palette)
            #expect(colored.lines.map(\.color) == [try #require(palette.override("user")), .green])
            #expect(colored.seriesKeys == ["a", "b"])
        }
    }

    // MARK: The window

    @Test func theWindowShowsEveryChart() async throws {
        let texts = try await spoken(HistoryPreviewData.window(.day).frame(height: 700))
        #expect(texts.contains { $0.hasPrefix("CPU history, last 24 hours") })
        #expect(texts.contains { $0.hasPrefix("Network history, last 24 hours") })
    }

    @Test func aSingleLineHasItsFiguresUnderIt() throws {
        let buckets = [
            HistoryPoint(time: 0, min: 0.15, average: 0.2, max: 0.3, count: 3),
            HistoryPoint(time: 60, min: 0.3, average: 0.6, max: 1, count: 1),
        ]
        let figures = try #require(HistoryChartMath.figures(buckets))
        // Three readings of 0.2 and one of 0.6.
        #expect(abs(figures.average - 0.3) < 1e-9)
        #expect(figures.highest == 1)
        #expect(figures.lowest == 0.15)
        #expect(HistoryChartMath.figures([]) == nil)
    }

    /// Set GAUGE_RENDER_DIR to write history-live, history-day and history-menu-off, light and dark.
    @Test func rendersTheSection() async throws {
        guard let path = ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] else { return }
        for (name, preview) in HistorySectionPreviewData.pictures {
            for isDark in [false, true] {
                // In a window, because a recorded range is drawn once it has loaded.
                let data = try await AccessibilityTree(preview, isDark: isDark).picture()
                let file = "\(name)-\(isDark ? "dark" : "light").png"
                try data.write(to: URL(filePath: path, directoryHint: .isDirectory).appending(path: file))
            }
        }
    }
}
