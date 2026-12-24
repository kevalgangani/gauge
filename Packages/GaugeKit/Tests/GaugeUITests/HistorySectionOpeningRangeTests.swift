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

    @Test func aPickAfterTheSectionOpenedAtItsRangeWins() async throws {
        let source = source()
        let tree = HostedView(section(opensAt: .day).environment(\.historySource, source))
        func says(_ text: String) async throws -> Bool {
            try await eventually { try await tree.elements().contains { $0.spoken == text } }
        }
        #expect(try await says("Time range, Last 24 hours"))
        section(opensAt: .day).pick(.live, in: source)
        #expect(try await says("Time range, Last 10 min"))
    }

    /// The dropdown must not move under the pointer when the longer range takes over, nor when
    /// there turns out to be nothing of it.
    @Test(arguments: [nil, HistoryLoadResult.points([:])])
    func theSectionKeepsOneHeightWhileItLooks(result: HistoryLoadResult?) async throws {
        let log = LoadLog()
        let tree = HostedView(section(opensAt: .day).environment(\.historySource, source(result, log: log)))
        func height() throws -> CGFloat { try #require(tree.window.contentView).fittingSize.height }
        let before = try height()
        #expect(
            try await eventually {
                _ = try await tree.elements()
                return !log.ranges.isEmpty
            })
        _ = try await tree.elements()
        #expect(try height() == before)
        // The room is that of the longer range: a picked one takes exactly it, a picked live one less.
        func picked(_ range: GraphRange) -> CGFloat {
            let selection = HistoryRangeSelection()
            selection.setRange(range, of: "cpu")
            let view = section(opensAt: .day).environment(\.historySource, source(selection: selection))
            return NSHostingView(rootView: view.frame(width: 320)).fittingSize.height
        }
        #expect(picked(.day) == before)
        #expect(picked(.live) < before)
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

extension HistorySectionTests {
    /// A dropdown that has been closed for a while is built again. Its graph draws what was last
    /// loaded in the first frame, at the same height: nothing blinks or moves.
    @Test func aSectionBuiltAgainDrawsItsRangeAtOnce() async throws {
        let selection = HistoryRangeSelection()
        let first = HostedView(section(opensAt: .day).environment(\.historySource, source(selection: selection)))
        func drawsDay(_ tree: HostedView) async throws -> Bool {
            try await tree.elements().contains { $0.spoken.hasPrefix("CPU history, last 24 hours, Total") }
        }
        #expect(try await eventually { try await drawsDay(first) })
        let height = try #require(first.window.contentView).fittingSize.height
        // This one's loads never return: all it can draw is what is remembered.
        let unanswered = DropdownHistorySource(
            feature: "cpu", charts: HistoryPreviewData.charts, selection: selection,
            load: { _, _ in
                try? await Task.sleep(for: .seconds(600))
                return .unavailable
            },
            openWindow: {}, openSettings: {})
        let again = section(opensAt: .day).environment(\.historySource, unanswered)
        #expect(NSHostingView(rootView: again.frame(width: 320)).fittingSize.height == height)
        let tree = HostedView(again)
        #expect(try await drawsDay(tree))
        #expect(try #require(tree.window.contentView).fittingSize.height == height)
    }

    /// The range the person picked is the one a dropdown built again shows.
    @Test func aSectionBuiltAgainShowsThePickedRange() async throws {
        let selection = HistoryRangeSelection()
        section().pick(.week, in: source(selection: selection))
        let again = HostedView(section().environment(\.historySource, source(selection: selection)))
        #expect(
            try await eventually {
                try await again.elements().contains { $0.spoken == "Time range, Last 7 days" }
            })
    }
}
