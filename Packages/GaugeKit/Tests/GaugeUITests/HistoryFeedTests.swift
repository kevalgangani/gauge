import Foundation
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

private func chart(_ id: String, keys: [String]) -> HistoryChartSpec {
    HistoryChartSpec(
        id: id, title: "Chart",
        layout: .lines(keys.map { HistoryLine(seriesKey: $0, label: "Line", color: .blue) }),
        scale: .fixed(0...1), format: { "\($0)" })
}

private let cpu = [chart("cpu", keys: ["cpu.total"])]
private let network = [chart("network", keys: ["net.up", "net.down"])]

/// Counts loads and notes the waits between them; the feed is cancelled after `limit` waits.
private actor Script {
    private(set) var loads: [HistoryRange] = []
    private(set) var waits: [Duration] = []
    private let limit: Int

    init(limit: Int) { self.limit = limit }

    func load(_ range: HistoryRange) -> HistoryLoadResult {
        loads.append(range)
        return .points([:])
    }

    func wait(_ duration: Duration) throws {
        waits.append(duration)
        if waits.count >= limit { throw CancellationError() }
    }
}

@Suite @MainActor struct HistoryFeedTests {
    // MARK: Reloading

    @Test(arguments: [(HistoryRange.hour, 10), (.day, 60), (.week, 60), (.month, 60)])
    func reloadsUntilItIsCancelled(range: HistoryRange, seconds: Int) async {
        let script = Script(limit: 3)
        let feed = HistoryFeed { try await script.wait($0) }
        await feed.run(HistoryRefreshKey(range: range, charts: cpu)) { _, range in await script.load(range) }
        #expect(await script.loads == [range, range, range])
        #expect(await script.waits == Array(repeating: .seconds(seconds), count: 3))
        #expect(feed.loaded?.key.range == range)
    }

    @Test func aCancelledLoadChangesNothing() async {
        let feed = HistoryFeed()
        let task = Task {
            await feed.run(HistoryRefreshKey(range: .day, charts: cpu)) { _, _ in
                // The range changed while the store was read.
                withUnsafeCurrentTask { $0?.cancel() }
                return .points([:])
            }
        }
        await task.value
        #expect(feed.loaded == nil)
    }

    @Test func asksForEverySeriesOfItsCharts() async {
        let script = Script(limit: 1)
        let asked = Box()
        let feed = HistoryFeed { try await script.wait($0) }
        await feed.run(HistoryRefreshKey(range: .day, charts: cpu + network)) { keys, _ in
            await asked.set(keys)
            return .points([:])
        }
        #expect(await asked.keys == ["cpu.total", "net.up", "net.down"])
    }

    private actor Box {
        private(set) var keys: [String] = []
        func set(_ keys: [String]) { self.keys = keys }
    }

    // MARK: What belongs together

    @Test func refreshKeyChangesWhenTheChartsChangeAtTheSameRange() {
        #expect(HistoryRefreshKey(range: .day, charts: cpu) != HistoryRefreshKey(range: .day, charts: network))
        #expect(HistoryRefreshKey(range: .day, charts: cpu) == HistoryRefreshKey(range: .day, charts: cpu))
    }

    @Test func refreshKeyChangesWhenTheSeriesChangeUnderTheSameChartID() {
        let other = [chart("cpu", keys: ["cpu.user"])]
        #expect(HistoryRefreshKey(range: .day, charts: cpu) != HistoryRefreshKey(range: .day, charts: other))
    }

    @Test func refreshKeyChangesWithTheRange() {
        #expect(HistoryRefreshKey(range: .day, charts: cpu) != HistoryRefreshKey(range: .hour, charts: cpu))
    }

    @Test func loadedDataIsIgnoredWhenTheChartsChange() {
        let feed = HistoryFeed(
            loaded: .init(result: .points([:]), key: HistoryRefreshKey(range: .day, charts: cpu), now: .now))
        #expect(feed.current(for: HistoryRefreshKey(range: .day, charts: network)) == nil)
    }

    /// The old range stays on screen until the new one has loaded.
    @Test func loadedDataIsKeptWhenOnlyTheRangeChanges() {
        let feed = HistoryFeed(
            loaded: .init(result: .points([:]), key: HistoryRefreshKey(range: .day, charts: cpu), now: .now))
        #expect(feed.current(for: HistoryRefreshKey(range: .week, charts: cpu)) != nil)
    }
}
