import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

extension HistorySectionTests {
    /// A graph can open at a longer range than the live one, once there is something to draw.
    @Test func aGraphOpensAtItsRangeWhileNothingIsPicked() async throws {
        let log = LoadLog()
        let tree = HostedView(section(opensAt: .day).environment(\.historySource, source(log: log)))
        // A wait for each step, as the machine may be busy: the look for history, then the drawing of it.
        #expect(
            try await eventually {
                _ = try await tree.elements()
                return !log.ranges.isEmpty
            })
        #expect(
            try await eventually {
                try await tree.elements().contains { $0.spoken.hasPrefix("CPU history, last 24 hours, Total") }
            })
        let said = try await tree.elements().map(\.spoken)
        #expect(said.contains("Time range, Last 24 hours"), "\(said)")
    }

    /// Or a new user would start with "No History Yet" instead of the graph that is filling.
    @Test(arguments: [HistoryLoadResult.points([:]), .points(["cpu.total": []]), .off, .unavailable])
    func aGraphWithNothingRecordedOpensLive(result: HistoryLoadResult) async throws {
        let log = LoadLog()
        let tree = HostedView(section(opensAt: .day).environment(\.historySource, source(result, log: log)))
        #expect(
            try await eventually {
                _ = try await tree.elements()
                return !log.ranges.isEmpty
            })
        let said = try await tree.elements().map(\.spoken)
        #expect(said.contains { $0.hasPrefix("CPU history, User: 24%") }, "\(said)")
        #expect(said.contains("Time range, Last 10 min"), "\(said)")
    }

    @Test func whatThePersonPickedIsKeptOverTheOpeningRange() async throws {
        let selection = HistoryRangeSelection()
        let source = source(selection: selection)
        section(opensAt: .day).pick(.live, in: source)
        let tree = HostedView(section(opensAt: .day).environment(\.historySource, source))
        // Long enough for a recorded range to have taken over.
        try await Task.sleep(for: .milliseconds(200))
        let said = try await tree.elements().map(\.spoken)
        #expect(said.contains("Time range, Last 10 min"), "\(said)")
        section(opensAt: .day).pick(.week, in: source)
        #expect(section(opensAt: .day).range(in: source) == .week)
    }
}
