import Foundation
import Testing

@testable import CPUFeature

/// "Group by app" in CPU's options.
@Suite @MainActor struct CPUProcessGroupingTests {
    @Test func isOnUntilTurnedOffAndKept() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(CPUPreferences(defaults: defaults).groupsProcesses)
        CPUPreferences(defaults: defaults).groupsProcesses = false
        #expect(defaults.object(forKey: "cpu.groupsProcesses") as? Bool == false)
        #expect(!CPUPreferences(defaults: defaults).groupsProcesses)
    }

    @Test func switchingWhileOpenListsAnewRightAway() async throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = CPUPreferences(defaults: defaults)
        let reader = FakeCPUReader([])
        let monitor = CPUMonitor(reader: reader, preferences: preferences)
        #expect(monitor.model.groupsProcesses)
        monitor.detailDidOpen()
        let deadline = ContinuousClock.now + .seconds(10)
        while reader.readCount < 1, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        preferences.groupsProcesses = false
        #expect(!monitor.model.groupsProcesses)
        while reader.readCount < 2, .now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(reader.includeProcessesRequests == [true, true])
        monitor.detailDidClose()
    }
}
