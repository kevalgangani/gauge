import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SystemKit
import Testing

@testable import CPUFeature

@Suite @MainActor struct CPUHistoryTests {
    /// A monitor subscribed to a sampler that never ticks, with its baseline already read.
    private func startedMonitor(_ reader: FakeCPUReader) async -> CPUMonitor {
        let monitor = CPUMonitor(reader: reader)
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        let sampled = await waitUntil { monitor.model.hasBaseline }
        #expect(sampled, "The first sample never arrived")
        return monitor
    }

    @Test func historyValuesReportOncePerSample() async {
        let monitor = await startedMonitor(
            FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)),
                .success(snapshot(busy: 25, idle: 75, at: 2)),
                .success(snapshot(busy: 75, idle: 125, at: 4)),
            ]))
        // The first sample is only a baseline.
        #expect(monitor.historyValues().isEmpty)
        await monitor.model.sample()
        #expect(monitor.historyValues() == [HistoryValue("cpu.total", 0.25)])
        #expect(monitor.historyValues().isEmpty)
        await monitor.model.sample()
        #expect(monitor.historyValues() == [HistoryValue("cpu.total", 0.5)])
    }

    @Test func historyValuesAreEmptyWhileStopped() async {
        let monitor = await startedMonitor(
            FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 25, idle: 75, at: 2)),
            ]))
        await monitor.model.sample()
        monitor.stop()
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyValuesAreEmptyWhenStale() async {
        let monitor = await startedMonitor(
            FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 25, idle: 75, at: 2)),
            ]))
        await monitor.model.sample()
        // The script is exhausted, so this read fails and the data goes stale.
        await monitor.model.sample()
        #expect(monitor.model.status == .stale)
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyChartMatchesSpec() throws {
        let monitor = CPUMonitor(reader: FakeCPUReader([]))
        let spec = try #require(monitor.historyCharts.first)
        #expect(monitor.historyCharts.count == 2)
        #expect(spec.id == "cpu")
        #expect(String(localized: spec.title) == "CPU")
        #expect(spec.scale == .fixed(0...1))
        #expect(spec.seriesKeys == ["cpu.total"])
        #expect(spec.lines.map { String(localized: $0.label) } == ["Total"])
        #expect(spec.lines.map(\.color) == [GaugeColor.userLoad])
        guard case .lines = spec.layout else {
            Issue.record("expected the lines layout")
            return
        }
        #expect(spec.format(0.5) == Formatters.percent(0.5))
    }

    /// A load is a number of threads: its scale reaches the core count, or the highest of the range.
    @Test func theLoadAverageHasItsOwnScale() throws {
        let topology = CPUTopology(chipName: "Test", kinds: [(.efficiency, 4), (.performance, 10)])
        let monitor = CPUMonitor(
            reader: FakeCPUReader([]), topology: topology,
            preferences: CPUPreferences(defaults: TestDefaults().defaults))
        let spec = try #require(monitor.historyCharts.last)
        #expect(spec.id == "cpu.load" && spec.seriesKeys == ["cpu.load1"])
        #expect(spec.scale == .peak(floor: 14))
        #expect(spec.format(2.071) == 2.07.formatted(.number.precision(.fractionLength(2))))
    }
}
