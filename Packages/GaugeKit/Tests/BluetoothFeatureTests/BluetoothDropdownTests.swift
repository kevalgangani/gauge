import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import BluetoothFeature

/// Pins what the dropdown shows for each device: its bars, when they turn red, and its state.
@MainActor @Suite struct BluetoothDropdownTests {
    private let store = TestDefaults()

    private func model() -> (DeviceBatteryModel, SettingsStore) {
        let settings = SettingsStore(defaults: store.defaults)
        return (DeviceBatteryModel(reader: FakeDeviceBatteryReader(), settings: settings), settings)
    }

    /// The limit is the one the menu bar items share, under its 1.7.0 keys.
    @Test func aLevelIsLowAtOrBelowTheUsersLimit() {
        let (devices, settings) = model()
        #expect(devices.isLow(0.2))
        #expect(!devices.isLow(0.21))
        store.defaults.set(0.1, forKey: "item.battery.devices.warning.threshold")
        #expect(!devices.isLow(0.2))
        #expect(devices.isLow(0.1))
        settings.setWarningEnabled(false, itemID: "battery.devices")
        #expect(!devices.isLow(0.05))
        store.cleanUp()
    }

    @Test func aDeviceWithBudsHasABarEachAndOthersOneNamedBattery() throws {
        let buds = try #require(
            DeviceBattery(id: "a", name: "AirPods", kind: .headphones, left: 0.8, right: 1, caseLevel: 0.6))
        let mouse = try #require(DeviceBattery(id: "m", name: "Magic Mouse", kind: .mouse, main: 0.55))
        let names = { (device: DeviceBattery) in DeviceBars.rows(device).map { String(localized: $0.label) } }
        #expect(names(buds) == ["Left", "Right", "Case"])
        #expect(names(mouse) == ["Battery"])
        #expect(DeviceBars.rows(buds).map(\.level) == [0.8, 1, 0.6])
        #expect(DeviceBars.rows(mouse).map(\.level) == [0.55])
    }

    @Test func aDeviceWithAnyLowBatteryIsSaidToBeLow() throws {
        let (devices, _) = model()
        let keyboard = try #require(DeviceBattery(id: "k", name: "Keyboard", kind: .keyboard, main: 0.14))
        let buds = try #require(
            DeviceBattery(id: "a", name: "AirPods", kind: .headphones, left: 0.8, right: 0.9, caseLevel: 0.1))
        let mouse = try #require(DeviceBattery(id: "m", name: "Magic Mouse", kind: .mouse, main: 0.55))
        let states = [keyboard, buds, mouse].map { String(localized: DeviceBlock.state($0, devices: devices)) }
        #expect(states == ["Low battery", "Low battery", "Connected"])
        store.cleanUp()
    }

    /// A line under the header and one between two devices, none in a Combined block.
    @Test func eachDeviceIsSetOffByAHairline() async throws {
        defer { store.cleanUp() }
        let reader = FakeDeviceBatteryReader()
        reader.reportData = BluetoothReportFixture.report(
            connected: [BluetoothReportFixture.buds(), BluetoothReportFixture.mouse])
        reader.hid = [BluetoothReportFixture.mouseHID()]
        let monitor = BluetoothMonitor(
            reader: reader, settings: SettingsStore(defaults: store.defaults),
            preferences: BluetoothPreferences(defaults: store.defaults))
        await monitor.devices.refresh(forceReport: true)
        monitor.dropdownCustomization?.setShown(false, sectionID: DropdownSection.appsID)
        try #require(monitor.devices.connected.count == 2)
        func hairlines(_ view: some View) throws -> Int {
            try #require(ViewRenderer.image(of: view, width: 320, isDark: false)).hairlineRows.count
        }
        #expect(try hairlines(monitor.detailView) == 2)
        #expect(try hairlines(monitor.combinedSummary.padding(.horizontal, 14)) == 0)
    }

    /// The button at the left of the header, which the app fills from the module's command.
    @Test func theSettingsCommandIsDrawnAsHeadphones() {
        let settings = SettingsStore(defaults: store.defaults)
        let monitor = BluetoothMonitor(
            reader: FakeDeviceBatteryReader(), settings: settings,
            preferences: BluetoothPreferences(defaults: store.defaults))
        #expect(monitor.menuItems.map(\.symbolName) == ["headphones"])
        store.cleanUp()
    }
}
