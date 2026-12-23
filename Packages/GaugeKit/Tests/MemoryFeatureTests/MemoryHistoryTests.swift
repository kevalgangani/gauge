import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import MemoryFeature

/// Polls `condition` on the main actor until it holds or `timeout` passes.
@MainActor private func waitUntil(
    timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

@Suite @MainActor struct MemoryHistoryTests {
    private let usedFraction = memoryUsage(from: fixtureStatistics(), physicalBytes: fixturePhysicalBytes).usedFraction

    /// A monitor subscribed to a sampler that never ticks, with its first sample already read.
    private func startedMonitor(_ reader: FakeMemoryReader) async -> MemoryMonitor {
        let monitor = MemoryMonitor(reader: reader)
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        let sampled = await waitUntil { monitor.model.status == .ok }
        #expect(sampled, "The first sample never arrived")
        return monitor
    }

    @Test func historyValuesReportOncePerSample() async {
        let monitor = await startedMonitor(
            FakeMemoryReader([.success(memorySnapshot(at: 0)), .success(memorySnapshot(at: 2))]))
        let expected = [HistoryValue("memory.used", usedFraction)]
        #expect(monitor.historyValues() == expected)
        #expect(monitor.historyValues().isEmpty)
        await monitor.model.sample()
        #expect(monitor.historyValues() == expected)
    }

    @Test func historyValuesAreEmptyWhileStopped() async {
        let monitor = await startedMonitor(FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        monitor.stop()
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyValuesAreEmptyWhenStale() async {
        let monitor = await startedMonitor(FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        // The script is exhausted, so this read fails and the data goes stale.
        await monitor.model.sample()
        #expect(monitor.model.status == .stale)
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyChartMatchesSpec() throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]))
        let spec = try #require(monitor.historyCharts.first)
        #expect(monitor.historyCharts.count == 1)
        #expect(spec.id == "memory")
        #expect(String(localized: spec.title) == "Memory")
        #expect(spec.scale == .fixed(0...1))
        #expect(spec.seriesKeys == ["memory.used"])
        #expect(spec.lines.map { String(localized: $0.label) } == ["Used"])
        #expect(spec.lines.map(\.color) == [GaugeColor.memoryUsed])
        guard case .lines = spec.layout else {
            Issue.record("expected the lines layout")
            return
        }
        #expect(spec.format(0.5) == Formatters.percent(0.5))
    }
}
