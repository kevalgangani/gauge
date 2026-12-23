import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

@Suite struct GraphRangeTests {
    /// Ten minutes at every update speed, within the 600 samples the modules keep.
    @Test(arguments: [(1.0, 600), (2, 300), (3, 200), (5, 120)])
    func tenMinutesOfSamples(interval: Double, count: Int) {
        #expect(GraphRange.liveSampleCount(interval: interval) == count)
    }

    @Test(arguments: [0, -1, Double.nan, .infinity])
    func anImpossibleIntervalStillGivesAGraph(interval: Double) {
        #expect(GraphRange.liveSampleCount(interval: interval) >= 2)
    }

    @Test func onlyTheLiveRangeIsNotStored() {
        #expect(GraphRange.live.stored == nil)
        #expect(GraphRange.allCases.dropFirst().map(\.stored) == [.hour, .day, .week, .month])
    }

    @Test func rangesAreNamedAsInTheMenu() {
        #expect(
            GraphRange.allCases.map { String(localized: $0.title) } == [
                "Last 10 min", "Last hour", "Last 24 hours", "Last 7 days", "Last 30 days",
            ])
    }
}

@Suite @MainActor struct HistoryRangeSelectionTests {
    /// Ten minutes live, as in 1.7.0, and 24 hours in the window.
    @Test func everythingStartsAtItsDefault() {
        let selection = HistoryRangeSelection()
        #expect(selection.windowRange == .day)
        #expect(selection.range(of: "cpu") == .live)
    }

    @Test func eachGraphKeepsItsOwnRange() {
        let selection = HistoryRangeSelection()
        selection.setRange(.week, of: "cpu")
        #expect(selection.range(of: "cpu") == .week)
        #expect(selection.range(of: "memory") == .live)
    }
}
