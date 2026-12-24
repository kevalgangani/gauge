import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Combined's readings of what isn't here now, with the app's real modules and the settings of 1.7.0: a
/// disk that isn't connected, a module that is off, and an item nobody knows.
@MainActor
@Suite(.serialized)
struct CombinedReadingsThatAreAwayTests {
    private static let disk = "disk.volume.1A2B3C4D:bar"
    private static let entries = ["cpu:graph", disk, "network:value", "gone.for.good:value", "memory:ring"]

    private func modules() throws -> StandInModules {
        var saved = try SavedSettings.from170()
        saved["module.cpu.enabled"] = true
        saved["module.network.enabled"] = false
        saved["combined.entries"] = Self.entries
        saved["combined.entry.\(Self.disk).color"] = "#00FF00FF"
        return StandInModules(saved: saved)
    }

    private func saved(_ modules: StandInModules) -> [String]? {
        modules.store.defaults.stringArray(forKey: "combined.entries")
    }

    @Test func theyAreListedOrLeftOutAsIn170() throws {
        let modules = try modules()
        let combined = modules.model.combined
        #expect(combined.readings.map(\.entryID) == ["cpu:graph", Self.disk, "memory:ring"])
        #expect(combined.readings.map(\.isPresent) == [true, false, true])
        #expect(combined.labelEntries.map(\.id) == ["cpu:graph", "memory:ring"])
        #expect(combined.hasReadingsOfModulesThatAreOff)
        #expect(saved(modules) == Self.entries)
    }

    @Test func changingTheOthersKeepsThemInTheirPlaces() throws {
        let modules = try modules()
        let combined = modules.model.combined
        let first = try #require(combined.readings.first)
        combined.moveReading(first.id, to: 2)
        #expect(saved(modules) == [Self.disk, "memory:ring", "network:value", "gone.for.good:value", "cpu:graph"])
        combined.remove(try #require(combined.readings.last))
        #expect(saved(modules) == [Self.disk, "memory:ring", "network:value", "gone.for.good:value"])
        modules.settings.setModuleEnabled(true, "network")
        combined.reload()
        #expect(combined.readings.map(\.entryID) == [Self.disk, "memory:ring", "network:value"])
    }

    /// It can be drawn in another style and be taken out while it is away.
    @Test func theDiskItselfCanBeChangedAndRemoved() throws {
        let modules = try modules()
        let combined = modules.model.combined
        let disk = try #require(combined.readings.first { !$0.isPresent })
        let ring = try #require(disk.choices.all.first { $0.style == .ring })
        combined.setChoice(ring, of: disk)
        #expect(saved(modules)?[1] == "disk.volume.1A2B3C4D:ring")
        func color(_ style: String) -> String? {
            modules.store.defaults.string(forKey: "combined.entry.disk.volume.1A2B3C4D:\(style).color")
        }
        #expect(color("ring") == "#00FF00FF" && color("bar") == nil)
        combined.remove(try #require(combined.readings.first { !$0.isPresent }))
        #expect(saved(modules) == ["cpu:graph", "network:value", "gone.for.good:value", "memory:ring"])
        #expect(color("ring") == nil)
    }
}
