import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import NetworkFeature
@testable import SystemKit

/// A made-up Mac on a made-up network: Wi-Fi in use, an Ethernet port without a cable and a VPN.
/// Every address is from a private or documentation range.
@MainActor
struct MadeUpNetwork {
    static let configuration = NetworkConfiguration(
        primaryInterface: "en0", primaryService: "wifi", ipv4Router: "192.168.1.1", ipv6Router: nil,
        dnsServers: ["192.168.1.1"],
        services: [
            ServiceAddressState(
                serviceID: "wifi", interfaceName: "en0", ipv4: ["192.168.1.42"], ipv6: ["2001:db8::42", "fe80::1"],
                ipv4Router: "192.168.1.1"),
            ServiceAddressState(serviceID: "vpn", interfaceName: "utun4", ipv4: ["10.8.0.2"]),
        ])

    static var snapshots: [Result<NetworkSnapshot, any Error>] {
        let ports: [HardwarePort] = [.en0Wifi, HardwarePort(bsdName: "en7", displayName: "Ethernet", kind: .ethernet)]
        let wifi = WiFiState(
            interfaceName: "en0", isPoweredOn: true, ssid: "Home Wi-Fi", rssi: -52, transmitRateMbps: 866,
            channel: 44, band: .ghz5)
        return [0, 1].map { second in
            let inUse = record(
                "en0", in: UInt32(second) * 8_400_000, out: UInt32(second) * 1_200_000, ipv4: ["192.168.1.42"])
            return .success(snapshot([inUse], ports: ports, primary: "en0", wifi: wifi, at: second))
        }
    }

    let store = TestDefaults()
    let preferences: NetworkPreferences
    let monitor: NetworkMonitor
    let processReader: FakeProcessReader

    /// The sample processes as apps that run, so their rows open, as real ones do.
    static let owners: ProcessOwners = {
        var processes: [Int32: ProcessOwners.Process] = [:]
        var apps: [String: ProcessOwners.App] = [:]
        for (pid, name) in [(Int32(11), "Browser"), (12, "Photos")] {
            let path = "/Applications/\(name).app"
            let identity = ProcessIdentity(pid: pid, startedAt: 1)
            processes[pid] = .init(identity: identity, executablePath: nil, appPath: path, mayQuit: true)
            apps[path] = .init(name: name, mainPIDs: [pid], showTargets: [identity], quitTargets: [identity])
        }
        return ProcessOwners(processes: processes, apps: apps)
    }()

    init(
        configuration: NetworkConfiguration = configuration,
        processes: [ProcessTraffic] = [
            ProcessTraffic(pid: 11, name: "Browser", download: 7_600_000, upload: 310_000),
            ProcessTraffic(pid: 12, name: "Photos", download: 620_000, upload: 840_000),
        ],
        snapshots: [Result<NetworkSnapshot, any Error>] = snapshots,
        publicAddress: FakePublicAddress = .both(), locationAccess: FakeLocationAccess = FakeLocationAccess(),
        wifiName: String? = "Home Wi-Fi"
    ) {
        preferences = NetworkPreferences(defaults: store.defaults)
        processReader = FakeProcessReader([.success(processes)], owners: Self.owners)
        monitor = NetworkMonitor(
            reader: FakeNetworkReader(snapshots), preferences: preferences,
            locationAccess: locationAccess, publicAddress: publicAddress,
            changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(configuration, wifiName: wifiName),
            processReader: processReader,
            settings: SettingsStore(defaults: store.defaults))
    }

    /// Reads everything the dropdown shows, as opening it does.
    func read() async throws {
        monitor.localNetwork.start()
        await monitor.model.sample()
        await monitor.model.sample()
        monitor.processes.open()
        if preferences.showPublicAddress { monitor.publicAddresses.open(network: nil) }
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline,
            monitor.localNetwork.configuration == nil || monitor.processes.processes == nil
                || (preferences.showPublicAddress && monitor.publicAddresses.section.isLoading)
        {
            try await Task.sleep(for: .milliseconds(5))
        }
        monitor.processes.close()
    }

    func shown(_ sectionID: String) throws {
        let customization = try #require(monitor.dropdownCustomization)
        for other in NetworkDropdown.sections.map(\.id) {
            customization.setShown(other == sectionID, sectionID: other)
        }
    }

    /// Everything VoiceOver reads in the dropdown.
    func spoken() async throws -> [String] { try await spoken(monitor.detailView) }

    func spoken(_ view: some View) async throws -> [String] {
        // The space that keeps a number with its unit reads as any other.
        try await HostedView(view).elements().map {
            $0.spoken.replacingOccurrences(of: "\u{00A0}", with: " ")
        }
    }
}
