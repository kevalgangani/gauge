import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// The batteries of Bluetooth devices.
///
/// Every device macOS has reported is a menu bar item, off until the user turns it on. A
/// device nothing shows is read only while the dropdown or the Settings page is open.
public final class BluetoothMonitor: Feature {
    /// Stable identifier, `"bluetooth"`.
    public static let id: FeatureID = "bluetooth"
    /// User-visible name.
    public static let displayName = LocalizedStringResource("Bluetooth", bundle: .bluetoothFeature)
    /// Symbol shown in Settings.
    public static let symbolName = "gauge.bluetooth"
    /// Colour of its tile in Settings.
    public static let tint = Color.blue
    /// The line under its name in Settings.
    public static let summary = LocalizedStringResource("Bluetooth device batteries.", bundle: .bluetoothFeature)

    /// The Bluetooth pane of System Settings, which "Open Bluetooth Settings" opens.
    static let bluetoothSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")
        ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")

    private static let logger = Log.logger(category: "bluetooth")

    /// Connected devices and which are chosen.
    let devices: DeviceBatteryModel
    /// The Bluetooth options.
    let preferences: BluetoothPreferences
    /// The dropdown's sections, colours and apps row, edited in Edit Dropdown.
    public let dropdownCustomization: DropdownCustomization?
    private let customization: DropdownCustomization
    private let settings: SettingsStore
    private var subscription: SamplerSubscription?
    private var openDetails = DetailOpenCount()

    /// Creates the feature, reading devices from the system.
    public convenience init() {
        self.init(reader: SystemDeviceBatteryReader(), settings: SettingsStore(), preferences: BluetoothPreferences())
    }

    /// Creates the feature with a custom reader, for tests and previews.
    init(reader: any DeviceBatteryReading, settings: SettingsStore, preferences: BluetoothPreferences) {
        self.devices = DeviceBatteryModel(reader: reader, settings: settings)
        self.settings = settings
        self.preferences = preferences
        let customization = BluetoothDropdown.customization(settings: settings)
        self.customization = customization
        self.dropdownCustomization = customization
    }

    /// Every Mac has Bluetooth.
    public var isAvailable: Bool { true }

    /// One item per device macOS has reported.
    public var menuBarItems: [MenuBarItem] {
        DeviceMenuBarItems.items(model: devices, settings: settings, preferences: preferences)
    }

    /// How many devices are connected, for the modules that show a line about Bluetooth;
    /// `nil` with none.
    public var relatedValue: String? {
        let count = devices.connected.count
        return count == 0 ? nil : String(localized: "\(count) devices", bundle: .module)
    }

    /// Reports devices connecting, going away, or being chosen.
    public func observeMenuBarItems(_ onChange: @escaping @MainActor () -> Void) {
        devices.onChange = onChange
    }

    /// The popover detail view.
    public var detailView: AnyView {
        AnyView(BluetoothDetailView(devices: devices, customization: customization))
    }

    /// A device's item opens its own dropdown.
    public func detailView(for itemID: String) -> AnyView {
        let prefix = DeviceBatteryModel.itemID("")
        guard itemID.hasPrefix(prefix) else { return detailView }
        let id = String(itemID.dropFirst(prefix.count))
        let name = settings.knownDevices[id]?.name ?? ""
        return AnyView(DeviceDetailView(devices: devices, id: id, name: name))
    }

    /// "AirPods as one item".
    public var settingsView: AnyView? { AnyView(BluetoothOptionsView(preferences: preferences)) }

    /// The option appears once, under the first device.
    public func settingsView(for itemID: String) -> AnyView? {
        itemID == menuBarItems.first?.id ? settingsView : nil
    }

    /// The list of devices, once, under the first device.
    public func settingsSections(for itemID: String) -> AnyView? {
        itemID == menuBarItems.first?.id ? devicesSection : nil
    }

    /// The list of devices on the Menu Bar tab, and their shared warning on the Alerts tab.
    public func settingsSections(in tab: SettingsTab) -> AnyView? {
        switch tab {
        case .menuBar: devicesSection
        case .alerts: AnyView(Section { DeviceWarningRow(devices: devices, settings: settings) })
        case .dropdown, .options: nil
        }
    }

    private var devicesSection: AnyView {
        AnyView(DevicesSettingsSection(devices: devices, settings: settings))
    }

    /// "Open Bluetooth Settings".
    public var menuItems: [DropdownMenuItem] {
        let openSettings = DropdownMenuItem(
            id: "bluetoothSettings",
            title: LocalizedStringResource("Open Bluetooth Settings", bundle: .bluetoothFeature)
        ) {
            if !NSWorkspace.shared.open(Self.bluetoothSettingsURL) {
                Self.logger.error("Couldn't open Bluetooth Settings")
            }
        }
        return [openSettings]
    }

    /// Reads watched devices on every tick of `sampler`, and once right away. Calling it again
    /// replaces the previous subscription.
    public func start(sampler: Sampler) {
        subscription = sampler.subscribe { [weak self] in await self?.sample(forceReport: false) }
        sampleNow()
    }

    /// Stops sampling.
    public func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Reads every device at once, so the dropdown opens with them.
    public func detailDidOpen() {
        openDetails.open()
        sampleNow(forceReport: true)
    }

    /// Devices nothing shows are no longer read once the last view closes.
    public func detailDidClose() {
        _ = openDetails.close()
    }

    /// Reads the devices while any is watched or the dropdown lists them.
    private func sample(forceReport: Bool) async {
        guard forceReport || openDetails.isOpen || devices.hasWatchedDevices else { return }
        // Never wait for the Bluetooth report here: every feature shares the sampler.
        await devices.refresh(forceReport: forceReport, waitForReport: false)
    }

    private func sampleNow(forceReport: Bool = false) {
        Task { [weak self] in await self?.sample(forceReport: forceReport) }
    }
}
