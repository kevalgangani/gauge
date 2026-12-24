import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import BluetoothFeature

private typealias Fixture = BluetoothReportFixture

/// Pins what the two dropdowns draw and what VoiceOver reads of them.
@Suite(.serialized) @MainActor struct BluetoothViewTests {
    private let store = TestDefaults()
    private let reader = FakeDeviceBatteryReader()

    /// A monitor that has read `devices`, none of them chosen for the menu bar.
    private func monitor(_ devices: [String]) async -> BluetoothMonitor {
        reader.reportData = Fixture.report(connected: devices)
        let monitor = BluetoothMonitor(
            reader: reader, settings: SettingsStore(defaults: store.defaults),
            preferences: BluetoothPreferences(defaults: store.defaults))
        await monitor.devices.refresh(forceReport: true)
        return monitor
    }

    private func device(_ fields: String) -> String {
        #"{"Pods":{"device_address":"A8:91:3D:11:22:33","device_minorType":"Headphones",\#(fields)}}"#
    }

    /// Label and value of every element that has either.
    private func spoken(_ view: HostedView) async throws -> [String] {
        try await view.elements().compactMap { element in
            let words = [element.label, element.text].filter { !$0.isEmpty }.joined(separator: ", ")
            return words.isEmpty ? nil : words
        }
    }

    private func spoken(_ view: some View) async throws -> [String] {
        try await spoken(HostedView(view))
    }

    @Test func everyConnectedDeviceIsListedChosenOrNot() async throws {
        defer { store.cleanUp() }
        let fields =
            #""device_batteryLevelLeft":"80%","device_batteryLevelRight":"15%","device_batteryLevelCase":"60%""#
        let monitor = await monitor([device(fields)])
        #expect(!monitor.devices.knownByName.map(\.id).contains(where: monitor.devices.isChosen))
        let read = try await spoken(monitor.detailView)
        #expect(read.contains("Pods, Low battery"), "\(read)")
        #expect(read.contains("Left, 80%"))
        #expect(read.contains("Right, 15%, Low"))
        #expect(read.contains("Case, 60%"))
        #expect(!read.contains { $0.hasPrefix("Connected Bluetooth devices") })
    }

    @Test func withNoDeviceItSaysWhatAppearsThere() async throws {
        defer { store.cleanUp() }
        let read = try await spoken(await monitor([]).detailView)
        #expect(read.contains("Connected Bluetooth devices that report a battery appear here."), "\(read)")
    }

    @Test func earbudsWithOneSideOnlyShowThatSide() async throws {
        defer { store.cleanUp() }
        let read = try await spoken(await monitor([device(#""device_batteryLevelRight":"70%""#)]).detailView)
        #expect(read.contains("Right, 70%"), "\(read)")
        #expect(!read.contains { $0.hasPrefix("Left") || $0.hasPrefix("Case") || $0.hasPrefix("Battery") })
    }

    @Test func aDeviceWithOneLevelAndSidesShowsTheOne() async throws {
        defer { store.cleanUp() }
        let fields = #""device_batteryLevelMain":"50%","device_batteryLevelLeft":"40%""#
        let read = try await spoken(await monitor([device(fields)]).detailView)
        #expect(read.contains("Battery, 50%"), "\(read)")
        #expect(!read.contains { $0.hasPrefix("Left") })
    }

    @Test func aDevicesOwnDropdownSaysWhenItIsLow() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor([device(#""device_batteryLevelLeft":"15%","device_batteryLevelRight":"90%""#)])
        let view = HostedView(DeviceDetailView(devices: monitor.devices, id: Fixture.budsAddress, name: "Pods"))
        let read = try await spoken(view)
        #expect(read.contains("Low battery"), "\(read)")
        #expect(read.contains("Left, 15%, Low"))
        #expect(read.contains("Right, 90%"))
    }

    /// The warning's limit changes in Settings while the dropdown is up.
    @Test func aChangedLimitUpdatesAnOpenDropdown() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor([device(#""device_batteryLevelMain":"30%""#)])
        let view = HostedView(DeviceDetailView(devices: monitor.devices, id: Fixture.budsAddress, name: "Pods"))
        #expect(!(try await spoken(view)).contains("Low battery"))
        SettingsStore(defaults: store.defaults)
            .setWarningThreshold(0.4, itemID: DeviceMenuBarItems.warningSettingsID)
        monitor.devices.settingsDidChange()
        #expect(try await spoken(view).contains("Low battery"))
    }

    /// Counts the clearly red and the clearly green pixels of the bars.
    @Test(arguments: [(15, true), (80, false)])
    func aLowBarIsRedAndAnyOtherGreen(percent: Int, isRed: Bool) async throws {
        defer { store.cleanUp() }
        let monitor = await monitor([device(#""device_batteryLevelMain":"\#(percent)%""#)])
        let device = try #require(monitor.devices.connected.first)
        let bars = DeviceBars(devices: monitor.devices, device: device).frame(width: 260)
        let image = try #require(ViewRenderer.image(of: bars, width: 260, isDark: false))
        var red = 0
        var green = 0
        for x in 0..<image.pixelsWide {
            for y in 0..<image.pixelsHigh {
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.9
                else { continue }
                if color.redComponent > 0.8, color.greenComponent < 0.5 { red += 1 }
                if color.greenComponent > 0.6, color.redComponent < 0.5 { green += 1 }
            }
        }
        #expect((red > 20) == isRed, "red \(red)")
        #expect((green > 20) == !isRed, "green \(green)")
    }
}
