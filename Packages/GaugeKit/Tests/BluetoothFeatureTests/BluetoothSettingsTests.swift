import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import BluetoothFeature

private typealias Fixture = BluetoothReportFixture

/// Pins what Bluetooth adds to its Settings page, and on which tab.
@Suite(.serialized) @MainActor struct BluetoothSettingsTests {
    private let store = TestDefaults()
    private let reader = FakeDeviceBatteryReader()
    private let settings: SettingsStore
    private let preferences: BluetoothPreferences
    private let monitor: BluetoothMonitor

    init() {
        settings = SettingsStore(defaults: store.defaults)
        preferences = BluetoothPreferences(defaults: store.defaults)
        monitor = BluetoothMonitor(reader: reader, settings: settings, preferences: preferences)
    }

    private func page(_ tab: SettingsTab) -> HostedView {
        HostedView(
            Form { monitor.settingsSections(in: tab) }.formStyle(.grouped).frame(height: 500), width: 600)
    }

    private func texts(_ page: HostedView) async throws -> [String] {
        try await page.elements().flatMap { [$0.label, $0.text] }
    }

    /// A form names its switches beside them, so they are told apart by their order.
    private func switches(_ page: HostedView) async throws -> [AccessibilityElement] {
        try await page.elements().filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
    }

    private static let hint = "Connected Bluetooth devices that report a battery appear here."

    /// Everything has its place on Menu Bar and Alerts, so there is no Options tab, and nothing is
    /// given a second time under an item.
    @Test func thePageHasNoOptionsTab() {
        defer { store.cleanUp() }
        settings.knownDevices = [Fixture.budsAddress: KnownDevice(name: Fixture.budsName, kind: "headphones")]
        #expect(monitor.settingsView == nil)
        #expect(monitor.settingsSections(in: .options) == nil)
        #expect(monitor.menuBarItems.count == 1)
        #expect(monitor.menuBarItems.allSatisfy { monitor.settingsSections(for: $0.id) == nil })
    }

    @Test func withNothingKnownItSaysWhatAppearsThere() async throws {
        defer { store.cleanUp() }
        #expect(try await texts(page(.menuBar)).contains(Self.hint))
    }

    /// Neither the menu bar nor a dropdown reads the devices here.
    @Test func thePageLooksForDevicesWhileItIsOpen() async throws {
        defer { store.cleanUp() }
        reader.reportData = Fixture.report(connected: [Fixture.buds()])
        let page = page(.menuBar)
        let deadline = ContinuousClock.now + .seconds(5)
        var shown = try await texts(page)
        while !shown.contains(where: { $0.contains(Fixture.budsName) }), ContinuousClock.now < deadline {
            shown = try await texts(page)
        }
        #expect(shown.contains { $0.contains(Fixture.budsName) })
        #expect(!shown.contains(Self.hint))
    }

    @Test func airPodsAsOneItemIsWithTheMenuBarItems() async throws {
        defer { store.cleanUp() }
        let page = page(.menuBar)
        #expect(try await texts(page).contains("AirPods as one item"))
        let toggle = try #require(try await switches(page).first)
        inOwnRunLoop { toggle.press() }
        #expect(preferences.airPodsAsOneItem)
    }

    /// It is there before any device is known, as it was in 1.7.0.
    @Test func everyDeviceSharesOneLimit() async throws {
        defer { store.cleanUp() }
        let id = "battery.devices"
        let rule = DeviceMenuBarItems.warningRule
        let page = page(.alerts)
        let shown = try await texts(page)
        #expect(shown.contains("Every device") && shown.contains("Turn red below a limit"))

        let slider = try #require(try await page.elements().first { $0.role == NSAccessibility.Role.slider.rawValue })
        slider.increment()
        #expect(abs(settings.warningThreshold(itemID: id, rule: rule) - 0.25) < 0.001)

        let switches = try await switches(page)
        try #require(switches.count == 2)
        inOwnRunLoop { switches[0].press() }
        #expect(!settings.warningEnabled(itemID: id, default: true))
        #expect(!settings.alertEnabled(itemID: id))
        inOwnRunLoop { switches[1].press() }
        #expect(settings.alertEnabled(itemID: id))
    }
}
