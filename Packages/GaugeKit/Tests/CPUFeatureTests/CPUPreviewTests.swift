import GaugeCore
import GaugeTestSupport
import SystemKit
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

    @Test func movingASectionReadsNothingAgain() async throws {
        let (monitor, reader) = monitor()
        monitor.previewDidOpen()
        await samples(3, of: monitor, reader)
        let customization = try #require(monitor.dropdownCustomization)
        customization.setOrder(customization.visibleSectionIDs.reversed())
        #expect(monitor.model.processReading.holdsList)
        customization.resetToStandard()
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

    /// A dropdown can open beside the picture, when the picture has its list and reads none. The first
    /// read after that has no earlier one with processes to be compared with, and lists nothing: it must
    /// not take the place of the list, or the dropdown says "No processes to show".
    @Test func aDropdownBesideThePictureKeepsItsListUntilItHasItsOwn() async {
        func reading(_ second: Int, processes: Bool) -> Result<CPUSnapshot, any Error> {
            let busy = [ProcessCPUTime(pid: 7, startedAt: 1, name: "busy", cpuTimeNanos: UInt64(second) * 500_000_000)]
            return .success(
                snapshot(
                    busy: UInt32(second), idle: UInt32(second), processes: processes ? busy : [], at: second))
        }
        let model = CPUModel(
            reader: FakeCPUReader([
                reading(1, processes: true), reading(2, processes: true), reading(3, processes: false),
                reading(4, processes: true), reading(5, processes: true),
            ]))
        model.processReading.openPreview()
        model.includeProcesses = true
        for _ in 1...3 { await model.sample() }
        #expect(!model.topProcesses.isEmpty)
        model.processReading.openDetail()
        await model.sample()
        #expect(model.hasProcessSample && !model.topProcesses.isEmpty)
        await model.sample()
        #expect(model.topProcesses.map(\.value) == [0.5])
    }
}
