import Foundation
import GaugeCore
import GaugeFeatures
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Welcome window's choices: which rows it lists, what they start as, and what
/// Continue writes.
@MainActor
@Suite(.serialized)
final class WelcomeModelTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let loginItem = FakeLoginItem()

    init() {
        settings = SettingsStore(defaults: defaults)
    }

    /// The modules in the order the app registers them.
    private static let everyModule: [any Feature] = [
        WelcomeFeature<CPUPageID>(["cpu": true, "cpu.cores": false]), WelcomeFeature<GPUWelcomeID>(["cpu.gpu": false]),
        WelcomeFeature<MemoryPageID>(["memory": true]),
        WelcomeFeature<SensorsWelcomeID>(["temperature": true, "fans": false]),
        WelcomeFeature<NetworkWelcomeID>(["network": true]), WelcomeFeature<DiskWelcomeID>(["disk": false]),
        WelcomeFeature<BatteryWelcomeID>(["battery": true]), WelcomeFeature<BluetoothWelcomeID>([:]),
        WelcomeFeature<SoundPageID>(["sound.volume": false, "sound.microphone": false]),
        WelcomeFeature<KeepAwakeWelcomeID>(["keepAwake": false]), WelcomeFeature<ClockWelcomeID>(["clock": true]),
    ]

    private var controller: StatusBarController?
    private var settingsModel: SettingsModel?

    /// A Welcome model on a Mac with `features`.
    private func makeModel(_ features: [any Feature] = everyModule, hiding hidden: Set<String> = []) -> WelcomeModel {
        let sampler = Sampler()
        // As at launch.
        for feature in features where !type(of: feature).isOnByDefault {
            settings.registerModuleDefault(false, feature.featureID)
        }
        let controller = StatusBarController(features: features, settings: settings, sampler: sampler)
        self.controller = controller
        let settingsModel = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        self.settingsModel = settingsModel
        return WelcomeModel(
            settingsModel: settingsModel, settings: settings, loginItem: loginItem, unavailableItemIDs: hidden)
    }

    /// `everyModule` with another one in place of the one with the same id.
    private func modules(with other: any Feature) -> [any Feature] {
        Self.everyModule.map { $0.featureID == other.featureID ? other : $0 }
    }

    private func row(_ model: WelcomeModel, _ id: FeatureID) throws -> WelcomeModel.Row {
        try #require(model.rows.first { $0.id == id })
    }

    private func on(_ model: WelcomeModel) -> [FeatureID] { model.rows.filter(model.isOn).map(\.id) }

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
        // One of two items is enough.
        #expect(try row(makeModel(hiding: ["temperature"]), "sensors").isAvailable)
    }

    // MARK: Bluetooth

    /// Without a device there is nothing to turn on. One that is found while the window is open can be.
    @Test func bluetoothWaitsForADevice() throws {
        let bluetooth = WelcomeFeature<BluetoothWelcomeID>([:])
        let model = makeModel(modules(with: bluetooth))
        #expect(try !row(model, "bluetooth").isAvailable)
        #expect(try String(localized: row(model, "bluetooth").subtitle) == "No device connected yet")
        model.start()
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
        // Those that are connected.
        #expect(settings.isEnabled(itemID: "battery.device.a", default: false))
        #expect(!settings.isEnabled(itemID: "battery.device.b", default: false))
    }

    // MARK: The strip

    @Test func theStripFollowsTheSwitchesInMenuBarOrder() throws {
        let model = makeModel()
        #expect(model.previews.map(\.id) == ["cpu", "memory", "temperature"])
        model.setOn(true, try row(model, "clock"))
        model.setOn(true, try row(model, "combined"))
        model.setOn(true, try row(model, "gpu"))
        model.setOn(false, try row(model, "memory"))
        #expect(model.previews.map(\.id) == ["cpu", "cpu.gpu", "temperature", "clock", "combined"])
    }

    /// The strip shows live values, so what is chosen runs while the window is open, and only then.
    @Test func whatIsChosenRunsWhileTheWindowIsOpen() throws {
        settings.setEnabled(false, itemID: "network")
        let disk = WelcomeFeature<DiskWelcomeID>(["disk": false])
        let model = makeModel(modules(with: disk))
        model.start()
        #expect(!disk.isRunning)
        model.setOn(true, try row(model, "disk"))
        #expect(disk.isRunning)
        model.stop()
        #expect(!disk.isRunning)
    }

    // MARK: Nothing selected

    @Test func saysSoWhenEveryItemIsOff() {
        let model = makeModel()
        #expect(!model.showsNothing)
        for row in model.rows { model.setOn(false, row) }
        #expect(model.showsNothing)
    }

    // MARK: Continue

    @Test func continueSavesTheChoicesShowsThemAndSetsTheFlag() throws {
        let model = makeModel()
        model.setOn(false, try row(model, "memory"))
        model.setOn(true, try row(model, "disk"))

        #expect(model.finish())

        #expect(settings.hasSeenWelcome)
        #expect(settings.isEnabled(itemID: "memory", default: true) == false)
        #expect(settings.isEnabled(itemID: "disk", default: false))
        // Every card's item is written, so later changes to an item's default don't move it.
        for id in [
            "cpu", "cpu.gpu", "memory", "temperature", "network", "disk", "battery", "sound.volume", "keepAwake",
        ] {
            #expect(defaults.object(forKey: "item.\(id).enabled") != nil, "\(id)")
        }
        #expect(controller?.displayedItemIDs == ["cpu", "temperature", "disk"])
        // Off means no item. The modules stay on, for Combined, shortcuts and other dropdowns.
        for id: FeatureID in ["gpu", "network", "sound"] { #expect(settings.isModuleEnabled(id), "\(id)") }
    }

    /// Clock is off as a module until it is wanted, with its item ready (ruling 18).
    @Test func clockIsSwitchedAsAWhole() throws {
        let model = makeModel()
        #expect(model.finish())
        #expect(!settings.isModuleEnabled("clock"))
        #expect(controller?.displayedItemIDs.contains("clock") == false)

        let again = makeModel()
        again.setOn(true, try row(again, "clock"))
        #expect(again.finish())
        #expect(defaults.object(forKey: "module.clock.enabled") as? Bool == true)
        #expect(controller?.displayedItemIDs.contains("clock") == true)

        let third = makeModel()
        #expect(try third.isOn(row(third, "clock")))
        third.setOn(false, try row(third, "clock"))
        #expect(third.finish())
        #expect(!settings.isModuleEnabled("clock"))
        #expect(settings.isEnabled(itemID: "clock", default: true))
    }

    @Test func combinedIsTurnedOnWithItsFirstReadings() throws {
        let model = makeModel()
        model.setOn(true, try row(model, "combined"))
        #expect(model.finish())
        #expect(settings.isCombinedEnabled)
        #expect(settingsModel?.combined.labelEntries.isEmpty == false)
    }

    @Test func continueDoesNotSaveAnUnavailableModule() {
        let model = makeModel(modules(with: WelcomeFeature<SensorsWelcomeID>([:], isAvailable: false)))
        #expect(model.finish())
        #expect(defaults.object(forKey: "item.temperature.enabled") == nil)
    }

    @Test func continueRegistersTheLoginItem() {
        let model = makeModel()
        #expect(model.finish())
        #expect(loginItem.isEnabled)
        #expect(model.launchAtLoginError == nil)
    }

    @Test func continueLeavesTheLoginItemAloneWhenItAlreadyMatches() {
        let model = makeModel()
        model.launchAtLogin = false
        #expect(model.finish())
        #expect(loginItem.changes.isEmpty)
    }

    @Test func failedRegistrationTurnsTheToggleOffShowsTheErrorAndStaysOpen() {
        loginItem.error = FakeLoginItem.Failure()
        let model = makeModel()

        #expect(!model.finish())

        #expect(!model.launchAtLogin)
        #expect(model.launchAtLoginError == "Registration failed.")
        #expect(!settings.hasSeenWelcome)
        // With the toggle now off, Continue goes through.
        #expect(model.finish())
        #expect(settings.hasSeenWelcome)
    }

    @Test func changingTheToggleClearsTheError() {
        loginItem.error = FakeLoginItem.Failure()
        let model = makeModel()
        _ = model.finish()
        model.launchAtLogin = true
        #expect(model.launchAtLoginError == nil)
    }

    // MARK: Shown again

    @Test func shownAgainStartsFromTheCurrentSettings() {
        settings.hasSeenWelcome = true
        settings.setEnabled(false, itemID: "cpu")
        settings.setEnabled(true, itemID: "disk")
        settings.setModuleEnabled(false, "memory")
        // Not saved yet: the item's own default (on), not Welcome's.
        let model = makeModel()
        #expect(on(model) == ["disk", "sensors", "network", "battery"])
        #expect(!model.launchAtLogin)
    }

    /// Another of the module's items counts too, and stays the one that is shown.
    @Test func shownAgainASwitchNobodyTouchedChangesNothing() throws {
        settings.hasSeenWelcome = true
        settings.setEnabled(false, itemID: "temperature")
        settings.setEnabled(true, itemID: "fans")
        settings.setModuleEnabled(false, "memory")
        let model = makeModel()
        #expect(try model.isOn(row(model, "sensors")))
        #expect(model.finish())
        #expect(!settings.isEnabled(itemID: "temperature", default: true))
        #expect(settings.isEnabled(itemID: "fans", default: false))
        #expect(!settings.isModuleEnabled("memory"))
        // Not even the default of an item is written.
        for id in ["cpu", "memory", "network", "disk", "clock"] {
            #expect(defaults.object(forKey: "item.\(id).enabled") == nil, "\(id)")
        }
    }

    /// The module comes back with the items it had.
    @Test func turningAModuleThatIsOffOnSwitchesItOn() throws {
        settings.hasSeenWelcome = true
        settings.setModuleEnabled(false, "memory")
        let model = makeModel()
        model.setOn(true, try row(model, "memory"))
        #expect(model.finish())
        #expect(settings.isModuleEnabled("memory"))
        #expect(controller?.displayedItemIDs.contains("memory") == true)
    }

    @Test func shownAgainTurnsTheLoginItemOffWhenAsked() {
        settings.hasSeenWelcome = true
        loginItem.isEnabled = true
        let model = makeModel()
        #expect(model.launchAtLogin)
        model.launchAtLogin = false
        #expect(model.finish())
        #expect(!loginItem.isEnabled)
    }
}

private enum GPUWelcomeID: CombinedTestID { static let id: FeatureID = "gpu" }
private enum DiskWelcomeID: CombinedTestID { static let id: FeatureID = "disk" }
private enum SensorsWelcomeID: CombinedTestID { static let id: FeatureID = "sensors" }
private enum NetworkWelcomeID: CombinedTestID { static let id: FeatureID = "network" }
private enum BatteryWelcomeID: CombinedTestID { static let id: FeatureID = "battery" }
private enum BluetoothWelcomeID: CombinedTestID { static let id: FeatureID = "bluetooth" }
private enum KeepAwakeWelcomeID: CombinedTestID { static let id: FeatureID = "keepAwake" }
private enum ClockWelcomeID: CombinedTestID { static let id: FeatureID = "clock" }

/// A module with the given items, each on or off by default. Clock is off until it is turned on.
@MainActor
private final class WelcomeFeature<ID: CombinedTestID>: Feature {
    static var id: FeatureID { ID.id }
    static var displayName: LocalizedStringResource { LocalizedStringResource(stringLiteral: ID.id.rawValue) }
    static var symbolName: String { "circle" }
    static var tint: Color { .orange }
    static var isOnByDefault: Bool { ID.id != "clock" }

    let isAvailable: Bool
    var items: KeyValuePairs<String, Bool>
    /// The devices that aren't connected.
    var absent: Set<String> = []
    private(set) var isRunning = false
    private(set) var openDetails = 0

    init(_ items: KeyValuePairs<String, Bool>, isAvailable: Bool = true) {
        self.items = items
        self.isAvailable = isAvailable
    }

    var menuBarItems: [MenuBarItem] {
        items.map { id, isOn in
            MenuBarItem(
                id: id, title: "Item", caption: "Item", symbolName: "circle", tint: .gray, defaultEnabled: isOn,
                isPresent: !absent.contains(id),
                reading: { MenuBarReading(valueText: nil, fraction: nil, warningValue: nil) })
        }
    }

    var detailView: AnyView { AnyView(EmptyView()) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { isRunning = true }
    func stop() { isRunning = false }
    func detailDidOpen() { openDetails += 1 }
    func detailDidClose() { openDetails -= 1 }
}
