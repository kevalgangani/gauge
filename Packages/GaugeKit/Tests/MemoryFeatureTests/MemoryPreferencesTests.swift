import Foundation
import GaugeCore
import Testing

@testable import MemoryFeature

@Suite @MainActor struct MemoryPreferencesTests {
    @Test func preferencesDefaultsAndValidation() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(MemoryPreferences(defaults: defaults).processes.topProcessCount == 5)

        defaults.set(7, forKey: "memory.topProcessCount")
        #expect(MemoryPreferences(defaults: defaults).processes.topProcessCount == 5)
    }

    @Test func everyOptionKeepsItsKeyAndDefault() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = MemoryPreferences(defaults: defaults)
        #expect(!preferences.countsInactiveAsFree)
        #expect(preferences.processes.groupsProcesses)
        preferences.countsInactiveAsFree = true
        preferences.processes.groupsProcesses = false
        #expect(defaults.object(forKey: "memory.inactiveIsFree") as? Bool == true)
        #expect(defaults.object(forKey: "memory.groupsProcesses") as? Bool == false)
        let reloaded = MemoryPreferences(defaults: defaults)
        #expect(reloaded.countsInactiveAsFree && !reloaded.processes.groupsProcesses)
    }

    /// 1.7.0's "App memory" choice is no longer read, and nothing deletes it: going back keeps it.
    @Test func aSavedMemoryMeasureIsLeftAlone() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("resident", forKey: "memory.processMemory")
        let preferences = MemoryPreferences(defaults: defaults)
        preferences.processes.groupsProcesses = false
        #expect(defaults.string(forKey: "memory.processMemory") == "resident")
    }

    @Test func changesPersistUnderTheirKey() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = MemoryPreferences(defaults: defaults)
        preferences.processes.topProcessCount = 0
        #expect(defaults.object(forKey: "memory.topProcessCount") as? Int == 0)
        #expect(MemoryPreferences(defaults: defaults).processes.topProcessCount == 0)
    }

    @Test func rejectsAProcessCountOutsideTheChoices() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = MemoryPreferences(defaults: defaults)
        preferences.processes.topProcessCount = 10
        preferences.processes.topProcessCount = 7
        #expect(preferences.processes.topProcessCount == 10)
        #expect(defaults.object(forKey: "memory.topProcessCount") as? Int == 10)
    }

    @Test func reportsEveryStoredChangeOnce() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = MemoryPreferences(defaults: defaults)
        var changes = 0
        preferences.onChange = { changes += 1 }
        preferences.processes.topProcessCount = 3
        #expect(changes == 1)
        preferences.processes.topProcessCount = 7
        #expect(changes == 1)
        preferences.processes.topProcessCount = 0
        #expect(changes == 2)
    }

    @Test func offersNoneThreeFiveAndTen() {
        #expect(ProcessListPreferences.countChoices == [0, 3, 5, 10])
    }
}
