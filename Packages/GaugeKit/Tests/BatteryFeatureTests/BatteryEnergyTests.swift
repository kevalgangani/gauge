import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import BatteryFeature

/// When the Energy Use tile is shown and measured, and its options.
@Suite @MainActor struct BatteryEnergyTests {
    private func monitor(
        _ defaults: UserDefaults, reader: FakeEnergyReader = FakeEnergyReader(), hasBattery: Bool = true
    ) -> BatteryMonitor {
        BatteryMonitor(
            reader: FakeBatteryReader([], hasBattery: hasBattery),
            energyReader: reader, settings: SettingsStore(defaults: defaults),
            preferences: BatteryPreferences(defaults: defaults))
    }

    @Test func readsOnlyWhileTheDropdownIsOpen() async throws {
        let (defaults, _) = try testDefaults()
        let reader = FakeEnergyReader([energySnapshot(at: 0, [1: 0]), energySnapshot(at: 1, [1: 2])])
        let monitor = monitor(defaults, reader: reader)
        await monitor.sampleEnergy()
        #expect(reader.readCount == 0)
        monitor.detailDidOpen()
        #expect(await waitUntil { monitor.energy.status == .ok })
        await monitor.sampleEnergy()
        #expect(monitor.energy.rows.map(\.value) == [2])
        monitor.detailDidClose()
        await monitor.sampleEnergy()
        #expect(reader.readCount == 2)
        #expect(!monitor.energy.isOpen)
    }

    /// The dropdown and a preview of it can be open at once: closing one keeps the other going.
    @Test func theDetailStaysOnUntilItsLastViewCloses() throws {
        let (defaults, _) = try testDefaults()
        let monitor = monitor(defaults)
        monitor.detailDidOpen()
        monitor.detailDidOpen()
        monitor.detailDidClose()
        #expect(monitor.isDetailOpen && monitor.energy.isOpen)
        monitor.detailDidClose()
        #expect(!monitor.isDetailOpen && !monitor.energy.isOpen)
        // A close without an open doesn't swallow the next open.
        monitor.detailDidClose()
        monitor.detailDidOpen()
        #expect(monitor.isDetailOpen && monitor.energy.isOpen)
        monitor.detailDidClose()
    }

    /// Opening beside the picture reads afresh: a spinner shows, never an empty list.
    @Test func aDropdownBesideThePictureNeverListsNothing() async throws {
        let (defaults, _) = try testDefaults()
        let reader = FakeEnergyReader([
            energySnapshot(at: 0, [1: 0]), energySnapshot(at: 1, [1: 2]), energySnapshot(at: 2, [1: 4]),
            energySnapshot(at: 3, [1: 6]),
        ])
        let monitor = monitor(defaults, reader: reader)
        monitor.previewDidOpen()
        #expect(await waitUntil { monitor.energy.hasSample && !monitor.energy.isOpen })
        monitor.detailDidOpen()
        #expect(!monitor.energy.rows.isEmpty && monitor.energy.loadState != .unavailable)
        #expect(await waitUntil { monitor.energy.hasSample })
        #expect(!monitor.energy.rows.isEmpty)
        monitor.detailDidClose()
        monitor.previewDidClose()
    }

    @Test func anOptionOfTheListReadsThePictureItsListAgain() async throws {
        let (defaults, _) = try testDefaults()
        let reader = FakeEnergyReader((0...3).map { energySnapshot(at: Double($0), [1: Double($0) * 2]) })
        let monitor = monitor(defaults, reader: reader)
        monitor.previewDidOpen()
        #expect(await waitUntil { monitor.energy.hasSample && !monitor.energy.isOpen })
        monitor.preferences.processes.groupsProcesses.toggle()
        #expect(monitor.energy.isOpen && !monitor.energy.rows.isEmpty)
        #expect(await waitUntil { !monitor.energy.isOpen })
        #expect(reader.readCount == 4)
        monitor.previewDidClose()
    }

    /// Without a battery there is no Battery dropdown, only the devices' own.
    @Test func neverReadsOnAMacWithoutABattery() async throws {
        let (defaults, _) = try testDefaults()
        let monitor = monitor(defaults, hasBattery: false)
        monitor.detailDidOpen()
        #expect(!monitor.energy.isOpen)
        monitor.detailDidClose()
    }

    @Test func aHiddenTileIsNotMeasured() async throws {
        let (defaults, _) = try testDefaults()
        let monitor = monitor(defaults)
        let customization = try #require(monitor.dropdownCustomization)
        customization.setShown(false, sectionID: "energy")
        monitor.detailDidOpen()
        #expect(!monitor.energy.isOpen)
        // Shown again while the dropdown is open: the next tick picks it up.
        customization.setShown(true, sectionID: "energy")
        await monitor.sampleEnergy()
        #expect(monitor.energy.isOpen)
        monitor.detailDidClose()
    }

    @Test func noneHidesTheTileAndStopsReading() throws {
        let (defaults, _) = try testDefaults()
        let monitor = monitor(defaults)
        let showsEnergy = { monitor.dropdownCustomization?.presentSections.contains("energy") }
        monitor.detailDidOpen()
        #expect(monitor.energy.isOpen && showsEnergy() == true)
        monitor.preferences.processes.topProcessCount = 0
        #expect(!monitor.energy.isOpen && showsEnergy() == false)
        monitor.preferences.processes.topProcessCount = 10
        #expect(monitor.energy.isOpen && monitor.energy.limit == 10)
        monitor.preferences.processes.groupsProcesses = false
        #expect(!monitor.energy.groupsProcesses)
        monitor.detailDidClose()
    }

    @Test func resumingDropsTheReadingFromBeforeThePause() async throws {
        let (defaults, _) = try testDefaults()
        let reader = FakeEnergyReader([energySnapshot(at: 0, [1: 0]), energySnapshot(at: 600, [1: 6_000])])
        let monitor = monitor(defaults, reader: reader)
        monitor.detailDidOpen()
        #expect(await waitUntil { monitor.energy.status == .ok })
        monitor.resetBaseline()
        await monitor.sampleEnergy()
        #expect(monitor.energy.rows.isEmpty)
        monitor.detailDidClose()
    }

    /// Someone who saved an order before the tile existed gets it under Power, shown, and what
    /// they had hidden stays hidden.
    @Test func aSavedOrderGetsTheTileAfterPower() throws {
        let (defaults, _) = try testDefaults()
        defaults.set(["power", "graph", "health", "devices", "apps"], forKey: "dropdown.battery.sections")
        defaults.set(["health"], forKey: "dropdown.battery.hidden")
        let customization = BatteryDropdown.customization(
            settings: SettingsStore(defaults: defaults), preferences: BatteryPreferences(defaults: defaults))
        #expect(customization.visibleSectionIDs == ["overview", "power", "energy", "graph", "devices", "apps"])
    }

    /// The keys and defaults 1.7.0 had, now through the list options every module shares.
    @Test func theOptionsKeepTheirKeysAndDefaults() throws {
        let (defaults, _) = try testDefaults()
        let processes = BatteryPreferences(defaults: defaults).processes
        #expect(processes.topProcessCount == 5 && processes.groupsProcesses)
        processes.topProcessCount = 3
        processes.groupsProcesses = false
        #expect(defaults.object(forKey: "battery.topProcessCount") as? Int == 3)
        #expect(defaults.object(forKey: "battery.groupsProcesses") as? Bool == false)
        let reloaded = BatteryPreferences(defaults: defaults).processes
        #expect(reloaded.topProcessCount == 3 && !reloaded.groupsProcesses)
    }
}
