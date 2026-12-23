import Foundation
import Testing

@testable import GaugeCore

/// Pins the two process list options every module shares: they are read from, and saved under,
/// the keys the modules have always used.
@Suite @MainActor struct ProcessListPreferencesTests {
    private let name = "test.gauge.ProcessListPreferencesTests.\(UUID().uuidString)"

    /// Runs `body` with an empty store of its own.
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test func readsWhatTheModuleStoredBefore() throws {
        try withDefaults { defaults in
            defaults.set(3, forKey: "cpu.topProcessCount")
            defaults.set(false, forKey: "cpu.groupsProcesses")
            let preferences = ProcessListPreferences(prefix: "cpu", defaults: defaults)
            #expect(preferences.topProcessCount == 3)
            #expect(!preferences.groupsProcesses)
            // Another module's options are its own.
            let memory = ProcessListPreferences(prefix: "memory", defaults: defaults)
            #expect(memory.topProcessCount == 5 && memory.groupsProcesses)
        }
    }

    @Test func aMissingOrUnknownCountReadsAsTheDefault() throws {
        try withDefaults { defaults in
            #expect(ProcessListPreferences(prefix: "cpu", defaultCount: 3, defaults: defaults).topProcessCount == 3)
            defaults.set(7, forKey: "cpu.topProcessCount")
            #expect(ProcessListPreferences(prefix: "cpu", defaults: defaults).topProcessCount == 5)
            #expect(ProcessListPreferences(prefix: "cpu", defaultCount: 3, defaults: defaults).topProcessCount == 3)
        }
    }

    @Test func savesUnderTheModulesKeysAndReportsEachChange() throws {
        try withDefaults { defaults in
            let preferences = ProcessListPreferences(prefix: "battery", defaults: defaults)
            var seen: [Int] = []
            preferences.onChange = { seen.append(preferences.topProcessCount) }
            preferences.topProcessCount = 0
            preferences.groupsProcesses = false
            #expect(defaults.object(forKey: "battery.topProcessCount") as? Int == 0)
            #expect(defaults.object(forKey: "battery.groupsProcesses") as? Bool == false)
            // The new value is readable once onChange runs.
            #expect(seen == [0, 0])
        }
    }

    @Test func aCountThatIsNotOfferedIsIgnored() throws {
        try withDefaults { defaults in
            #expect(ProcessListPreferences.countChoices == [0, 3, 5, 10])
            let preferences = ProcessListPreferences(prefix: "cpu", defaults: defaults)
            preferences.topProcessCount = 10
            var changes = 0
            preferences.onChange = { changes += 1 }
            preferences.topProcessCount = 7
            #expect(preferences.topProcessCount == 10 && changes == 0)
            #expect(defaults.object(forKey: "cpu.topProcessCount") as? Int == 10)
        }
    }
}
