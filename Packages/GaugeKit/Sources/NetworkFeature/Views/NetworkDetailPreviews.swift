import Foundation
import GaugeCore
import SwiftUI
import SystemKit
import os

/// A reader for previews: Wi-Fi and USB Ethernet connected with plausible, repeatable
/// traffic, a second Ethernet adapter not connected, or a failure on every read.
private final class PreviewNetworkReader: NetworkReading {
    private struct PreviewError: Error {}

    private static let origin = ContinuousClock.now
    private static let ports = [
        HardwarePort(bsdName: "en0", displayName: "Wi-Fi", kind: .wifi),
        HardwarePort(bsdName: "en7", displayName: "USB 10/100/1000 LAN", kind: .ethernet),
        HardwarePort(bsdName: "en5", displayName: "Thunderbolt Ethernet", kind: .ethernet),
    ]
    private static let wifi = WiFiState(
        interfaceName: "en0", isPoweredOn: true, ssid: "HomeNet", rssi: -52, transmitRateMbps: 866, channel: 36,
        band: .ghz5)

    private let fails: Bool
    private let reads = OSAllocatedUnfairLock(initialState: 0)

    init(fails: Bool = false) {
        self.fails = fails
    }

    func read(includeWiFi: Bool) throws -> NetworkSnapshot {
        guard !fails else { throw PreviewError() }
        let tick = reads.withLock { count in
            defer { count += 1 }
            return count
        }
        // Cumulative counters: a few hundred kB/s on Wi-Fi with bursts, a trickle on Ethernet.
        let burst = 0.5 + 0.5 * sin(Double(tick) / 3)
        let wifiIn = UInt32(truncatingIfNeeded: Int(Double(tick) * 2_400_000 * burst))
        let wifiOut = UInt32(truncatingIfNeeded: Int(Double(tick) * 300_000 * (1 - burst)))
        let interfaces = [
            InterfaceRecord(
                name: "en0", isUp: true, isRunning: true, isLoopback: false, bytesIn: wifiIn, bytesOut: wifiOut,
                lastChange: 0, ipv4: ["192.168.1.20"], ipv6: ["fe80::1%en0"]),
            InterfaceRecord(
                name: "en7", isUp: true, isRunning: true, isLoopback: false, bytesIn: UInt32(tick * 40_000),
                bytesOut: UInt32(tick * 9_000), lastChange: 0, ipv4: ["10.0.0.4"], ipv6: []),
            InterfaceRecord(
                name: "en5", isUp: true, isRunning: false, isLoopback: false, bytesIn: 0, bytesOut: 0, lastChange: 0,
                ipv4: [], ipv6: []),
        ]
        return NetworkSnapshot(
            interfaces: interfaces, ports: Self.ports, primaryInterface: "en0", wifi: includeWiFi ? Self.wifi : nil,
            timestamp: Self.origin + .seconds(tick))
    }
}

/// A public-address provider for previews that answers with documentation addresses.
private struct PreviewPublicAddress: PublicAddressProviding {
    func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo {
        PublicAddressInfo(
            family: family, address: family == .ipv4 ? "203.0.113.7" : "2001:db8::1", countryCode: "NZ",
            countryName: "New Zealand", regionName: "Wellington", asn: "64500", organization: "Example Networks")
    }
}

/// A watcher for previews that never reports a change.
private struct PreviewChangeWatcher: NetworkChangeWatching {
    func start(
        onConfigurationChange: @escaping @Sendable () -> Void, onReachabilityChange: @escaping @Sendable (Bool) -> Void
    ) -> Bool { true }
    func stop() {}
}

/// Wi-Fi on en0 with documentation addresses.
private struct PreviewConfigurationReader: NetworkConfigurationReading {
    func configuration() -> NetworkConfiguration {
        let wifi = ServiceAddressState(
            serviceID: "WIFI", interfaceName: "en0", ipv4: ["192.168.1.20"], ipv6: ["2001:db8::20"])
        return NetworkConfiguration(
            primaryInterface: "en0", primaryService: "WIFI", ipv4Router: "192.168.1.1", ipv6Router: "fe80::1",
            dnsServers: ["192.168.1.1"], services: [wifi])
    }
    func wifiName() -> String? { nil }
}

/// Two processes moving data.
private struct PreviewProcessReader: NetworkProcessReading {
    func read() async throws -> [ProcessTraffic] {
        [
            ProcessTraffic(pid: 1, name: "Safari", download: 1_250_000, upload: 42_000),
            ProcessTraffic(pid: 2, name: "Mail", download: 18_000, upload: 3_100),
        ]
    }
}

/// The Network dropdown fed by a ``PreviewNetworkReader`` until it has some history.
private struct NetworkDetailPreview: View {
    let model: NetworkModel
    private let sampleCount: Int
    /// In memory, so previews never read or write the real settings.
    let preferences = NetworkPreferences(
        defaults: MemoryDefaults() ?? .standard)

    /// The routing state as a Wi-Fi network with a router and DNS server.
    let localNetwork = LocalNetworkModel(
        watcher: PreviewChangeWatcher(), reader: PreviewConfigurationReader(), events: NetworkEvents())

    /// Two busy processes, without running nettop.
    let processes = NetworkProcessModel(reader: PreviewProcessReader())

    /// Lookups that never reach the network.
    let publicAddresses = PublicAddressModel(provider: PreviewPublicAddress())

    /// - Parameter sampleCount: How many samples to take; 0 leaves the dropdown in its loading state.
    init(fails: Bool = false, sampleCount: Int = 60) {
        self.sampleCount = sampleCount
        model = NetworkModel(reader: PreviewNetworkReader(fails: fails))
        model.includeWiFi = true
        preferences.showPublicAddress = true
        publicAddresses.open(network: nil)
        localNetwork.start()
        processes.open()
    }

    var body: some View {
        NetworkDetailView(
            model: model, preferences: preferences, publicAddresses: publicAddresses, localNetwork: localNetwork,
            processes: processes
        )
        .task {
            for _ in 0..<sampleCount {
                await model.sample()
            }
        }
    }
}

#Preview("Wi-Fi and Ethernet, light") { NetworkDetailPreview().preferredColorScheme(.light) }

#Preview("Wi-Fi and Ethernet, dark") { NetworkDetailPreview().preferredColorScheme(.dark) }

#Preview("Unavailable, light") { NetworkDetailPreview(fails: true).preferredColorScheme(.light) }

#Preview("Unavailable, dark") { NetworkDetailPreview(fails: true).preferredColorScheme(.dark) }

#Preview("Loading, light") { NetworkDetailPreview(sampleCount: 0).preferredColorScheme(.light) }
