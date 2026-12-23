import Foundation
import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import CPUFeature

@Suite @MainActor final class CPUGPUTests {
    typealias Clock = @MainActor () -> ContinuousClock.Instant

    private var suiteNames: [String] = []

    isolated deinit {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    /// A monitor whose settings sit in a test suite, with a clock the test moves.
    private func monitor(
        _ cpu: FakeCPUReader, gpuReader: FakeGPUReader, now: @escaping Clock = { .now }, test: String = #function
    ) throws -> (CPUMonitor, SettingsStore) {
        let (defaults, name) = try testDefaults(test)
        suiteNames.append(name)
        let settings = SettingsStore(defaults: defaults)
        let monitor = CPUMonitor(
            reader: cpu, gpuReader: gpuReader, preferences: CPUPreferences(defaults: defaults), settings: settings,
            now: now)
        return (monitor, settings)
    }

    /// The GPU is read only while something shows it: one of its items, the Combined item, or
    /// the open dropdown. History records it only then.
    @Test func theGPUIsReadOnlyWhileSomethingShowsIt() async throws {
        let cpu = FakeCPUReader((0..<8).map { .success(snapshot(busy: 0, idle: UInt32($0) * 100, at: $0)) })
        let (monitor, settings) = try monitor(cpu, gpuReader: FakeGPUReader(gpu(0.3)))
        await monitor.model.sample()
        #expect(monitor.model.gpu == nil)

        settings.setInstanceIDs([CPUMonitor.gpuItemID], templateID: CPUMonitor.gpuItemID)
        await monitor.model.sample()
        #expect(monitor.model.gpu?.deviceUtilization == 0.3)

        settings.setInstanceIDs([], templateID: CPUMonitor.gpuItemID)
        await monitor.model.sample()
        #expect(monitor.model.gpu == nil)

        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: CPUMonitor.gpuItemID, style: .value)]
        await monitor.model.sample()
        #expect(monitor.model.gpu?.deviceUtilization == 0.3)

        settings.isCombinedEnabled = false
        await monitor.model.sample()
        #expect(monitor.model.gpu == nil)

        monitor.detailDidOpen()
        await monitor.model.sample()
        #expect(monitor.model.gpu?.deviceUtilization == 0.3)
        monitor.detailDidClose()
    }

    /// A failed read doesn't leave the last utilisation showing as if current.
    @Test func aFailedGPUReadClearsTheLastValue() async {
        let reader = FakeGPUReader(gpu(0.2))
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 25, idle: 75, at: 2)),
            ]), gpuReader: reader)
        await model.sample()
        #expect(model.gpu != nil)
        reader.statistics = nil
        await model.sample()
        #expect(model.gpu == nil)
    }

    /// A GPU that didn't answer the first time is asked again, at most once a minute; once
    /// found it stays.
    @Test func aGPUNotFoundAtFirstIsAskedAgainAMinuteLater() throws {
        var now = ContinuousClock.now
        let reader = FakeGPUReader(nil)
        let (monitor, _) = try monitor(FakeCPUReader([]), gpuReader: reader, now: { now })
        #expect(!monitor.hasGPU)
        reader.statistics = gpu(0)
        #expect(!monitor.hasGPU)
        now += .seconds(61)
        #expect(monitor.hasGPU)
        reader.statistics = nil
        now += .seconds(61)
        #expect(monitor.hasGPU)
    }

    @Test func gpuIsShownFromTheFirstSampleAndRecordedWithEachLoad() async {
        let reader = FakeGPUReader(gpu(0.2))
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 25, idle: 75, at: 2)),
            ]), gpuReader: reader)
        await model.sample()
        #expect(model.gpu?.deviceUtilization == 0.2)
        #expect(model.gpuHistory.count == 0)

        reader.statistics = gpu(0.6)
        await model.sample()
        #expect(model.gpu?.deviceUtilization == 0.6)
        #expect(model.gpuHistory.elements == [0.6])
    }

    @Test func withoutAGPUReaderThereIsNoGPU() async {
        let model = CPUModel(reader: FakeCPUReader([.success(snapshot(busy: 0, idle: 0, at: 0))]))
        await model.sample()
        #expect(model.gpu == nil)
    }

    @Test func gpuItemIsOfferedOnlyWhenTheGPUReportsStatistics() {
        #expect(CPUMonitor(reader: FakeCPUReader([])).menuBarItems.map(\.id) == ["cpu", "cpu.load"])
        let none = CPUMonitor(reader: FakeCPUReader([]), gpuReader: FakeGPUReader(nil))
        #expect(none.menuBarItems.map(\.id) == ["cpu", "cpu.load"])
        #expect(none.historyCharts.map(\.id) == ["cpu", "cpu.load"])
        #expect(none.hasGPU == false)

        let monitor = CPUMonitor(reader: FakeCPUReader([]), gpuReader: FakeGPUReader(gpu(0)))
        #expect(monitor.hasGPU)
        #expect(monitor.menuBarItems.map(\.id) == ["cpu", "cpu.load", "cpu.gpu"])
        #expect(monitor.historyCharts.map(\.id) == ["cpu", "cpu.load", "cpu.gpu"])
    }

    @Test func gpuItemIsOffByDefaultAndOffersEveryStyle() throws {
        let monitor = CPUMonitor(reader: FakeCPUReader([]), gpuReader: FakeGPUReader(gpu(0)))
        let item = try #require(monitor.menuBarItems.last)
        #expect(item.id == "cpu.gpu")
        #expect(item.defaultEnabled == false)
        #expect(item.symbolName == "gauge.gpu")
        #expect(item.supportedStyles == [.value, .labelValue, .graph, .histogram, .ring, .bar])
        #expect(String(localized: item.title) == "GPU")
        #expect(String(localized: item.caption) == "GPU")
        let rule = try #require(item.warningRule)
        #expect(rule.comparison == .above)
        #expect(rule.range == 0.5...1)
        #expect(rule.defaultThreshold == 0.9)
        #expect(rule.defaultEnabled == false)
        #expect(monitor.settingsView(for: "cpu.gpu") == nil)
    }

    @Test func gpuReadingShowsThePercentAndHistory() async {
        let reader = FakeGPUReader(gpu(0.1))
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 25, idle: 75, at: 2)),
            ]), gpuReader: reader)
        #expect(CPUMonitor.gpuReading(model).valueText == nil)
        await model.sample()
        reader.statistics = gpu(0.23)
        await model.sample()
        let reading = CPUMonitor.gpuReading(model)
        #expect(reading.valueText == Formatters.percent(0.23))
        #expect(reading.fraction == 0.23)
        #expect(reading.history == [0.23])
        #expect(reading.historyRange == 0...1)
        #expect(reading.warningValue == 0.23)
    }

    @Test func historyRecordsGPUUtilizationBesideTheTotal() async throws {
        let (monitor, settings) = try monitor(
            FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 25, idle: 75, at: 2)),
            ]), gpuReader: FakeGPUReader(gpu(0.4)))
        settings.setInstanceIDs([CPUMonitor.gpuItemID], templateID: CPUMonitor.gpuItemID)
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        let deadline = ContinuousClock.now + .seconds(10)
        while !monitor.model.hasBaseline, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        await monitor.model.sample()
        #expect(monitor.historyValues().contains(HistoryValue("cpu.gpu", 0.4)))
        monitor.stop()
    }

    /// Its alert needs the GPU read with nothing showing it, and history still leaves it out.
    @Test func anAlertReadsTheGPUWithoutRecordingIt() async throws {
        let cpu = FakeCPUReader((0..<8).map { .success(snapshot(busy: 0, idle: UInt32($0) * 100, at: $0)) })
        let (monitor, settings) = try monitor(cpu, gpuReader: FakeGPUReader(gpu(0.95)))
        settings.setAlertEnabled(true, itemID: CPUMonitor.gpuItemID)
        let item = try #require(monitor.alertItems(in: settings).first)
        #expect(item.id == CPUMonitor.gpuItemID)
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        defer { monitor.stop() }
        await monitor.model.sample()
        await monitor.model.sample()
        #expect(item.reading().warningValue == 0.95)
        let recorded = monitor.historyValues().map(\.seriesKey)
        #expect(recorded.contains("cpu.total") && !recorded.contains("cpu.gpu"))
        settings.setAlertEnabled(false, itemID: CPUMonitor.gpuItemID)
        await monitor.model.sample()
        #expect(monitor.model.gpu == nil)
    }

    @Test func gpuHistoryChartMatchesSpec() throws {
        let monitor = CPUMonitor(reader: FakeCPUReader([]), gpuReader: FakeGPUReader(gpu(0)))
        let spec = try #require(monitor.historyCharts.last)
        #expect(spec.id == "cpu.gpu")
        #expect(String(localized: spec.title) == "GPU")
        #expect(spec.scale == .fixed(0...1))
        #expect(spec.seriesKeys == ["cpu.gpu"])
        #expect(spec.lines.map(\.color) == [GaugeColor.gpu])
        #expect(spec.format(0.5) == Formatters.percent(0.5))
    }

    @Test func gpuTileContextNamesTheGPUAndItsCores() {
        #expect(CPUGPUTile.context(for: gpu(0)) == "Apple M4 Max · 32 cores")
        #expect(CPUGPUTile.context(for: gpu(0, cores: 1)) == "Apple M4 Max · 1 core")
        #expect(CPUGPUTile.context(for: gpu(0, cores: nil)) == "Apple M4 Max")
        #expect(CPUGPUTile.context(for: gpu(0, model: nil)) == "32 cores")
        #expect(CPUGPUTile.context(for: gpu(0, model: nil, cores: 1)) == "1 core")
        #expect(CPUGPUTile.context(for: gpu(0, model: nil, cores: nil)) == nil)
        #expect(CPUGPUTile.context(for: nil) == nil)
    }

    @Test func gpuTileFollowsTheGraphWhenThereIsAGPU() {
        #expect(
            CPUDetailView.visibleTiles(showCores: true, topProcessCount: 5, showsGPU: true) == [
                .history, .gpu, .loadAverage, .cores, .processes,
            ])
        #expect(
            CPUDetailView.visibleTiles(showCores: false, topProcessCount: 0, showsGPU: false) == [
                .history, .loadAverage,
            ])
    }
}
