import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import BatteryFeature

/// When the Energy Use tile is shown and measured, and its options.
@Suite @MainActor struct BatteryEnergyTests {
    private func monitor(
        _ defaults: UserDefaults, reader: FakeEnergyReader = FakeEnergyReader(), hasBattery: Bool = true
    ) -> BatteryMonitor {
        BatteryMonitor(
            reader: FakeBatteryReader([], hasBattery: hasBattery), deviceReader: FakeDeviceBatteryReader(),
            energyReader: reader, settings: SettingsStore(defaults: defaults),
            preferences: BatteryPreferences(defaults: defaults))
    }

    @Test func readsOnlyWhileTheDropdownIsOpen() async throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let reader = FakeEnergyReader([energySnapshot(at: 0, [1: 0]), energySnapshot(at: 1, [1: 2])])
        let monitor = monitor(defaults, reader: reader)
        await monitor.sampleEnergy()
        #expect(reader.readCount == 0)
        monitor.detailDidOpen()
        #expect(await eventually { monitor.energy.status == .ok })
        await monitor.sampleEnergy()
        #expect(monitor.energy.rows.map(\.value) == [2])
        monitor.detailDidClose()
        await monitor.sampleEnergy()
        #expect(reader.readCount == 2)
        #expect(!monitor.energy.isOpen)
    }

    /// The dropdown and a preview of it can be open at once: closing one keeps the other going.
    @Test func theDetailStaysOnUntilItsLastViewCloses() throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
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

    /// Without a battery there is no Battery dropdown, only the devices' own.
    @Test func neverReadsOnAMacWithoutABattery() async throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let monitor = monitor(defaults, hasBattery: false)
        monitor.detailDidOpen()
        #expect(!monitor.energy.isOpen)
        monitor.detailDidClose()
    }

    @Test func aHiddenTileIsNotMeasured() async throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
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
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let monitor = monitor(defaults)
        let view = BatteryDetailView(model: monitor.model, energy: monitor.energy, temperatureUnit: { .celsius })
        monitor.detailDidOpen()
        #expect(monitor.energy.isOpen && view.showsEnergy)
        monitor.preferences.topProcessCount = 0
        #expect(!monitor.energy.isOpen && !view.showsEnergy)
        monitor.preferences.topProcessCount = 10
        #expect(monitor.energy.isOpen && monitor.energy.limit == 10)
        monitor.preferences.groupsProcesses = false
        #expect(!monitor.energy.groupsProcesses)
        monitor.detailDidClose()
    }

    @Test func resumingDropsTheReadingFromBeforeThePause() async throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let reader = FakeEnergyReader([energySnapshot(at: 0, [1: 0]), energySnapshot(at: 600, [1: 6_000])])
        let monitor = monitor(defaults, reader: reader)
        monitor.detailDidOpen()
        #expect(await eventually { monitor.energy.status == .ok })
        monitor.resetBaseline()
        await monitor.sampleEnergy()
        #expect(monitor.energy.rows.isEmpty)
        monitor.detailDidClose()
    }

    /// Someone who saved an order before the tile existed gets it under Power, shown, and what
    /// they had hidden stays hidden.
    @Test func aSavedOrderGetsTheTileAfterPower() throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(["power", "graph", "health", "devices", "apps"], forKey: "dropdown.battery.sections")
        defaults.set(["health"], forKey: "dropdown.battery.hidden")
        let customization = BatteryDropdown.customization(settings: SettingsStore(defaults: defaults))
        #expect(customization.visibleSectionIDs == ["power", "energy", "graph", "devices", "apps"])
    }

    @Test func optionsHaveCPUsDefaultsAndChoices() throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = BatteryPreferences(defaults: defaults)
        #expect(BatteryPreferences.topProcessCountChoices == [0, 3, 5, 10])
        #expect(preferences.topProcessCount == 5 && preferences.groupsProcesses)
        var changes = 0
        preferences.onChange = { changes += 1 }
        preferences.topProcessCount = 4
        #expect(preferences.topProcessCount == 5 && changes == 0)
        preferences.topProcessCount = 3
        preferences.groupsProcesses = false
        #expect(changes == 2)
        #expect(defaults.object(forKey: "battery.topProcessCount") as? Int == 3)
        #expect(defaults.object(forKey: "battery.groupsProcesses") as? Bool == false)
        let reloaded = BatteryPreferences(defaults: defaults)
        #expect(reloaded.topProcessCount == 3 && !reloaded.groupsProcesses)
        defaults.set(7, forKey: "battery.topProcessCount")
        #expect(BatteryPreferences(defaults: defaults).topProcessCount == 5)
    }
}
