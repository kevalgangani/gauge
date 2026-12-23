import Foundation
import Testing

@testable import MemoryFeature
@testable import SystemKit

/// "Group by app" in Memory's options.
@Suite @MainActor struct MemoryProcessGroupingTests {
    @Test func isOnUntilTurnedOffAndKept() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(MemoryPreferences(defaults: defaults).groupsProcesses)
        MemoryPreferences(defaults: defaults).groupsProcesses = false
        #expect(defaults.object(forKey: "memory.groupsProcesses") as? Bool == false)
        #expect(!MemoryPreferences(defaults: defaults).groupsProcesses)
    }

    @Test func switchingWhileOpenListsAnewRightAway() async throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = MemoryPreferences(defaults: defaults)
        let reader = FakeMemoryReader([])
        let monitor = MemoryMonitor(reader: reader, preferences: preferences)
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

    /// Two helpers of an app that together outrank a larger process, by either measure.
    @Test func anAppsProcessesAreAddedUpBeforeRankingAndCutting() {
        let app = "/Applications/App.app"
        func process(_ pid: Int32) -> ProcessOwners.Process {
            .init(identity: ProcessIdentity(pid: pid, startedAt: 1), executablePath: nil, appPath: app, mayQuit: true)
        }
        let owners = ProcessOwners(
            processes: [1: process(1), 2: process(2)],
            apps: [app: .init(name: "App", mainPIDs: [1], showTargets: [], quitTargets: [])])
        let footprints = [
            ProcessMemoryFootprint(pid: 1, name: "App", bytes: 300, residentBytes: 10),
            ProcessMemoryFootprint(pid: 2, name: "App Helper", bytes: 300, residentBytes: 20),
            ProcessMemoryFootprint(pid: 3, name: "node", bytes: 400, residentBytes: 25),
        ]
        func top(_ groupsByApp: Bool, _ measure: ProcessMemory) -> [String] {
            topProcesses(footprints, owners: owners, groupsByApp: groupsByApp, limit: 1, by: measure)
                .map(\.subject.name)
        }
        #expect(top(true, .footprint) == ["App"])
        #expect(top(true, .resident) == ["App"])
        #expect(top(false, .footprint) == ["node"])
        #expect(
            topProcesses(footprints, owners: owners, groupsByApp: true, limit: 1).map(\.value)
                == [ProcessMemoryAmount(footprint: 600, resident: 30)])
    }
}
