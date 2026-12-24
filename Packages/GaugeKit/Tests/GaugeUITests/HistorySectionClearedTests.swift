import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// A history the person deleted, with Clear History or by turning history off, is never drawn again.
extension HistorySectionTests {
    /// A source whose loads never return: all a graph can draw with it is what is remembered.
    private func unanswered(_ selection: HistoryRangeSelection) -> DropdownHistorySource {
        DropdownHistorySource(
            feature: "cpu", charts: HistoryPreviewData.charts, selection: selection,
            load: { _, _ in
                try? await Task.sleep(for: .seconds(600))
                return .unavailable
            },
            openWindow: {}, openSettings: {})
    }

    private func drawsDay(_ tree: HostedView) async throws -> Bool {
        try await tree.elements().contains { $0.spoken.hasPrefix("CPU history, last 24 hours, Total") }
    }

    @Test func aGraphBuiltAfterTheClearingDrawsNothingOfIt() async throws {
        let selection = HistoryRangeSelection()
        // What a graph that drew a day of it leaves behind.
        selection.recordedCharts = ["cpu"]
        selection.lastLoads["cpu"] = HistoryFeed.Loaded(
            result: .points(HistoryPreviewData.points(.day, now: .now)),
            key: HistoryRefreshKey(range: .day, charts: [HistoryPreviewData.charts[0]]), now: .now)
        let before = HostedView(section(opensAt: .day).environment(\.historySource, unanswered(selection)))
        #expect(try await drawsDay(before))
        selection.forgetRecorded()
        #expect(selection.lastLoads.isEmpty)
        #expect(section(opensAt: .day).range(in: unanswered(selection)) == .live)
        let again = HostedView(section(opensAt: .day).environment(\.historySource, unanswered(selection)))
        #expect(try await !drawsDay(again))
        // Nor in a range the person picks.
        section(opensAt: .day).pick(.day, in: unanswered(selection))
        #expect(try await !drawsDay(again))
    }

    /// A closed dropdown keeps what it drew for a while, a graph's last load too.
    @Test func aGraphThatIsKeptDrawsNothingOfIt() async throws {
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "cpu")
        // Answers until the history is deleted, and never after: only what was kept could be drawn.
        let source = DropdownHistorySource(
            feature: "cpu", charts: HistoryPreviewData.charts, selection: selection,
            load: { _, range in
                if await selection.deletions > 0 { try? await Task.sleep(for: .seconds(600)) }
                return .points(HistoryPreviewData.points(range, now: .now))
            },
            openWindow: {}, openSettings: {})
        let tree = HostedView(section(opensAt: .day).environment(\.historySource, source))
        #expect(try await eventually { try await drawsDay(tree) })
        selection.forgetRecorded()
        #expect(try await eventually { try await !drawsDay(tree) })
        #expect(selection.lastLoads.isEmpty)
    }

    /// Or a graph of which nothing is recorded any more would show "No History Yet" instead of the
    /// live graph that is filling.
    @Test func aLookThatFindsNothingTakesTheChartOutAgain() async throws {
        let selection = HistoryRangeSelection()
        selection.recordedCharts = ["cpu"]
        let log = LoadLog()
        let tree = HostedView(
            section(opensAt: .day)
                .environment(\.historySource, source(.points([:]), selection: selection, log: log)))
        #expect(
            try await eventually {
                _ = try await tree.elements()
                return selection.recordedCharts.isEmpty
            })
        #expect(
            try await eventually {
                try await tree.elements().contains { $0.spoken == "Time range, Last 10 min" }
            })
    }

    @Test(arguments: [HistoryLoadResult.points([:]), .points(["cpu.total": []]), .off, .unavailable])
    func onlyRecordedPointsAreRemembered(result: HistoryLoadResult) async throws {
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "cpu")
        // Something from an earlier look: it is gone once the answer was taken in, and not before.
        selection.lastLoads["cpu"] = HistoryFeed.Loaded(
            result: .points(HistoryPreviewData.points(.hour, now: .now)),
            key: HistoryRefreshKey(range: .day, charts: [HistoryPreviewData.charts[0]]), now: .distantPast)
        let tree = HostedView(
            section(opensAt: .day)
                .environment(\.historySource, source(result, selection: selection, log: LoadLog())))
        #expect(
            try await eventually {
                _ = try await tree.elements()
                return selection.lastLoads.isEmpty
            })
    }
}
