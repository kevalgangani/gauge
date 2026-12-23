import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

/// Pins how the Combined item's switch, readings, dropdown modules and per-reading looks are
/// saved under `combined.*`.
@Suite @MainActor struct SettingsStoreCombinedTests {
    @Test func entryIDsRoundTrip() {
        let entry = CombinedEntry(templateID: "memory.pages", style: .graph)
        #expect(entry.id == "memory.pages:graph")
        #expect(CombinedEntry(id: entry.id) == entry)
        #expect(CombinedEntry(id: "cpu") == nil)
        #expect(CombinedEntry(id: "cpu:sparkles") == nil)
        #expect(CombinedEntry(id: ":graph") == nil)
    }

    @Test func offWithNoEntriesUntilSet() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        #expect(!s.isCombinedEnabled)
        #expect(s.combinedEntries.isEmpty)
        #expect(s.combinedDropdownModules == nil)
    }

    @Test func persistsTheSwitchEntriesAndModules() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        s.isCombinedEnabled = true
        s.combinedEntries = [
            CombinedEntry(templateID: "cpu", style: .graph), CombinedEntry(templateID: "memory", style: .value),
        ]
        s.combinedDropdownModules = ["memory", "cpu"]
        let reread = SettingsStore(defaults: d)
        #expect(reread.isCombinedEnabled)
        #expect(reread.combinedEntries.map(\.id) == ["cpu:graph", "memory:value"])
        #expect(reread.combinedDropdownModules == ["memory", "cpu"])
        #expect(d.bool(forKey: "combined.enabled"))
        #expect(d.stringArray(forKey: "combined.entries") == ["cpu:graph", "memory:value"])
        #expect(d.stringArray(forKey: "combined.dropdown") == ["memory", "cpu"])
    }

    @Test func dropsUnreadableAndRepeatedEntries() throws {
        let (d, _) = try testDefaults()
        d.set(["cpu:graph", "junk", "cpu:graph", "disk:ring"], forKey: "combined.entries")
        let s = SettingsStore(defaults: d)
        #expect(s.combinedEntries.map(\.id) == ["cpu:graph", "disk:ring"])
    }

    @Test func eachEntryHasItsOwnLook() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        let look = MenuBarAppearance(color: RGBAColor(red: 1, green: 0, blue: 0), graphWidth: .wide)
        s.setCombinedAppearance(look, entryID: "cpu:graph")
        s.setCombinedShowValue(true, entryID: "cpu:graph")
        #expect(s.combinedAppearance(entryID: "cpu:graph") == look)
        #expect(s.combinedShowValue(entryID: "cpu:graph"))
        #expect(s.combinedAppearance(entryID: "cpu:ring") == .standard)
        // The instance of the same item keeps its own look.
        #expect(s.appearance(itemID: "cpu") == .standard)
        #expect(d.string(forKey: "combined.entry.cpu:graph.color") == "#FF0000FF")
        s.removeCombinedEntrySettings(entryID: "cpu:graph")
        #expect(s.combinedAppearance(entryID: "cpu:graph") == .standard)
        #expect(!s.combinedShowValue(entryID: "cpu:graph"))
    }
}
