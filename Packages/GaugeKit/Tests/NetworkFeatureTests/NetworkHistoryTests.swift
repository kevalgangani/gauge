import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import NetworkFeature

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

@Suite @MainActor final class NetworkHistoryTests {
    /// Suites handed out by `makeMonitor`; cleared when the test's suite instance goes away.
    private var suiteNames: [String] = []

    isolated deinit {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    /// A monitor reading `results` in order, with a sampler that never ticks by itself.
    private func makeMonitor(
        _ results: [Result<NetworkSnapshot, any Error>], test: String = #function
    ) throws -> (NetworkMonitor, FakeNetworkReader) {
        let (defaults, name) = try testDefaults(test)
        suiteNames.append(name)
        let reader = FakeNetworkReader(results)
        let monitor = NetworkMonitor(
            reader: reader, preferences: NetworkPreferences(defaults: defaults),
            locationAccess: FakeLocationAccess(), publicAddress: FakePublicAddress())
        return (monitor, reader)
    }

    /// Starts `monitor` and waits for the immediate baseline sample that `start` takes.
    private func start(_ monitor: NetworkMonitor, reader: FakeNetworkReader) async {
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        #expect(await waitUntil { reader.readCount >= 1 && monitor.model.latest != nil })
    }

    @Test func historyValuesReportUploadAndDownloadOncePerSample() async throws {
        let (monitor, reader) = try makeMonitor([
            .success(snapshot([record("en0", in: 0, out: 0)], at: 0)),
            .success(snapshot([record("en0", in: 1_000_000, out: 250_000)], at: 1)),
            .success(snapshot([record("en0", in: 3_000_000, out: 750_000)], at: 2)),
        ])
        await start(monitor, reader: reader)
        await monitor.model.sample()
        await monitor.model.sample()

        #expect(
            monitor.historyValues() == [
                HistoryValue("network.upload", 500_000), HistoryValue("network.download", 2_000_000),
            ])
        #expect(monitor.historyValues().isEmpty)
        monitor.stop()
    }

    @Test func historyValuesAreEmptyWhileStopped() async throws {
        let (monitor, reader) = try makeMonitor([
            .success(snapshot([record("en0", in: 0, out: 0)], at: 0)),
            .success(snapshot([record("en0", in: 1_000_000, out: 250_000)], at: 1)),
            .success(snapshot([record("en0", in: 2_000_000, out: 500_000)], at: 2)),
        ])
        await start(monitor, reader: reader)
        await monitor.model.sample()
        monitor.stop()
        await monitor.model.sample()

        #expect(monitor.model.status == .ok)
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyValuesAreEmptyWhenStale() async throws {
        let (monitor, reader) = try makeMonitor([
            .success(snapshot([record("en0", in: 0, out: 0)], at: 0)),
            .success(snapshot([record("en0", in: 1_000_000, out: 250_000)], at: 1)),
            .failure(ReadFailure()),
        ])
        await start(monitor, reader: reader)
        await monitor.model.sample()
        await monitor.model.sample()

        #expect(monitor.model.status == .stale)
        #expect(monitor.historyValues().isEmpty)
        monitor.stop()
    }

    /// Download above and upload below, as in the dropdown's graph and the approved hover
    /// prototype.
    @Test func historyChartIsMirroredDownloadAboveUpload() throws {
        let (monitor, _) = try makeMonitor([])
        #expect(monitor.historyCharts.count == 1)
        let chart = try #require(monitor.historyCharts.first)
        #expect(chart.id == "network")
        #expect(String(localized: chart.title) == "Network")
        guard case .mirrored(let up, let down) = chart.layout else {
            Issue.record("Expected a mirrored layout, got \(chart.layout)")
            return
        }
        #expect(up.seriesKey == "network.download")
        #expect(String(localized: up.label) == "Down")
        #expect(down.seriesKey == "network.upload")
        #expect(String(localized: down.label) == "Up")
        #expect(chart.scale == .peak(floor: 1_000_000))
        #expect(chart.format(2_000_000) == RateFormat.rate(2_000_000))
    }

    @Test func sampleStampCountsRecordedUsages() async throws {
        let (monitor, _) = try makeMonitor([
            .success(snapshot([record("en0", in: 0, out: 0)], at: 0)),
            .success(snapshot([record("en0", in: 1_000_000, out: 250_000)], at: 1)),
            .failure(ReadFailure()),
        ])
        let model = monitor.model
        #expect(model.sampleStamp == 0)
        await model.sample()
        #expect(model.sampleStamp == 0)  // The baseline has no usage yet.
        await model.sample()
        #expect(model.sampleStamp == 1)
        await model.sample()
        #expect(model.sampleStamp == 1)
    }
}
