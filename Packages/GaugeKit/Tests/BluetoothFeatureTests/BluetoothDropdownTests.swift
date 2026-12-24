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

    /// The item stays red until the level is 5 points clear; the dropdown reads the same memory.
    @Test func aLowDeviceStaysLowForAsLongAsItsMenuBarItem() async throws {
        defer { store.cleanUp() }
        let (devices, settings) = model()
        settings.knownDevices = ["k": KnownDevice(name: "Keyboard", kind: DeviceKind.keyboard.rawValue)]
        let item = try #require(DeviceMenuBarItems.items(model: devices).first)
        let warnings = WarningStates()
        /// What the dropdown says once the item has taken a reading of `level`.
        func said(at level: Double, remembering: Bool = true) async throws -> [String] {
            let keyboard = try #require(DeviceBattery(id: "k", name: "Keyboard", kind: .keyboard, main: level))
            warnings.record(
                DeviceMenuBarItems.reading(keyboard, kind: .keyboard, name: "Keyboard"), of: item, limit: 0.2)
            let block = DeviceBlock(devices: devices, device: keyboard)
                .environment(\.warningStates, remembering ? warnings : nil)
            return try await HostedView(block).elements().map(\.spoken)
        }
        func isLow(_ said: [String]) -> Bool { said.contains { $0.contains("Low battery") } }
        #expect(try await isLow(said(at: 0.2)))
        let held = try await said(at: 0.23)
        #expect(isLow(held), "\(held)")
        // The bar turns back with the words.
        #expect(held.contains { $0.hasPrefix("Battery") && $0.contains("Low") }, "\(held)")
        #expect(try await !isLow(said(at: 0.23, remembering: false)))
        #expect(try await !isLow(said(at: 0.26)))
    }

    /// The item shows the lower earbud: the other one was never low, so it has no margin to clear.
    @Test func onlyTheLevelTheItemShowsStaysLow() throws {
        defer { store.cleanUp() }
        let (devices, _) = model()
        let warnings = WarningStates()
        let buds = try #require(
            DeviceBattery(id: "a", name: "AirPods", kind: .headphones, left: 0.22, right: 0.23, caseLevel: 0.9))
        let settings = SettingsStore(defaults: store.defaults)
        settings.knownDevices = ["a": KnownDevice(name: "AirPods", kind: DeviceKind.headphones.rawValue)]
        let item = try #require(DeviceMenuBarItems.items(model: devices).first)
        var low = item.reading()
        low.warningValue = 0.1
        warnings.record(low, of: item, limit: 0.2)
        let red = DeviceBars.rows(buds).map { DeviceBars.isLow($0, of: buds, devices: devices, warnings: warnings) }
        #expect(red == [true, false, false])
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
        #expect(monitor.menuItems.map(\.symbolName) == ["gauge.bluetooth"])
        store.cleanUp()
    }
}
