import Foundation
import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import DiskFeature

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

private let idle = [drive(1, read: 0, written: 0)]
private let busy = [drive(1, read: 6_000_000, written: 1_000_000)]
private let busier = [drive(1, read: 12_000_000, written: 3_000_000)]

@Suite @MainActor struct DiskHistoryTests {
    /// A monitor subscribed to a sampler that never ticks, with its baseline already read.
    private func startedMonitor(_ reader: FakeDiskReader) async throws -> DiskMonitor {
        let monitor = try diskMonitor(reader: reader, notificationCenter: NotificationCenter())
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        let sampled = await waitUntil { monitor.model.activityStatus == .ok }
        #expect(sampled, "The first sample never arrived")
        return monitor
    }

    @Test func historyValuesReportOncePerSample() async throws {
        let monitor = try await startedMonitor(
            FakeDiskReader(activity: [
                .success(activity(idle, at: 0)), .success(activity(busy, at: 2)), .success(activity(busier, at: 4)),
            ]))
        // The first sample is only a baseline.
        #expect(monitor.historyValues().isEmpty)
        await monitor.model.sample()
        #expect(
            monitor.historyValues() == [
                HistoryValue("disk.read", 3_000_000), HistoryValue("disk.write", 500_000),
            ])
        #expect(monitor.historyValues().isEmpty)
        await monitor.model.sample()
        #expect(
            monitor.historyValues() == [
                HistoryValue("disk.read", 3_000_000), HistoryValue("disk.write", 1_000_000),
            ])
    }

    @Test func historyValuesAreEmptyWhileStopped() async throws {
        let monitor = try await startedMonitor(
            FakeDiskReader(activity: [.success(activity(idle, at: 0)), .success(activity(busy, at: 2))]))
        await monitor.model.sample()
        monitor.stop()
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyValuesAreEmptyWhenStale() async throws {
        let monitor = try await startedMonitor(
            FakeDiskReader(activity: [.success(activity(idle, at: 0)), .success(activity(busy, at: 2))]))
        await monitor.model.sample()
        // The script is exhausted, so this read fails and the data goes stale.
        await monitor.model.sample()
        #expect(monitor.model.activityStatus == .stale)
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyChartMatchesSpec() throws {
        let monitor = try diskMonitor(reader: FakeDiskReader(), notificationCenter: NotificationCenter())
        let spec = try #require(monitor.historyCharts.first)
        #expect(monitor.historyCharts.count == 1)
        #expect(spec.id == "disk")
        #expect(String(localized: spec.title) == "Disk")
        #expect(spec.scale == .peak(floor: DiskActivity.peakFloor))
        #expect(spec.seriesKeys == ["disk.read", "disk.write"])
        #expect(spec.lines.map { String(localized: $0.label) } == ["Read", "Write"])
        #expect(spec.lines.map(\.color) == [GaugeColor.diskRead, GaugeColor.diskWrite])
        guard case .mirrored(let upper, let lower) = spec.layout else {
            Issue.record("expected the mirrored layout")
            return
        }
        #expect(upper.seriesKey == "disk.read")
        #expect(lower.seriesKey == "disk.write")
        #expect(spec.format(1_500_000) == Formatters.bytesPerSecond(1_500_000))
    }
}
