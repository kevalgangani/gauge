import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import NetworkFeature
@testable import SystemKit

/// The states the boards don't draw, saved layouts, recorded history, and what stays visible
/// when a section is hidden.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct NetworkStatesTests {
    private func rate(_ bytes: Double) -> String { RateFormat.rate(bytes) }

    private func has(_ spoken: [String], _ parts: String...) -> Bool {
        spoken.contains { line in parts.allSatisfy(line.contains) }
    }

    /// Wi-Fi switched on but not joined to anything, and no VPN.
    private func offline() -> MadeUpNetwork {
        let port = HardwarePort.en0Wifi
        let idle = [0, 1].map { second -> Result<NetworkSnapshot, any Error> in
            .success(snapshot([record("en0", in: 0, out: 0, isRunning: false)], ports: [port], at: second))
        }
        return MadeUpNetwork(configuration: .empty, processes: [], snapshots: idle, wifiName: nil)
    }

    @Test func withNoConnectionEveryPartSaysSo() async throws {
        let network = offline()
        defer { network.store.cleanUp() }
        try await network.read()
        let spoken = try await network.spoken()
        #expect(has(spoken, "Connection", "Not connected"), "\(spoken)")
        #expect(has(spoken, "VPN", "Not connected"), "\(spoken)")
        #expect(has(spoken, "Local IP", "No data"), "\(spoken)")
        #expect(has(spoken, "Wi-Fi", "(en0)"), "\(spoken)")
        #expect(has(spoken, "No network activity"), "\(spoken)")
    }

    @Test func whenNothingCanBeReadNoZeroRateIsShown() async throws {
        struct Failure: Error {}
        let network = MadeUpNetwork(snapshots: [.failure(Failure())])
        defer { network.store.cleanUp() }
        try await network.read()
        let spoken = try await network.spoken()
        #expect(has(spoken, "Download", "No data"), "\(spoken)")
        #expect(has(spoken, "Upload", "No data"), "\(spoken)")
        #expect(!has(spoken, "Download, \(rate(0))"), "\(spoken)")
    }

    /// Without the permission the adapter is still named, and no network name is made up.
    @Test func withoutTheWiFiPermissionTheAdapterIsNamed() async throws {
        let access = FakeLocationAccess()
        access.isDenied = true
        let ports = [HardwarePort.en0Wifi]
        let wifi = WiFiState(
            interfaceName: "en0", isPoweredOn: true, ssid: nil, rssi: -52, transmitRateMbps: 866, channel: 44,
            band: .ghz5)
        let snapshots = [0, 1].map { second -> Result<NetworkSnapshot, any Error> in
            .success(
                snapshot(
                    [record("en0", in: 0, out: 0, ipv4: ["192.168.1.42"])], ports: ports, primary: "en0", wifi: wifi,
                    at: second))
        }
        let network = MadeUpNetwork(snapshots: snapshots, locationAccess: access, wifiName: nil)
        defer { network.store.cleanUp() }
        network.preferences.showWiFiName = true
        try await network.read()
        try network.shown("overview")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Connection", "Wi-Fi (en0)"), "\(spoken)")
    }

    @Test func aFailedPublicLookupShowsADashAndStillOffersRefresh() async throws {
        let network = MadeUpNetwork(publicAddress: FakePublicAddress())
        defer { network.store.cleanUp() }
        network.preferences.showPublicAddress = true
        try await network.read()
        try network.shown("publicAddress")
        let view = HostedView(network.monitor.detailView)
        let row = try #require(try await view.elements().first { $0.spoken.hasPrefix("Public IP") && $0.canBePressed })
        #expect(row.spoken.contains("No data"), "\(row.spoken)")
        inOwnRunLoop { row.press() }
        try await view.resizeToFit()
        let spoken = try await view.elements().map(\.spoken)
        #expect(spoken.contains("Refresh"), "\(spoken)")
    }

    /// The legend carries the current rates for someone who hid the overview, which has them.
    @Test func theLegendHasTheCurrentRatesOnlyWithoutTheOverview() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        try await network.read()
        let both = "\(rate(8_400_000)), peak \(rate(8_400_000))"
        try network.shown("traffic")
        var spoken = try await network.spoken()
        #expect(has(spoken, "Down", both), "\(spoken)")
        network.monitor.dropdownCustomization?.setShown(true, sectionID: "overview")
        spoken = try await network.spoken()
        #expect(!has(spoken, both), "\(spoken)")
        #expect(has(spoken, "Down", "peak \(rate(8_400_000))"), "\(spoken)")
    }

    /// The order, hidden sections and colours are read from the keys 1.7.0 saved them under.
    @Test func aSavedLayoutAndColourAreUsed() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        let defaults = network.store.defaults
        // As 1.7.0 wrote them: its own section ids, and the new overview unknown to it.
        defaults.set(
            ["session", "traffic", "interfaces", "addresses", "publicAddress", "processes", "apps"],
            forKey: "dropdown.network.sections")
        defaults.set(["interfaces"], forKey: "dropdown.network.hidden")
        defaults.set("#00FF00FF", forKey: "dropdown.network.color.upload")
        let customization = NetworkDropdown.customization(
            settings: SettingsStore(defaults: defaults), preferences: NetworkPreferences(defaults: defaults))
        let shown = ["overview", "session", "traffic", "addresses", "publicAddress", "processes", "apps"]
        #expect(customization.visibleSectionIDs == shown)
        #expect(NSColor(customization.color(NetworkDropdown.upload)).usingColorSpace(.sRGB)?.greenComponent == 1)
    }

    @Test func aStoredRangeShowsTheRecordedDownAndUp() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("traffic")
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "network")
        let source = DropdownHistorySource(
            feature: "network", charts: network.monitor.historyCharts, selection: selection,
            load: { _, _ in
                let points = [0.0, 1].map { offset in
                    HistoryPoint(
                        time: Int64(Date().timeIntervalSince1970 - 600 * (2 - offset)), min: 0, average: 1e6, max: 2e6,
                        count: 1)
                }
                return .points(["network.download": points, "network.upload": points])
            },
            openWindow: {}, openSettings: {})
        let view = HostedView(network.monitor.detailView.environment(\.historySource, source))
        let spoken = try await view.elements { found in found.contains { $0.spoken.hasPrefix("Down, ") } }.map(\.spoken)
        #expect(has(spoken, "Time range, Last 24 hours"), "\(spoken)")
        #expect(has(spoken, "Down, "), "\(spoken)")
        #expect(has(spoken, "Up, "), "\(spoken)")
    }
}
