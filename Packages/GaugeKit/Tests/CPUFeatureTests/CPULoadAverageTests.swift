import Foundation
import GaugeCore
import GaugeUI
import SystemKit
import Testing

@testable import CPUFeature

/// A one-core snapshot taken `at` seconds after the origin, with a 1-minute load of `load`.
private func snapshot(load: Double, at seconds: Int, bootTime: Date? = nil) -> CPUSnapshot {
    let base = snapshot(busy: UInt32(seconds * 10), idle: UInt32(seconds * 30), at: seconds)
    return CPUSnapshot(
        cores: base.cores, processes: base.processes, timestamp: base.timestamp,
        loadAverage: LoadAverage(oneMinute: load, fiveMinutes: load / 2, fifteenMinutes: load / 4),
        bootTime: bootTime)
}

private let fourCores = CPUTopology(chipName: "Test", performanceCores: 2, efficiencyCores: 2)

@Suite @MainActor struct CPULoadAverageTests {
    /// The live buffers keep 600 samples for the dropdown; the menu bar draws the last 300, on a
    /// scale of those alone.
    @Test func theMenuBarDrawsTheLast300OfTheLiveSamples() async {
        // The first sample is only a baseline. The peak is in the buffer but not in the menu bar.
        let results = (0...700).map { second -> Result<CPUSnapshot, any Error> in
            .success(snapshot(load: second == 250 ? 9 : 1, at: second))
        }
        let model = CPUModel(
            reader: FakeCPUReader(results), gpuReader: FakeGPUReader(gpu(0.3)), topology: fourCores)
        for _ in results { await model.sample() }
        #expect(model.history.count == 600 && model.loadHistory.count == 600)
        #expect(model.loadAverageHistory.count == 600 && model.gpuHistory.count == 600)
        #expect(CPUMonitor.menuBarReading(model).history.count == 300)
        #expect(CPUMonitor.gpuReading(model).history.count == 300)
        let load = CPUMonitor.loadReading(model)
        #expect(load.history == Array(repeating: 1, count: 300) && load.historyRange == 0...4)
    }

    @Test func loadAverageIsShownFromTheFirstSampleAndRecordedWithEachLoad() async {
        let boot = Date(timeIntervalSince1970: 1_000_000)
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(load: 1.5, at: 0, bootTime: boot)), .success(snapshot(load: 2.5, at: 1)),
            ]), topology: fourCores)
        await model.sample()
        #expect(model.loadAverage?.oneMinute == 1.5)
        #expect(model.bootTime == boot)
        #expect(model.loadAverageHistory.count == 0)

        await model.sample()
        #expect(model.loadAverage?.fiveMinutes == 1.25)
        #expect(model.loadAverageHistory.elements.map(\.oneMinute) == [2.5])
        // A snapshot without a boot time keeps the last one known.
        #expect(model.bootTime == boot)
    }

    @Test func loadItemIsOffByDefaultAndOffersTextAndHistoryStyles() throws {
        let monitor = CPUMonitor(reader: FakeCPUReader([]))
        #expect(monitor.menuBarItems.map(\.id) == ["cpu", "cpu.load"])
        let item = try #require(monitor.menuBarItems.last)
        #expect(item.defaultEnabled == false)
        #expect(item.symbolName == "gauge.load")
        #expect(item.supportedStyles == [.value, .labelValue, .graph, .histogram])
        #expect(String(localized: item.title) == "Load Average")
    }

    @Test func loadWarningScalesWithTheCoreCount() {
        let rule = CPUMonitor.loadWarningRule(coreCount: 8)
        #expect(rule.comparison == .above)
        #expect(rule.range == 1...16)
        #expect(rule.defaultThreshold == 12)
        #expect(rule.defaultEnabled == false)
    }

    @Test func loadReadingFormatsTwoDecimalsAndPlotsAgainstCoresOrPeak() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(load: 1, at: 0)), .success(snapshot(load: 2.413, at: 1)),
                .success(snapshot(load: 6, at: 2)),
            ]), topology: fourCores)
        #expect(CPUMonitor.loadReading(model).valueText == nil)

        await model.sample()
        await model.sample()
        var reading = CPUMonitor.loadReading(model)
        #expect(reading.valueText == 2.413.formatted(.number.precision(.fractionLength(2))))
        #expect(reading.history == [2.413])
        #expect(reading.historyRange == 0...4)
        #expect(reading.warningValue == 2.413)

        await model.sample()
        reading = CPUMonitor.loadReading(model)
        #expect(reading.historyRange == 0...6)
        #expect(reading.fraction == 1)
    }

    @Test func uptimeReadsInDaysHoursAndMinutes() {
        let uptime: TimeInterval = 6 * 86_400 + 4 * 3_600 + 12 * 60 + 30
        let text = CPULoadTile.uptimeText(uptime, locale: Locale(identifier: "en_US"))
        #expect(text == "6 days, 4 hr, 12 min")
        #expect(CPULoadTile.uptimeText(-5, locale: Locale(identifier: "en_US")) == "0 min")
    }

    @Test func historyRecordsTheOneMinuteLoadBesideTheTotal() async {
        let monitor = CPUMonitor(
            reader: FakeCPUReader([.success(snapshot(load: 1, at: 0)), .success(snapshot(load: 3, at: 1))]))
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        let deadline = ContinuousClock.now + .seconds(10)
        while !monitor.model.hasBaseline, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        await monitor.model.sample()
        let values = monitor.historyValues()
        #expect(values.contains(HistoryValue("cpu.load1", 3)))
        #expect(monitor.historyCharts.map(\.id) == ["cpu", "cpu.load"])
        monitor.stop()
    }

    @Test func onlyTheTotalItemShowsTheDropdownOptions() {
        let monitor = CPUMonitor(reader: FakeCPUReader([]))
        #expect(monitor.settingsView(for: "cpu") != nil)
        #expect(monitor.settingsView(for: "cpu.load") == nil)
    }
}
