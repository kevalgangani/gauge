import AppKit
import Foundation
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import NetworkFeature

/// en0 and en7 one second apart: 1 MB/s and 200 kB/s down.
private func twoAdapters() -> [Result<NetworkSnapshot, any Error>] {
    let ports = [HardwarePort.en0Wifi, .en7Ethernet]
    return [
        .success(snapshot([record("en0", in: 0, out: 0), record("en7", in: 0, out: 0)], ports: ports, at: 0)),
        .success(
            snapshot(
                [record("en0", in: 1_000_000, out: 100_000), record("en7", in: 200_000, out: 20_000)], ports: ports,
                at: 1)),
    ]
}

@Suite @MainActor struct NetworkRateOptionsTests {
    @Test func scopingToAnAdapterUsesItsRatesAndBytes() throws {
        let usage = NetworkUsage(
            interfaces: [
                InterfaceRate(name: "en0", download: 10, upload: 1, receivedBytes: 20, sentBytes: 2),
                InterfaceRate(name: "en7", download: 5, upload: 3, receivedBytes: 10, sentBytes: 6),
            ], download: 15, upload: 4, receivedBytes: 30, sentBytes: 8)
        let en7 = scopedUsage(usage, to: "en7")
        #expect(en7.download == 5)
        #expect(en7.upload == 3)
        #expect(en7.receivedBytes == 10)
        #expect(en7.sentBytes == 6)
        #expect(scopedUsage(usage, to: nil) == usage)
        #expect(scopedUsage(usage, to: "utun3") == usage)
    }

    @Test func theModelAddsUpEveryAdapterByDefault() async {
        let model = NetworkModel(reader: FakeNetworkReader(twoAdapters()))
        await model.sample()
        await model.sample()
        #expect(model.usage?.download == 1_200_000)
    }

    @Test func theModelCanCountOneAdapter() async {
        let model = NetworkModel(reader: FakeNetworkReader(twoAdapters()))
        model.countedInterface = { "en7" }
        await model.sample()
        await model.sample()
        #expect(model.usage?.download == 200_000)
        #expect(model.sessionReceived == 200_000)
    }

    @Test func bsdNamesAreAddedOnlyWhenAsked() {
        let row = InterfaceRow(id: "en0", displayName: "Wi-Fi", kind: .wifi, state: .notConnected, wifiDetail: nil)
        #expect(NetworkInterfacesTile.title(of: row, showsBSDName: false) == "Wi-Fi")
        #expect(NetworkInterfacesTile.title(of: row, showsBSDName: true) == "Wi-Fi (en0)")
    }

    @Test func theInterfacePickerOffersListedAdaptersAndTheSavedOne() {
        let hidden = HardwarePort(
            bsdName: "en4", displayName: "Ethernet Adapter", kind: .ethernet, hasNetworkService: false)
        let ports = [HardwarePort.en0Wifi, .en7Ethernet, .bridge0, hidden]
        #expect(NetworkRateSettingsView.interfaceChoices(ports: ports, saved: nil).map(\.bsdName) == ["en0", "en7"])
        #expect(
            NetworkRateSettingsView.interfaceChoices(ports: ports, saved: "en9").map(\.bsdName) == [
                "en0", "en7", "en9",
            ])
    }

    @Test func theSettingsRowsRender() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let view = NetworkRateSettingsView(preferences: NetworkPreferences(defaults: defaults), ports: [.en0Wifi])
        #expect(NSHostingView(rootView: Form { view }).fittingSize.height > 0)
    }

    @Test(arguments: [TrafficGraphLayout.centred, .overlaid])
    func bothGraphLayoutsRender(layout: TrafficGraphLayout) async {
        let model = NetworkModel(reader: FakeNetworkReader(twoAdapters()))
        await model.sample()
        await model.sample()
        let tile = NetworkHistoryTile(model: model, layout: layout).frame(width: 300)
        #expect(NSHostingView(rootView: tile).fittingSize.height > 0)
    }

    /// Every value within a unit's usual range is as wide as the next.
    @Test(arguments: [RateUnit.bitsAutomatic, .megabits], [nil, 0, 1, 2])
    func bitRatesKeepTheItemsWidth(unit: RateUnit, decimals: Int?) {
        let options = RateFormatOptions(unit: unit, decimals: decimals)
        var widths: Set<CGFloat> = []
        for megabits in [0, 0.004, 0.25, 0.999, 1, 9.94, 9.96, 55, 99.9, 100, 940, 999.4] {
            let text = RateFormat.rate(megabits * 125_000, options: options)
            let pair = MenuBarPair(
                top: MenuBarPair.Half(symbol: "arrow.down", label: "Download", valueText: text, fraction: nil),
                bottom: MenuBarPair.Half(symbol: "arrow.up", label: "Upload", valueText: text, fraction: nil),
                reservedValueTexts: RateFormat.steadyWidthTexts(options: options))
            let reading = MenuBarReading(valueText: text, fraction: nil, warningValue: nil, pair: pair)
            let item = MenuBarItem(
                id: "network", title: "Network", caption: "Network", symbolName: NetworkMonitor.symbolName,
                tint: .blue, defaultEnabled: true, reading: { reading })
            let label = MenuBarLabel(
                item: item, reading: reading,
                options: MenuBarOptions(style: .value, showValue: true, warningEnabled: false, warningThreshold: 0))
            widths.insert(NSHostingView(rootView: label).fittingSize.width)
        }
        #expect(widths.count == 1)
    }

    @Test func theMenuBarUsesTheChosenFormat() async {
        let model = NetworkModel(reader: FakeNetworkReader(twoAdapters()))
        await model.sample()
        await model.sample()
        let options = RateFormatOptions(unit: .kilobytes, decimals: 0)
        let reading = NetworkMonitor.menuBarReading(model, options: options)
        #expect(reading.pair?.top.valueText == RateFormat.rate(1_200_000, options: options))
        #expect(reading.pair?.reservedValueTexts == RateFormat.steadyWidthTexts(options: options))
    }
}

@Suite @MainActor struct NetworkVPNItemTests {
    @Test func theVPNItemIsOffByDefaultInValueStyleOnly() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let monitor = NetworkMonitor(
            reader: FakeNetworkReader([]), preferences: NetworkPreferences(defaults: defaults),
            locationAccess: FakeLocationAccess(), publicAddress: FakePublicAddress())
        #expect(monitor.menuBarItems.map(\.id) == ["network", "network.vpn", "network.country"])
        let item = try #require(monitor.menuBarItems.first { $0.id == "network.vpn" })
        #expect(!item.defaultEnabled)
        #expect(item.supportedStyles == [.value])
        #expect(item.isPresent)
        #expect(monitor.settingsView(for: "network") != nil)
        #expect(monitor.settingsView(for: "network.vpn") == nil)
    }

    @Test func connectedShowsAClosedLock() {
        let reading = NetworkMonitor.vpnReading(isKnown: true, interface: "utun3")
        #expect(reading.symbolName == "gauge.vpn")
        #expect(reading.valueLayout == .symbolOnly)
        #expect(!reading.isDimmed)
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "VPN connected")
    }

    @Test func notConnectedShowsAnOpenLockDimmed() {
        let reading = NetworkMonitor.vpnReading(isKnown: true, interface: nil)
        #expect(reading.symbolName == "gauge.vpn.off")
        #expect(reading.isDimmed)
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "VPN not connected")
    }

    @Test func unknownHasNoValue() {
        #expect(NetworkMonitor.vpnReading(isKnown: false, interface: nil).valueText == nil)
    }
}
