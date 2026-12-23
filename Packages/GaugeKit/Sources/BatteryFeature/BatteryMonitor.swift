import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// Charge, history, health and power of the internal battery, the apps using the most
/// energy, and the batteries of Bluetooth devices the user chose to show.
///
/// Available on every Mac: one without a battery has no Mac battery item, only device
/// items, set up on the feature's own Settings page.
///
/// Follows `CPUFeature`'s layout: `Reader/` turns IOKit readings into snapshots,
/// `Model/` holds observable state updated once per sampler tick, `Views/` render it.
public final class BatteryMonitor: Feature {
    /// Stable identifier, `"battery"`.
    public static let id: FeatureID = "battery"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Battery", bundle: .batteryFeature)
    /// SF Symbol shown in Settings, `"battery.100percent"`.
    public static let symbolName = "gauge.battery.full"
    /// Colour of its tile in Settings.
    public static let tint = Color.green
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource(
        "Charge level, health, time remaining and Bluetooth devices.", bundle: .batteryFeature)

    /// The Battery pane of System Settings, which "Open Battery Settings" opens.
    static let batterySettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")
        ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")

    private static let logger = Log.logger(category: "battery")

    /// The feature's observable state.
    let model: BatteryModel
    /// Connected Bluetooth devices and which are chosen.
    let devices: DeviceBatteryModel
    /// The apps using the most energy, for the open dropdown.
    let energy: EnergyModel
    /// The Battery options.
    let preferences: BatteryPreferences
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    /// Always true: a Mac without a battery still shows Bluetooth devices.
    public let isAvailable = true
    /// Whether this Mac has a battery, checked once: it is read on every render path.
    let hasBattery: Bool
    private let settings: SettingsStore
    private var subscription: SamplerSubscription?
    /// How many views show the detail, such as the dropdown and a preview of it.
    private var openDetailCount = 0
    /// Whether the dropdown is open, which lists every connected device and the apps using
    /// the most energy.
    var isDetailOpen: Bool { openDetailCount > 0 }
    /// Lets history take each sample once.
    private var historyFreshness = HistoryFreshness()

    /// Creates the feature. Pass custom readers only in tests or previews.
    public convenience init(
        reader: any BatteryReading = SystemBatteryReader(),
        deviceReader: any DeviceBatteryReading = SystemDeviceBatteryReader()
    ) {
        self.init(
            reader: reader, deviceReader: deviceReader, settings: SettingsStore(), preferences: BatteryPreferences())
    }

    /// Creates the feature, reading the temperature unit and chosen devices from `settings`
    /// and its options from `preferences`.
    init(
        reader: any BatteryReading, deviceReader: any DeviceBatteryReading,
        energyReader: any EnergyReading = SystemEnergyReader(), settings: SettingsStore,
        preferences: BatteryPreferences = BatteryPreferences()
    ) {
        self.model = BatteryModel(reader: reader)
        self.devices = DeviceBatteryModel(reader: deviceReader, settings: settings)
        self.energy = EnergyModel(reader: energyReader)
        self.settings = settings
        self.preferences = preferences
        self.dropdownCustomization = BatteryDropdown.customization(settings: settings)
        self.hasBattery = reader.hasBattery()
        updateEnergySampling()
        preferences.onChange = { [weak self] in self?.updateEnergySampling() }
    }

    /// The "Battery" item showing the charge, on Macs with a battery, then one item per
    /// chosen Bluetooth device.
    public var menuBarItems: [MenuBarItem] {
        let deviceItems = DeviceMenuBarItems.items(model: devices, settings: settings, preferences: preferences)
        guard hasBattery else { return deviceItems }
        let item = MenuBarItem(
            id: "battery", title: Self.displayName, caption: Self.displayName,
            summary: LocalizedStringResource("Battery charge.", bundle: .batteryFeature),
            symbolName: Self.symbolName, tint: .green, defaultEnabled: true,
            // On battery power the charge can only fall, unless macOS corrects its estimate by a
            // point: off 2 points above. Plugging in ends the warning at once (`warningApplies`).
            warningRule: WarningRule(
                comparison: .below, range: 0.05...0.5, step: 0.05, defaultThreshold: 0.2, defaultEnabled: true,
                margin: 0.02),
            formatThreshold: { Formatters.percent($0) },
            styleOverride: { [model, preferences] in Self.powerStateStyle(model, preferences) },
            reading: { [model, preferences] in Self.menuBarReading(model, shows: preferences.menuBarValue) })
        return [item] + deviceItems
    }

    /// Reports devices connecting, going away, or being chosen.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        devices.onChange = onChange
    }

    /// A page of its own only on a Mac without a battery, whose items have none.
    public var settingsPage: FeatureSettingsPage? {
        guard !hasBattery else { return nil }
        return FeatureSettingsPage(
            title: Self.displayName, symbolName: Self.symbolName, tint: .green,
            summary: LocalizedStringResource("Bluetooth device batteries.", bundle: .batteryFeature),
            content: AnyView(
                Group {
                    Section {
                        BatteryOptionsView(preferences: preferences, settings: settings, hasBattery: false)
                    } header: {
                        Text(LocalizedStringResource("Options", bundle: .batteryFeature))
                    }
                    DevicesSettingsSection(devices: devices, settings: settings)
                }))
    }

    /// "Batteries in the Menu Bar", below the Battery item's own settings.
    public func settingsSections(for itemID: String) -> AnyView? {
        guard itemID == "battery" else { return nil }
        return AnyView(DevicesSettingsSection(devices: devices, settings: settings, macBattery: model))
    }

    /// The menu bar reading for `model`: the charge, its history and the battery glyph. The
    /// charge is the warning value only on battery power, so a low charge never turns red
    /// while plugged in.
    ///
    /// Showing the time remaining changes only the value text, and only while there is an
    /// estimate; the text's width is reserved for both, so switching between them never
    /// moves the other items.
    static func menuBarReading(_ model: BatteryModel, shows value: BatteryMenuBarValue = .charge) -> MenuBarReading {
        let snapshot = model.displayedSnapshot
        let charge = snapshot?.charge
        let glyph = snapshot.map(menuBarGlyph)
        let minutes = value == .timeRemaining ? snapshot?.minutesRemaining : nil
        var reserved = [Formatters.percent(1)]
        if value == .timeRemaining { reserved.append(BatteryText.widestClock) }
        return MenuBarReading(
            valueText: minutes.map { BatteryText.clock(minutes: $0) } ?? charge.map { Formatters.percent($0) },
            fraction: charge, history: model.history.elements, historyRange: 0...1,
            warningValue: snapshot?.isOnACPower == false ? charge : nil, warningApplies: snapshot?.isOnACPower != true,
            symbolName: glyph?.symbolName, symbolOverlay: nil, spokenStatus: glyph?.spokenStatus,
            spokenValue: minutes.map { BatteryText.spokenTime(minutes: $0, isCharging: snapshot?.state == .charging) },
            reservedValueTexts: reserved)
    }

    /// The glyph for `snapshot`.
    private static func menuBarGlyph(_ snapshot: BatterySnapshot) -> BatteryGlyph {
        let power = power(snapshot)
        return BatteryGlyph.for(level: snapshot.charge, isOnACPower: power.isOnACPower, isCharging: power.isCharging)
    }

    /// Whether `snapshot` is on external power and charging, or what the `-battery.debugState`
    /// launch argument says in DEBUG builds.
    private static func power(_ snapshot: BatterySnapshot) -> (isOnACPower: Bool, isCharging: Bool) {
        #if DEBUG
            if let debugState = BatteryDebugState.current { return debugState.power }
        #endif
        return (snapshot.isOnACPower, snapshot.state == .charging)
    }

    /// The style chosen for the current power state, while "Different look per power state"
    /// is on; `nil` keeps each instance's own style.
    static func powerStateStyle(_ model: BatteryModel, _ preferences: BatteryPreferences) -> MenuBarStyle? {
        guard preferences.looksPerPowerState else { return nil }
        let state = model.displayedSnapshot.map { snapshot in
            let power = power(snapshot)
            return BatteryPowerState(isOnACPower: power.isOnACPower, isCharging: power.isCharging)
        }
        return BatteryPowerState.style(for: state, isOn: true, styles: preferences.styles)
    }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(
            BatteryDetailView(
                model: model, energy: energy, devices: devices,
                temperatureUnit: { [settings] in settings.temperatureUnit },
                customization: dropdownCustomization))
    }

    /// A device item opens its own dropdown; the Battery item opens ``detailView``.
    public func detailView(for itemID: String) -> AnyView {
        guard let id = Self.deviceID(itemID) else { return detailView }
        let name = settings.knownDevices[id]?.name ?? ""
        return AnyView(DeviceDetailView(devices: devices, id: id, name: name))
    }

    /// Devices have no history.
    public func historyCharts(for itemID: String) -> [HistoryChartSpec] {
        Self.deviceID(itemID) == nil ? historyCharts : []
    }

    /// The device address in a device item's id, or nil for the Battery item.
    static func deviceID(_ itemID: String) -> String? {
        let prefix = DeviceBatteryModel.itemID("")
        return itemID.hasPrefix(prefix) ? String(itemID.dropFirst(prefix.count)) : nil
    }

    /// The Bluetooth pane of System Settings, which "Open Bluetooth Settings" opens.
    static let bluetoothSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")
        ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")

    /// The Charge chart, then the signed Power chart.
    public var historyCharts: [HistoryChartSpec] {
        let chargeLabel = LocalizedStringResource("Charge", bundle: .batteryFeature)
        let powerLabel = LocalizedStringResource("Power", bundle: .batteryFeature)
        let charge = HistoryLine(seriesKey: "battery.charge", label: chargeLabel, color: GaugeColor.battery)
        let power = HistoryLine(seriesKey: "battery.power", label: powerLabel, color: GaugeColor.batteryPower)
        return [
            HistoryChartSpec(
                id: "battery.charge", title: chargeLabel, layout: .lines([charge]), scale: .fixed(0...1),
                format: { Formatters.percent($0) }),
            HistoryChartSpec(
                id: "battery.power", title: powerLabel, layout: .lines([power]), scale: .signedPeak(floor: 10),
                format: { BatteryText.signedPower($0) }),
        ]
    }

    /// The latest sample's values, once each, while the feature runs and its data is current.
    public func historyValues() -> [HistoryValue] {
        guard subscription != nil, model.status == .ok, let snapshot = model.snapshot,
            historyFreshness.isFresh(model.sampleStamp)
        else { return [] }
        return Self.historyValues(snapshot)
    }

    /// `battery.charge`, and `battery.power` (signed: + charging, − discharging) when known.
    static func historyValues(_ snapshot: BatterySnapshot) -> [HistoryValue] {
        let power = snapshot.batteryWatts.map { [HistoryValue("battery.power", $0)] } ?? []
        return ([HistoryValue("battery.charge", snapshot.charge)] + power).filter { $0.value.isFinite }
    }

    /// The Battery options: what the menu bar shows, the look per power state and the Energy
    /// Use tile's rows, on a Mac with a battery, and AirPods as one item.
    public var settingsView: AnyView? {
        AnyView(BatteryOptionsView(preferences: preferences, settings: settings, hasBattery: hasBattery))
    }

    /// The options under the Battery item; device items have none of their own.
    public func settingsView(for itemID: String) -> AnyView? {
        Self.deviceID(itemID) == nil ? settingsView : nil
    }

    /// "Open Battery Settings".
    public var menuItems: [DropdownMenuItem] {
        let openSettings = DropdownMenuItem(
            id: "batterySettings",
            title: LocalizedStringResource("Open Battery Settings", bundle: .batteryFeature)
        ) {
            if !NSWorkspace.shared.open(Self.batterySettingsURL) {
                Self.logger.error("Couldn't open Battery Settings")
            }
        }
        return [openSettings]
    }

    /// "Open Bluetooth Settings" under a device's dropdown, the Battery commands otherwise.
    public func menuItems(for itemID: String) -> [DropdownMenuItem] {
        guard Self.deviceID(itemID) != nil else { return menuItems }
        let openSettings = DropdownMenuItem(
            id: "bluetoothSettings",
            title: LocalizedStringResource("Open Bluetooth Settings", bundle: .batteryFeature)
        ) {
            if !NSWorkspace.shared.open(Self.bluetoothSettingsURL) {
                Self.logger.error("Couldn't open Bluetooth Settings")
            }
        }
        return [openSettings]
    }

    /// Samples on every tick of `sampler`, and once right away.
    /// Calling it again replaces the previous subscription.
    public func start(sampler: Sampler) {
        subscription = sampler.subscribe { [weak self] in
            await self?.sample(forceReport: false)
            await self?.sampleEnergy()
        }
        sampleNow()
        refreshMaximumCapacity()
    }

    /// Reads macOS's maximum capacity if the last one is old, apart from the samples, which
    /// never wait for it.
    private func refreshMaximumCapacity() {
        guard hasBattery else { return }
        Task { [model] in await model.refreshMaximumCapacity() }
    }

    /// Reads the battery, and devices while any is chosen or the dropdown lists them.
    private func sample(forceReport: Bool) async {
        if hasBattery { await model.sample() }
        if forceReport || isDetailOpen || !devices.chosenIDs.isEmpty {
            // Never wait for the Bluetooth report here: every feature shares the sampler.
            await devices.refresh(forceReport: forceReport, waitForReport: false)
        }
    }

    /// Stops sampling.
    public func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Samples right away so the dropdown opens with fresh values.
    public func detailDidOpen() {
        openDetailCount += 1
        updateEnergySampling()
        sampleNow(forceReport: true)
        refreshMaximumCapacity()
    }

    /// Stops refreshing what is listed only while the dropdown is open: devices and the apps
    /// using the most energy.
    public func detailDidClose() {
        openDetailCount = max(openDetailCount - 1, 0)
        guard openDetailCount == 0 else { return }
        updateEnergySampling()
    }

    /// Takes a sample now instead of waiting up to one interval for the next tick.
    private func sampleNow(forceReport: Bool = false) {
        Task { [weak self] in await self?.sample(forceReport: forceReport) }
    }
}
