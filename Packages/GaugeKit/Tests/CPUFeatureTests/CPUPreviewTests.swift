import GaugeCore
import GaugeTestSupport
import Testing

@testable import CPUFeature

/// The picture of the dropdown in Settings reads the processes once: they cost much, and the window
/// may stay open for long.
@Suite @MainActor struct CPUPreviewTests {
    private let store = TestDefaults()

    private func monitor() -> (CPUMonitor, FakeCPUReader) {
        let reader = FakeCPUReader((1...500).map { .success(snapshot(busy: $0 * 10, idle: $0 * 30, at: Int($0))) })
        return (CPUMonitor(reader: reader, preferences: CPUPreferences(defaults: store.defaults)), reader)
    }

    /// Samples until `count` more reads have been made. One asked for while another runs, such as
    /// the one that opening starts, is taken after it.
    private func samples(_ count: Int, of monitor: CPUMonitor, _ reader: FakeCPUReader) async {
        let target = reader.readCount + count
        while reader.readCount < target {
            await monitor.model.sample()
            await Task.yield()
        }
        // Whatever still runs has recorded what it read.
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test func thePictureReadsTheProcessesUntilItHasOneList() async {
        let (monitor, reader) = monitor()
        monitor.previewDidOpen()
        await samples(4, of: monitor, reader)
        #expect(monitor.model.hasProcessSample && monitor.model.processReading.holdsList)
        // A baseline and the list; the other values are read on.
        #expect(reader.includeProcessesRequests.prefix(2) == [true, true])
        #expect(reader.includeProcessesRequests.dropFirst(2).allSatisfy { !$0 })
        #expect(monitor.model.load != nil)
    }

    @Test func anOptionOfTheListReadsItAgain() async {
        let (monitor, reader) = monitor()
        monitor.previewDidOpen()
        await samples(3, of: monitor, reader)
        let before = reader.readCount
        monitor.preferences.processes.topProcessCount = 10
        #expect(!monitor.model.processReading.holdsList)
        await samples(3, of: monitor, reader)
        #expect(monitor.model.processReading.holdsList)
        #expect(reader.includeProcessesRequests.dropFirst(before).contains(true))
        #expect(reader.includeProcessesRequests.last == false)
    }

    @Test func anOpenDropdownStaysLiveAndThePictureHoldsAgainAfterIt() async {
        let (monitor, reader) = monitor()
        monitor.previewDidOpen()
        monitor.detailDidOpen()
        await samples(4, of: monitor, reader)
        #expect(reader.includeProcessesRequests.allSatisfy { $0 })
        monitor.detailDidClose()
        await samples(3, of: monitor, reader)
        #expect(reader.includeProcessesRequests.last == false)
        monitor.previewDidClose()
        #expect(!monitor.model.includeProcesses)
    }
}
