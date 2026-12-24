import Foundation
import GaugeTestSupport
import Testing

@testable import CPUFeature

/// "Group by app" in CPU's options.
@Suite @MainActor struct CPUProcessGroupingTests {
    @Test func switchingWhileOpenListsAnewRightAway() async throws {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = CPUPreferences(defaults: store.defaults)
        let reader = FakeCPUReader([])
        let monitor = CPUMonitor(reader: reader, preferences: preferences)
        #expect(monitor.model.groupsProcesses)
        monitor.detailDidOpen()
        let deadline = ContinuousClock.now + .seconds(10)
        while reader.readCount < 1, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        preferences.processes.groupsProcesses = false
        #expect(!monitor.model.groupsProcesses)
        while reader.readCount < 2, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(reader.includeProcessesRequests == [true, true])
        monitor.detailDidClose()
    }
}
