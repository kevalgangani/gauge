import Foundation
import GaugeTestSupport
import Testing

@testable import CPUFeature

/// Pins the options of 1.7.0: their keys and what they are until changed.
@Suite @MainActor struct CPUPreferencesTests {
    @Test func theyStartAsIn170() {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = CPUPreferences(defaults: store.defaults)
        #expect(!preferences.groupsCoresByKind)
        #expect(preferences.processes.groupsProcesses)
        #expect(preferences.processes.topProcessCount == 5)
    }

    @Test func whatWasSavedBy170IsRead() {
        let store = TestDefaults()
        defer { store.cleanUp() }
        store.defaults.set(true, forKey: "cpu.groupCores")
        store.defaults.set(false, forKey: "cpu.groupsProcesses")
        store.defaults.set(10, forKey: "cpu.topProcessCount")
        let preferences = CPUPreferences(defaults: store.defaults)
        #expect(preferences.groupsCoresByKind)
        #expect(!preferences.processes.groupsProcesses)
        #expect(preferences.processes.topProcessCount == 10)
    }

    @Test func changesAreSavedUnderTheSameKeys() {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = CPUPreferences(defaults: store.defaults)
        preferences.groupsCoresByKind = true
        preferences.processes.groupsProcesses = false
        preferences.processes.topProcessCount = 0
        #expect(store.defaults.object(forKey: "cpu.groupCores") as? Bool == true)
        #expect(store.defaults.object(forKey: "cpu.groupsProcesses") as? Bool == false)
        #expect(store.defaults.object(forKey: "cpu.topProcessCount") as? Int == 0)
    }
}
