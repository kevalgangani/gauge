import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SystemKit
import Testing
import os

@testable import GPUFeature

@Suite @MainActor struct GPUMonitorTests {
    private func monitor(_ reader: FakeGPUReader, retryDelays: [Duration] = []) -> GPUMonitor {
        let store = TestDefaults()
        defer { store.cleanUp() }
        return GPUMonitor(
            reader: reader, settings: SettingsStore(defaults: store.defaults), retryDelays: retryDelays,
            wait: { _ in })
    }

    @Test func isAvailableOnlyWithAGPUThatReportsStatistics() {
        let none = monitor(FakeGPUReader(nil))
        #expect(!none.isAvailable)
        #expect(none.menuBarItems.isEmpty)
        #expect(none.historyCharts.isEmpty)

        let found = monitor(FakeGPUReader(gpu(0)))
        #expect(found.isAvailable)
        #expect(found.menuBarItems.map(\.id) == ["cpu.gpu"])
        #expect(found.historyCharts.map(\.id) == ["cpu.gpu"])
    }

    /// A first read that fails for a moment doesn't hide the GPU for the whole session.
    @Test func aGPUThatAnswersLaterIsReported() async {
        let reader = FakeGPUReader(nil)
        let monitor = monitor(reader, retryDelays: [.seconds(1), .seconds(2), .seconds(3)])
        var changes = 0
        reader.statistics = gpu(0.1)
        #expect(!monitor.isAvailable)
        monitor.observeMenuBarItems { changes += 1 }
        await monitor.recheck?.value
        #expect(monitor.isAvailable)
        #expect(changes == 1)
        // The first read, then one more that answered.
        #expect(reader.readCount == 2)
    }

    @Test func aMacWithoutAReadableGPUIsAskedOnlyAFewTimes() async {
        let reader = FakeGPUReader(nil)
        let monitor = monitor(reader, retryDelays: [.seconds(1), .seconds(2), .seconds(3)])
        var changes = 0
        monitor.observeMenuBarItems { changes += 1 }
        await monitor.recheck?.value
        #expect(reader.readCount == 4)
        #expect(changes == 0)
        #expect(!monitor.isAvailable)
    }

    @Test func theRetriesWaitLongerEachTime() async {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let delays = OSAllocatedUnfairLock(initialState: [Duration]())
        let monitor = GPUMonitor(
            reader: FakeGPUReader(nil), settings: SettingsStore(defaults: store.defaults),
            wait: { delay in delays.withLock { $0.append(delay) } })
        monitor.observeMenuBarItems {}
        await monitor.recheck?.value
        #expect(delays.withLock { $0 } == [.seconds(5), .seconds(30), .seconds(60), .seconds(300), .seconds(900)])
    }

    /// Stopped, it isn't read any more, so CPU's GPU line mustn't open on an old percentage.
    @Test func stoppingClearsTheLastValue() async {
        let monitor = monitor(FakeGPUReader(gpu(0.4)))
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        await monitor.model.sample()
        #expect(monitor.relatedValue != nil)
        monitor.stop()
        #expect(monitor.relatedValue == nil)
        #expect(monitor.model.loadState == .loading)
    }

    @Test func aGPUFoundAtOnceIsNotAskedAgain() {
        let monitor = monitor(FakeGPUReader(gpu(0)), retryDelays: [.seconds(1)])
        monitor.observeMenuBarItems {}
        #expect(monitor.recheck == nil)
    }

    @Test func itemIsOffByDefaultAndOffersEveryStyle() throws {
        let monitor = monitor(FakeGPUReader(gpu(0)))
        let item = try #require(monitor.menuBarItems.first)
        #expect(item.id == "cpu.gpu")
        #expect(!item.defaultEnabled)
        #expect(item.symbolName == "gauge.gpu")
        #expect(item.supportedStyles == [.value, .labelValue, .graph, .histogram, .ring, .bar])
        #expect(String(localized: item.title) == "GPU")
        #expect(String(localized: item.caption) == "GPU")
        let rule = try #require(item.warningRule)
        #expect(rule.comparison == .above)
        #expect(rule.range == 0.5...1)
        #expect(rule.defaultThreshold == 0.9)
        #expect(!rule.defaultEnabled)
        #expect(monitor.settingsView == nil)
    }

    @Test func readingShowsThePercentAndHistory() async {
        let reader = FakeGPUReader(gpu(0.1))
        let model = GPUModel(reader: reader)
        #expect(GPUMonitor.reading(model).valueText == nil)
        await model.sample()
        reader.statistics = gpu(0.23)
        await model.sample()
        let reading = GPUMonitor.reading(model)
        #expect(reading.valueText == Formatters.percent(0.23))
        #expect(reading.fraction == 0.23)
        #expect(reading.history == [0.1, 0.23])
        #expect(reading.historyRange == 0...1)
        #expect(reading.warningValue == 0.23)
    }

    /// A failed read doesn't leave the last utilisation showing as if current.
    @Test func aFailedReadClearsTheLastValue() async {
        let reader = FakeGPUReader(gpu(0.2))
        let model = GPUModel(reader: reader)
        await model.sample()
        reader.statistics = nil
        await model.sample()
        #expect(model.statistics == nil)
        #expect(model.status == .unavailable)
        #expect(model.history.elements == [0.2])
    }

    @Test func aReadStillRunningWhenClearedIsDropped() async {
        let hold = DispatchSemaphore(value: 0)
        let reader = FakeGPUReader(gpu(0.5), hold: hold)
        let model = GPUModel(reader: reader)
        let sample = Task { await model.sample() }
        while reader.readCount == 0 { await Task.yield() }
        model.clear()
        hold.signal()
        await sample.value
        #expect(model.statistics == nil)
        #expect(model.history.elements.isEmpty)
        #expect(model.status == .stale)
    }

    @Test func historyIsKeptFor600Samples() async {
        let model = GPUModel(reader: FakeGPUReader(gpu(0.2)))
        for _ in 0..<601 { await model.sample() }
        #expect(model.history.count == 600)
        #expect(GPUMonitor.reading(model).history.count == 300)
    }

    @Test func historyRecordsUtilizationOncePerSampleWhileRunning() async {
        let monitor = monitor(FakeGPUReader(gpu(0.4)))
        #expect(monitor.historyValues().isEmpty)
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        await monitor.model.sample()
        #expect(monitor.historyValues() == [HistoryValue("cpu.gpu", 0.4)])
        #expect(monitor.historyValues().isEmpty)
        monitor.stop()
        await monitor.model.sample()
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func relatedValueIsTheUtilization() async {
        let monitor = monitor(FakeGPUReader(gpu(0.17)))
        #expect(monitor.relatedValue == nil)
        await monitor.model.sample()
        #expect(monitor.relatedValue == Formatters.percent(0.17))
    }

    @Test func historyChartMatchesSpec() throws {
        let spec = try #require(monitor(FakeGPUReader(gpu(0))).historyCharts.first)
        #expect(spec.id == "cpu.gpu")
        #expect(String(localized: spec.title) == "GPU")
        #expect(spec.scale == .fixed(0...1))
        #expect(spec.seriesKeys == ["cpu.gpu"])
        #expect(spec.lines.map(\.color) == [GaugeColor.gpu])
        #expect(spec.format(0.5) == Formatters.percent(0.5))
    }

    @Test func theDropdownHasItsSectionsAndOneColour() {
        #expect(GPUDropdown.sections.map(\.id) == ["overview", "graph", "details", "apps"])
        #expect(GPUDropdown.colorWells.map(\.id) == ["gpu", DropdownColorWell.sectionTitles.id])
        #expect(monitor(FakeGPUReader(gpu(0))).menuItems.map(\.id) == ["activityMonitor"])
        #expect(DropdownMenuItem.activityMonitorBundleID == "com.apple.ActivityMonitor")
    }

    @Test func contextNamesTheGPUAndItsCores() {
        #expect(GPUDetailView.context(for: gpu(0)) == "Apple M4 Max · 32 cores")
        #expect(GPUDetailView.context(for: gpu(0, cores: 1)) == "Apple M4 Max · 1 core")
        #expect(GPUDetailView.context(for: gpu(0, cores: nil)) == "Apple M4 Max")
        #expect(GPUDetailView.context(for: gpu(0, model: nil)) == "32 cores")
        #expect(GPUDetailView.context(for: gpu(0, model: nil, cores: 1)) == "1 core")
        #expect(GPUDetailView.context(for: gpu(0, model: nil, cores: nil)) == nil)
        #expect(GPUDetailView.context(for: nil) == nil)
    }
}
