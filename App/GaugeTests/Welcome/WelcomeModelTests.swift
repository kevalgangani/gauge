import GaugeCore
import GaugeFeatures
import GaugeUI
import Testing

@testable import Gauge

/// Pins the Welcome window's cards: which it lists, what they start as, and that nothing happens before
/// Continue.
@MainActor
@Suite(.serialized)
final class WelcomeModelTests: WelcomeTestCase {
    // MARK: Cards

    @Test func listsEveryModuleInTheSidebarsOrderThenCombined() {
        #expect(makeModel().rows.map(\.id) == SettingsModel.sidebarOrder + ["combined"])
        #expect(WelcomeItem.all.map(\.id) == SettingsModel.sidebarOrder + ["combined"])
    }

    /// As in 1.7.0; what is new is off.
    @Test func firstLaunchTurnsOnCPUMemoryAndTemperatureOnly() {
        let model = makeModel()
        #expect(on(model) == ["cpu", "memory", "sensors"])
        #expect(model.launchAtLogin)
    }

    @Test func firstLaunchKeepsAChoiceAlreadySaved() {
        settings.setEnabled(true, itemID: "disk")
        settings.setEnabled(false, itemID: "cpu")
        #expect(on(makeModel()) == ["memory", "disk", "sensors"])
    }

    @Test func batteryIsLeftOutOnAMacWithoutABattery() {
        let model = makeModel(modules(with: WelcomeFeature<BatteryWelcomeID>(["battery": true], isAvailable: false)))
        #expect(!model.rows.map(\.id).contains("battery"))
    }

    /// Its name and colour come from the module, even where that can't run.
    @Test func aModuleThatCannotBeReadIsListedAndStaysOff() throws {
        let model = makeModel(modules(with: WelcomeFeature<SensorsWelcomeID>([:], isAvailable: false)))
        let sensors = try row(model, "sensors")
        #expect(!sensors.isAvailable)
        #expect(String(localized: sensors.subtitle) == "Not available on this Mac")
        #expect(sensors.appearance.tint == WelcomeFeature<SensorsWelcomeID>.tint)
        // Temperature is on by default, but not where it can't be read.
        #expect(!model.isOn(sensors))
        model.setOn(true, sensors)
        #expect(!model.isOn(sensors))
    }

    /// Each card names the module that really has its item; only hardware can be missing.
    @Test func everyItemNamesItsModule() {
        let owners = Dictionary(
            uniqueKeysWithValues: FeatureRegistry.makeAll(migrating: defaults).flatMap { feature in
                feature.menuBarItems.map { ($0.id, feature.featureID) }
            })
        for item in WelcomeItem.all {
            guard case .item(let id) = item.shows else { continue }
            guard let owner = owners[id] else {
                #expect(["temperature", "battery"].contains(id), "\(id) is missing")
                continue
            }
            #expect(item.id == owner, "\(id)")
        }
    }

    @Test func overrideMakesAModuleUnavailableAndHidesTheBattery() throws {
        let model = makeModel(hiding: ["cpu.gpu", "battery"])
        #expect(try !row(model, "gpu").isAvailable)
        #expect(!model.rows.map(\.id).contains("battery"))
        #expect(!model.instances.map(\.id).contains("battery"))
        // One of two items is enough.
        #expect(try row(makeModel(hiding: ["temperature"]), "sensors").isAvailable)
    }

    /// Not every Mac has fans.
    @Test func withoutFansTheSensorsCardDoesNotPromiseThem() throws {
        let model = makeModel(modules(with: WelcomeFeature<SensorsWelcomeID>(["temperature": true])))
        #expect(try String(localized: row(model, "sensors").subtitle) == "Hottest sensor")
        #expect(try String(localized: row(makeModel(), "sensors").subtitle) == "Hottest sensor and fans")
    }

    // MARK: Bluetooth

    /// Without a device there is nothing to turn on. One that is found while the window is open can be.
    @Test(arguments: [true, false]) func bluetoothWaitsForADevice(isModuleOn: Bool) throws {
        settings.setModuleEnabled(isModuleOn, "bluetooth")
        let bluetooth = WelcomeFeature<BluetoothWelcomeID>([:])
        let model = makeModel(modules(with: bluetooth))
        #expect(try !row(model, "bluetooth").isAvailable)
        #expect(try String(localized: row(model, "bluetooth").subtitle) == "No device connected yet")
        model.start()
        // It looks for them, also with the module off.
        #expect(bluetooth.openDetails == 1)
        bluetooth.items = ["battery.device.a": false, "battery.device.b": false]
        bluetooth.absent = ["battery.device.b"]
        settingsModel?.refreshEntries()
        #expect(try String(localized: row(model, "bluetooth").subtitle) == "AirPods, mouse, keyboard")
        #expect(try !model.isOn(row(model, "bluetooth")))
        model.setOn(true, try row(model, "bluetooth"))
        #expect(model.finish())
        model.stop()
        #expect(bluetooth.openDetails == 0)
        #expect(settings.isModuleEnabled("bluetooth"))
        // Those that are connected.
        #expect(settings.isEnabled(itemID: "battery.device.a", default: false))
        #expect(!settings.isEnabled(itemID: "battery.device.b", default: false))
    }

    /// Bluetooth remembers up to 32 devices that were connected once.
    @Test func devicesThatAreNotConnectedAreNeverChosen() throws {
        let bluetooth = WelcomeFeature<BluetoothWelcomeID>(["battery.device.a": false, "battery.device.b": false])
        bluetooth.absent = ["battery.device.a", "battery.device.b"]
        let model = makeModel(modules(with: bluetooth))
        #expect(try !row(model, "bluetooth").isAvailable)
        model.setOn(true, try row(model, "bluetooth"))
        #expect(model.finish())
        for id in ["battery.device.a", "battery.device.b"] {
            #expect(!settings.isEnabled(itemID: id, default: false), "\(id)")
        }
        // One in the menu bar already can still be turned off.
        settings.setEnabled(true, itemID: "battery.device.a")
        let again = makeModel(modules(with: bluetooth))
        #expect(try again.isOn(row(again, "bluetooth")))
    }

    // MARK: Before Continue

    /// A mouse or AirPods that Welcome's own look for devices finds must not fill the menu bar with the
    /// modules' defaults: Network and Battery, which Welcome shows as off, would be among them.
    @Test func nothingIsInTheMenuBarBeforeContinue() throws {
        let bluetooth = WelcomeFeature<BluetoothWelcomeID>([:])
        let network = WelcomeFeature<NetworkWelcomeID>(["network": true])
        let model = makeModel(modules(with: bluetooth).map { $0.featureID == "network" ? network : $0 })
        var heard = 0
        controller?.onItemsChange = { [weak self] in
            heard += 1
            self?.settingsModel?.refreshEntries()
        }
        model.start()
        bluetooth.items = ["battery.device.a": false]
        bluetooth.reportItems()
        #expect(controller?.displayedItemIDs == [])
        #expect(controller?.entries.isEmpty == true)
        // Welcome hears of it all the same.
        #expect(heard == 1)
        #expect(try row(model, "bluetooth").isAvailable)
        // What isn't chosen doesn't run either.
        #expect(!network.isRunning)

        // ⌘, opens Settings behind Welcome. What is changed there is saved, and shown with the rest.
        settingsModel?.temperatureUnit = .fahrenheit
        settingsModel?.addSpacer()
        #expect(controller?.displayedItemIDs == [])
        #expect(controller?.entries.isEmpty == true)
        #expect(!network.isRunning)

        #expect(model.finish())
        model.stop()
        #expect(controller?.displayedItemIDs == ["cpu", "memory", "temperature", "spacer"])
        // From now on a new item goes where it belongs at once.
        settings.setEnabled(true, itemID: "battery.device.a")
        bluetooth.reportItems()
        #expect(controller?.displayedItemIDs == ["cpu", "memory", "temperature", "spacer", "battery.device.a"])
    }

    /// Settings can turn something on meanwhile that works without the menu bar, such as an alert.
    @Test func whatSettingsTurnsOnBehindWelcomeRunsAtOnce() {
        let memory = WelcomeFeature<MemoryPageID>(["memory": true])
        _ = makeModel(modules(with: memory))
        #expect(!memory.isRunning)
        settingsModel?.combined.setEnabled(true)
        #expect(memory.isRunning)
        #expect(controller?.displayedItemIDs == [])
    }
}
