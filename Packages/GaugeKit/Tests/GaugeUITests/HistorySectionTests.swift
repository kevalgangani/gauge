import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite @MainActor struct HistorySectionTests {
    func source(
        _ result: HistoryLoadResult? = nil, selection: HistoryRangeSelection = HistoryRangeSelection(),
        log: LoadLog? = nil, openWindow: @escaping @MainActor () -> Void = {}
    ) -> DropdownHistorySource {
        DropdownHistorySource(
            feature: "cpu", charts: HistoryPreviewData.charts, selection: selection,
            load: { _, range in
                // Only then: another turn of the main actor can take long while other tests run.
                if let log { await log.add(range) }
                return result ?? .points(HistoryPreviewData.points(range, now: .now))
            },
            openWindow: openWindow, openSettings: {})
    }

    /// CPU's graph: its parts live, recorded only as a total.
    func section(
        chartID: String? = "cpu", values: [Double] = [0.1, 0.24], opensAt: GraphRange = .live
    ) -> HistorySection {
        let chart = HistoryPreviewData.charts[0]
        let recorded = chartID.map {
            HistoryChartSpec(id: $0, title: chart.title, layout: chart.layout, scale: chart.scale, format: chart.format)
        }
        return HistorySection(
            title: "Usage history",
            graph: .parts(
                [ChartSeries(id: "user", color: .blue, label: "User", values: values)],
                legend: [LegendItem(color: .blue, label: "User", value: "24%")], range: 0...1, stacked: true,
                format: { Formatters.percent($0) }, recordedAs: recorded),
            label: "CPU history", loadState: .ready, opensAt: opensAt)
    }

    /// Network's graph, which records the lines it draws.
    private func traffic(_ range: GraphRange, chart: HistoryChartSpec = HistoryPreviewData.charts[1]) -> some View {
        let selection = HistoryRangeSelection()
        selection.setRange(range, of: chart.id)
        return HistorySection(
            title: "Traffic",
            // In the other order than the chart's, which must not matter.
            graph: .recorded(
                chart,
                [
                    LiveLine(seriesKey: "network.upload", samples: Array(repeating: 5e5, count: 300), text: "0.5 MB/s"),
                    LiveLine(seriesKey: "network.download", samples: Array(repeating: 2e6, count: 300), text: "2 MB/s"),
                ]),
            label: "Network history", loadState: .ready
        )
        .environment(\.historySource, source(selection: selection))
    }

    /// Whether `condition` becomes true within a minute: on a busy Mac a graph can take many seconds.
    func eventually(_ condition: () async throws -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(60)
        while try await !condition() {
            guard ContinuousClock.now < deadline else { return false }
        }
        return true
    }

    private func spoken(_ view: some View) async throws -> [String] {
        try await HostedView(view).elements().map(\.spoken)
    }

    /// For a graph whose one value stands beside it already.
    @Test func aRecordedGraphCanBeWithoutItsLegend() async throws {
        func view(showsLegend: Bool) -> HistorySection {
            let live = [LiveLine(seriesKey: "network.download", samples: [2e6], text: "2 MB/s")]
            return HistorySection(
                title: "Traffic", graph: .recorded(HistoryPreviewData.charts[1], live, showsLegend: showsLegend),
                label: "Network history", loadState: .ready)
        }
        #expect(try await spoken(view(showsLegend: true)).contains("Download, 2 MB/s"))
        #expect(try await spoken(view(showsLegend: false)).last?.hasPrefix("Network history") == true)
    }

    // MARK: The menu

    /// Its chevron ends where the values of the sections below do.
    @Test func theMenuEndsAtTheSectionsEdge() async throws {
        let tree = HostedView(section(), width: 292)
        let title = try #require(try await tree.elements().first { $0.label == "Time range" }).frame
        let image = try #require(try await tree.picture())
        let top = Int(tree.window.frame.maxY - title.maxY)
        let drawn = try #require(
            image.drawnColumns(in: 200...291, rows: top..<top + Int(title.height), above: 0.3))
        #expect((290...291).contains(drawn.upperBound), "\(drawn)")
    }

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

    /// What the menu's picker does: the graph draws the range, and loads each one it changes to.
    @Test func pickingARangeDrawsAndLoadsIt() async throws {
        let log = LoadLog()
        let source = source(log: log)
        let tree = HostedView(section().environment(\.historySource, source))
        func draws(_ text: String) async throws -> Bool {
            try await eventually { try await tree.elements().contains { $0.spoken.hasPrefix(text) } }
        }
        #expect(try await draws("CPU history, User: 24%"))
        section().pick(.day, in: source)
        #expect(try await draws("CPU history, last 24 hours, Total"))
        section().pick(.week, in: source)
        #expect(try await draws("CPU history, last 7 days, Total"))
        #expect(log.ranges == [.day, .week])
        section().pick(.live, in: source)
        #expect(try await draws("CPU history, User: 24%"))
    }

    /// The window opens on the range the graph shows. Live isn't one of its ranges.
    @Test func theWindowCarriesOnFromTheGraph() {
        let selection = HistoryRangeSelection()
        var opened = 0
        let source = source(selection: selection) { opened += 1 }
        selection.windowRange = .month
        section().openWindow(from: source)
        #expect(selection.windowRange == .month && opened == 1)
        section().pick(.week, in: source)
        section().openWindow(from: source)
        #expect(selection.windowRange == .week && opened == 2)
    }

    /// When a dropdown closes, its history goes and its views stay: nothing may read on.
    @Test func aGraphStopsReadingWhenItsHistoryGoes() async throws {
        let log = LoadLog()
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "cpu")
        let model = SourceModel()
        model.source = DropdownHistorySource(
            feature: "cpu", charts: HistoryPreviewData.charts, selection: selection,
            load: { _, range in
                await log.add(range)
                // A read that lasts until it is cancelled, as the wait for the next one does.
                do { try await Task.sleep(for: .seconds(60)) } catch { await log.stop() }
                return .off
            }, openWindow: {}, openSettings: {})
        let tree = HostedView(SourceView(model: model, content: section()))
        #expect(
            try await eventually {
                _ = try await tree.elements()
                return log.ranges == [.day]
            })
        #expect(!log.hasStopped)
        model.source = nil
        #expect(
            try await eventually {
                _ = try await tree.elements()
                return log.hasStopped
            })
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

    // MARK: The same lines in every range

    /// The rows of the graph with something blue and with something red, from the top.
    private func coloredRows(_ view: some View) async throws -> (blue: [Int], red: [Int]) {
        let tree = HostedView(view)
        let image = try #require(try await tree.picture())
        let elements = try await tree.elements()
        let height = tree.window.frame.height
        let title = try #require(elements.first { $0.label == "Traffic" }).frame
        let legend = try #require(elements.first { $0.spoken.hasPrefix("Download, ") }).frame
        var rows: (blue: [Int], red: [Int]) = ([], [])
        for row in Int(height - title.minY)..<Int(height - legend.maxY) {
            let colors = stride(from: 10, to: 310, by: 7).compactMap { image.color(x: $0, y: CGFloat(row)) }
            if colors.contains(where: { $0.blueComponent > $0.redComponent + 0.1 }) { rows.blue.append(row) }
            if colors.contains(where: { $0.redComponent > $0.blueComponent + 0.1 }) { rows.red.append(row) }
        }
        return rows
    }

    /// Download in blue above the line and upload in red below it, as the modules and boards have it.
    @Test(arguments: [GraphRange.live, .hour, .day, .month])
    func aLineKeepsItsSideAndColour(range: GraphRange) async throws {
        let rows = try await coloredRows(traffic(range).background(.white))
        // The two may share the row of the line between them.
        #expect(try #require(rows.blue.last) <= #require(rows.red.first) + 1)
        #expect(rows.blue.count > 2 && rows.red.count > 2)
    }

    @Test(arguments: [GraphRange.live, .hour, .day, .month])
    func aLineKeepsItsNameAndPlaceInTheLegend(range: GraphRange) async throws {
        let texts = try await spoken(traffic(range))
        let legend = texts.filter { $0.hasPrefix("Download, ") || $0.hasPrefix("Upload, ") }
        #expect(legend.map { $0.prefix { $0 != "," } } == ["Download", "Upload"])
    }

    /// The live graph has no lines of its own to describe: all but the samples comes from the chart.
    @Test func theLiveLinesAreTheChartsLines() throws {
        let chart = HistoryPreviewData.charts[1]
        let palette = DropdownPalette(overrides: ["download": RGBAColor(red: 0, green: 1, blue: 0, alpha: 1)])
        let series = HistorySection.series(
            of: chart, with: [LiveLine(seriesKey: "network.upload", samples: [1], text: "1")], palette: palette,
            count: 1)
        let lines = chart.colored(by: palette).lines
        #expect(series.map(\.id) == lines.map(\.seriesKey))
        #expect(series.map(\.color) == lines.map(\.color))
        #expect(series.map { $0.label.map { String(localized: $0) } } == lines.map { String(localized: $0.label) })
        #expect(series[1].values == [1])
        // Nothing sampled yet: the line keeps its place.
        #expect(series[0].values.filter { !$0.isNaN }.isEmpty)
    }

    /// The scale follows the chart's rule live too: never below its floor.
    @Test func theLiveScaleIsTheCharts() {
        let math = { HistoryChartMath.domain($0, isMirrored: $1, values: $2) }
        #expect(math(.peak(floor: 10), true, [3, 4]) == -10...10)
        #expect(math(.peak(floor: 10), false, [3, 25, .nan]) == 0...25)
        #expect(math(.fixed(0...1), false, [3]) == 0...1)
        #expect(math(.signedPeak(floor: 1), false, [-5, 2]) == -5...5)
    }

    /// The same samples under another rule look different: the live graph asks the chart, not itself.
    @Test func theLiveGraphIsDrawnToTheChartsScale() async throws {
        func picture(_ scale: HistoryScale) async throws -> Data? {
            let chart = HistoryPreviewData.charts[1]
            let line = HistoryLine(seriesKey: "a", label: "A", color: .blue)
            let spec = HistoryChartSpec(
                id: chart.id, title: chart.title, layout: .lines([line]), scale: scale, format: chart.format)
            let live = LiveLine(seriesKey: "a", samples: Array(repeating: 5, count: 300), text: "5")
            return try await HostedView(
                HistorySection(
                    title: "Graph", graph: .recorded(spec, [live]), label: "Graph", loadState: .ready
                ).background(.white)
            ).picture()?.tiffRepresentation
        }
        let low = try #require(try await picture(.fixed(0...100)))
        #expect(try await picture(.fixed(0...100)) == low)
        #expect(try await picture(.fixed(0...10)) != low)
        #expect(try await picture(.peak(floor: 1)) != low)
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
}

extension HistorySectionTests {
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
        guard ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] != nil else { return }
        for (name, preview) in HistorySectionPreviewData.pictures {
            for isDark in [false, true] {
                // In a window, because a recorded range is drawn once it has loaded.
                let picture = try await HostedView(preview, isDark: isDark).picture()
                try ViewRenderer.save(picture, named: name, isDark: isDark)
            }
        }
    }
}

/// The ranges a graph loaded, and whether a load was cancelled.
@MainActor final class LoadLog {
    private(set) var ranges: [HistoryRange] = []
    private(set) var hasStopped = false
    func add(_ range: HistoryRange) { ranges.append(range) }
    func stop() { hasStopped = true }
}

@MainActor @Observable private final class SourceModel {
    var source: DropdownHistorySource?
}

private struct SourceView<Content: View>: View {
    let model: SourceModel
    let content: Content
    var body: some View { content.environment(\.historySource, model.source) }
}
