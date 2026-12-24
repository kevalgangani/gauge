import GaugeCore
import GaugeTestSupport
import SystemKit
import Testing

@testable import MemoryFeature

/// The picture of the dropdown in Settings reads the processes once.
@Suite @MainActor struct MemoryPreviewTests {
    private let store = TestDefaults()

    private func samples(_ count: Int, of monitor: MemoryMonitor, _ reader: FakeMemoryReader) async {
        let target = reader.readCount + count
        while reader.readCount < target {
            await monitor.model.sample()
            await Task.yield()
        }
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test func thePictureReadsTheProcessesOnceAndAgainForAnOption() async {
        let reader = FakeMemoryReader((1...500).map { .success(memorySnapshot(at: $0)) })
        let preferences = MemoryPreferences(defaults: store.defaults)
        let monitor = MemoryMonitor(reader: reader, preferences: preferences)
        monitor.previewDidOpen()
        await samples(3, of: monitor, reader)
        #expect(monitor.model.hasProcessSample)
        #expect(reader.includeProcessesRequests.first == true)
        #expect(reader.includeProcessesRequests.dropFirst().allSatisfy { !$0 })
        let before = reader.readCount
        preferences.processes.groupsProcesses.toggle()
        await samples(3, of: monitor, reader)
        #expect(reader.includeProcessesRequests.dropFirst(before).contains(true))
        #expect(reader.includeProcessesRequests.last == false)
        monitor.previewDidClose()
        #expect(!monitor.model.includeProcesses)
    }

    /// A dropdown can open beside the picture while a read without processes is on its way. That read
    /// must not empty the list the picture has.
    @Test func aDropdownBesideThePictureKeepsItsListUntilItHasItsOwn() async {
        let footprint = [ProcessMemoryFootprint(pid: 7, name: "busy", bytes: 1 << 30)]
        let model = MemoryModel(
            reader: FakeMemoryReader([
                .success(memorySnapshot(processes: footprint, at: 1)), .success(memorySnapshot(at: 2)),
                .success(memorySnapshot(processes: footprint, at: 3)),
            ]))
        model.processReading.openPreview()
        model.includeProcesses = true
        await model.sample()
        #expect(!model.topProcesses.isEmpty)
        let inFlight = Task { await model.sample() }
        // It has asked for no processes and waits for its read.
        await Task.yield()
        model.processReading.openDetail()
        await inFlight.value
        #expect(model.hasProcessSample && !model.topProcesses.isEmpty)
    }
}
