import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import SensorsFeature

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

/// A GPU sensor reading `celsius`.
private func gpuSensor(_ celsius: Double, label: String = "GPU 1") -> Sensor {
    Sensor(id: "hid:\(label)", rawKey: label, source: .hid, label: label, category: .gpu, celsius: celsius)
}

/// The values as a dictionary keyed by series, so tests don't depend on their order.
private func byKey(_ values: [HistoryValue]) -> [String: Double] {
    Dictionary(values.map { ($0.seriesKey, $0.value) }, uniquingKeysWith: { _, last in last })
}

@Suite @MainActor final class SensorsHistoryTests {

    private func makeMonitor(
        _ reader: FakeSensorReader, hiddenGroups: Set<SensorCategory> = [],
        unit: @escaping @Sendable () -> TemperatureUnit = { .celsius }, variant: String = "",
        _ test: String = #function
    ) throws -> SensorsMonitor {
        let (defaults, _) = try testDefaults(test, variant: variant)
        let preferences = SensorsPreferences(defaults: defaults)
        preferences.hiddenGroups = hiddenGroups
        return SensorsMonitor(reader: reader, preferences: preferences, temperatureUnit: unit)
    }

    /// Starts `monitor` on an idle sampler and waits for its first successful sample.
    private func startAndSample(_ monitor: SensorsMonitor) async -> Sampler {
        let sampler = Sampler(interval: .seconds(60))
        monitor.start(sampler: sampler)
        let sampled = await waitUntil { monitor.model.status == .ok }
        #expect(sampled, "The first sample never arrived")
        return sampler
    }

    private func reader(_ snapshot: SensorSnapshot, fanCount: Int = 2) -> FakeSensorReader {
        FakeSensorReader(inventory: SensorInventory(hasTemperatures: true, fanCount: fanCount), [.success(snapshot)])
    }

    private var mixedSnapshot: SensorSnapshot {
        snapshot(
            sensors: [cpuSensor(50, label: "CPU Die 1"), cpuSensor(60, label: "CPU Die 2"), gpuSensor(40)],
            at: 1)
    }

    @Test func historyValuesCoverHottestAndShownGroups() async throws {
        let monitor = try makeMonitor(reader(mixedSnapshot))
        _ = await startAndSample(monitor)
        let values = byKey(monitor.historyValues())
        #expect(values["temperature.hottest"] == 60)
        #expect(values["temperature.cpu"] == 55)
        #expect(values["temperature.gpu"] == 40)
        #expect(values["temperature.soc"] == nil)
        monitor.stop()

        let hiding = try makeMonitor(reader(mixedSnapshot), hiddenGroups: [.gpu], variant: "hidden")
        _ = await startAndSample(hiding)
        let shown = byKey(hiding.historyValues())
        #expect(shown["temperature.hottest"] == 60)
        #expect(shown["temperature.cpu"] == 55)
        #expect(shown.keys.contains("temperature.gpu") == false)
        hiding.stop()
    }

    @Test func fanValuesUseStableIndexKeys() async throws {
        let monitor = try makeMonitor(reader(snapshot(fans: [fan(0, rpm: 1_200), fan(1, rpm: 2_400)], at: 1)))
        _ = await startAndSample(monitor)
        let values = byKey(monitor.historyValues())
        #expect(values["fans.0"] == 1_200)
        #expect(values["fans.1"] == 2_400)
        #expect(values["temperature.hottest"] == nil)
        monitor.stop()
    }

    @Test func historyValuesAreEmptyWhileStopped() async throws {
        let monitor = try makeMonitor(reader(mixedSnapshot))
        #expect(monitor.historyValues().isEmpty)
        _ = await startAndSample(monitor)
        monitor.stop()
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func historyValuesAreEmptyWhenStale() async throws {
        let monitor = try makeMonitor(reader(mixedSnapshot))
        _ = await startAndSample(monitor)
        #expect(!monitor.historyValues().isEmpty)
        // No new sample since the last call: the same reading is not reported twice.
        #expect(monitor.historyValues().isEmpty)
        monitor.stop()
    }

    @Test func chartsDescribeTemperatureAndFans() async throws {
        let monitor = try makeMonitor(reader(mixedSnapshot, fanCount: 2))
        _ = await startAndSample(monitor)
        let charts = monitor.historyCharts
        #expect(charts.map(\.id) == ["temperature", "fans"])
        let temperature = try #require(charts.first)
        #expect(String(localized: temperature.title) == "Temperature")
        #expect(temperature.seriesKeys == ["temperature.hottest", "temperature.cpu", "temperature.gpu"])
        #expect(temperature.lines.map { String(localized: $0.label) } == ["Hottest", "CPU", "GPU"])
        #expect(temperature.scale == .peak(floor: 50))
        let fans = try #require(charts.last)
        #expect(String(localized: fans.title) == "Fans")
        #expect(fans.seriesKeys == ["fans.0", "fans.1"])
        #expect(fans.lines.map { String(localized: $0.label) } == ["Fan 1", "Fan 2"])
        #expect(fans.scale == .peak(floor: 1_000))
        #expect(fans.format(1_340) == SensorFormat.rpm(1_340))
        monitor.stop()
    }

    @Test func chartsOmitFansOnFanlessMacs() async throws {
        let monitor = try makeMonitor(reader(mixedSnapshot, fanCount: 0))
        _ = await startAndSample(monitor)
        #expect(monitor.historyCharts.map(\.id) == ["temperature"])
        monitor.stop()
    }

    @Test func temperatureFormatFollowsTheUnit() throws {
        // Safe from any thread, although `UserDefaults` doesn't say so.
        nonisolated(unsafe) let defaults = TestDefaults().defaults
        let monitor = try makeMonitor(
            FakeSensorReader(), unit: { SettingsStore.currentTemperatureUnit(in: defaults) })
        let temperature = try #require(monitor.historyCharts.first { $0.id == "temperature" })
        #expect(temperature.format(100).contains("100"))
        SettingsStore(defaults: defaults).temperatureUnit = .fahrenheit
        #expect(temperature.format(100).contains("212"))
    }
}
