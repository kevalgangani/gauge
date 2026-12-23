import Foundation
import SystemKit
import Testing

@testable import NetworkFeature

/// Wi-Fi on en0, associated with "HomeNet" on channel 36.
private let homeWiFi = WiFiState(
    interfaceName: "en0", isPoweredOn: true, ssid: "HomeNet", rssi: -52, transmitRateMbps: 866, channel: 36,
    band: .ghz5)

@Suite struct NetworkPresentationTests {
    private let ports: [HardwarePort] = [.en0Wifi, .en5Ethernet, .en7Ethernet]

    private func rows(
        _ records: [InterfaceRecord], ports: [HardwarePort]? = nil, primary: String? = nil, wifi: WiFiState? = nil,
        usage: NetworkUsage? = nil, showInactive: Bool = true, showWiFiName: Bool = false
    ) -> [InterfaceRow] {
        NetworkPresentation.rows(
            snapshot: snapshot(records, ports: ports ?? self.ports, primary: primary, wifi: wifi, at: 0), usage: usage,
            showInactive: showInactive, showWiFiName: showWiFiName)
    }

    @Test func connectedMeansUpRunningWithAnAddress() throws {
        let rate = InterfaceRate(name: "en0", download: 10, upload: 5)
        let usage = NetworkUsage(interfaces: [rate], download: 10, upload: 5, receivedBytes: 10, sentBytes: 5)
        let result = rows(
            [
                record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"]),
                record("en5", in: 0, out: 0, isRunning: false),
            ], usage: usage)
        let en0 = try #require(result.first { $0.id == "en0" })
        #expect(en0.state == .connected(rate: rate, address: "192.168.1.20"))
        #expect(en0.displayName == "Wi-Fi")
        #expect(en0.kind == .wifi)
        #expect(result.first { $0.id == "en5" }?.state == .notConnected)
    }

    @Test func runningWithoutAnAddressIsNotConnected() {
        let result = rows([record("en5", in: 0, out: 0)], ports: [.en5Ethernet])
        #expect(result.map(\.state) == [.notConnected])
    }

    @Test func portWithoutAnInterfaceIsNotConnected() {
        #expect(rows([], ports: [.en5Ethernet]).map(\.state) == [.notConnected])
    }

    @Test func primaryComesFirstThenConnectedThenNotConnected() {
        let result = rows(
            [
                record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"]),
                record("en5", in: 0, out: 0, isRunning: false),
                record("en7", in: 0, out: 0, ipv4: ["10.0.0.4"]),
            ], primary: "en7")
        #expect(result.map(\.id) == ["en7", "en0", "en5"])
    }

    @Test func inactiveAdaptersHiddenWhenOff() {
        let result = rows(
            [record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"]), record("en5", in: 0, out: 0, isRunning: false)],
            showInactive: false)
        #expect(result.map(\.id) == ["en0"])
        #expect(!result.contains { $0.state == .notConnected })
    }

    @Test func wifiPoweredOffShowsOff() {
        var off = homeWiFi
        off.isPoweredOn = false
        let result = rows([record("en0", in: 0, out: 0, isRunning: false)], ports: [.en0Wifi], wifi: off)
        #expect(result.first?.state == .off)
        #expect(result.first?.wifiDetail == nil)
    }

    @Test func wifiOffRowIsHiddenWithInactiveAdapters() {
        var off = homeWiFi
        off.isPoweredOn = false
        let result = rows(
            [record("en0", in: 0, out: 0, isRunning: false), record("en7", in: 0, out: 0, ipv4: ["10.0.0.4"])],
            ports: [.en0Wifi, .en7Ethernet], wifi: off, showInactive: false)
        #expect(result.map(\.id) == ["en7"])
    }

    /// Ports shaped like an Apple Silicon MacBook's: hidden anpi "Ethernet Adapter" ports and
    /// Thunderbolt Bridge members are Ethernet-typed, up and running, yet back no service.
    @Test func appleSiliconPhantomPortsAreNotListed() {
        let phantoms = ["en4", "en5", "en6"].map {
            HardwarePort(
                bsdName: $0, displayName: "Ethernet Adapter (\($0))", kind: .ethernet, hasNetworkService: false)
        }
        let bridgeMembers = (1...3).map {
            HardwarePort(
                bsdName: "en\($0)", displayName: "Thunderbolt \($0)", kind: .ethernet, hasNetworkService: false)
        }
        let usbLAN = HardwarePort(bsdName: "en11", displayName: "USB 10/100 LAN", kind: .ethernet)
        let ports = phantoms + [HardwarePort.bridge0, .en0Wifi] + bridgeMembers + [usbLAN]
        let records =
            [record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"]), record("bridge0", in: 0, out: 0)]
            + (1...6).map { record("en\($0)", in: 0, out: 0) } + [record("en11", in: 0, out: 0, isRunning: false)]
        let result = rows(records, ports: ports, primary: "en0")
        #expect(result.map(\.id) == ["en0", "en11"])
        #expect(result.last?.state == .notConnected)
    }

    @Test func connectedPortIsListedEvenWithoutAService() {
        let port = HardwarePort(bsdName: "en5", displayName: "Ethernet", kind: .ethernet, hasNetworkService: false)
        let result = rows([record("en5", in: 0, out: 0, ipv4: ["10.0.0.9"])], ports: [port])
        #expect(result.map(\.id) == ["en5"])
    }

    @Test func onlyWiFiAndEthernetPortsAreListed() {
        let result = rows(
            [
                record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"]),
                record("bridge0", in: 0, out: 0, ipv4: ["10.1.1.1"]),
                record("utun3", in: 0, out: 0, ipv4: ["10.8.0.2"]),
            ], ports: [.en0Wifi, .bridge0])
        #expect(result.map(\.id) == ["en0"])
    }

    @Test func connectedWiFiCarriesItsDetail() {
        let result = rows(
            [record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"])], ports: [.en0Wifi], wifi: homeWiFi,
            showWiFiName: true)
        #expect(result.first?.wifiDetail == "HomeNet · −52 dBm · 866 Mbps · Channel 36 (5 GHz)")
    }

    @Test func noSnapshotMeansNoRows() {
        #expect(
            NetworkPresentation.rows(snapshot: nil, usage: nil, showInactive: true, showWiFiName: false).isEmpty)
    }

    @Test func preferredAddressSkipsLinkLocal() {
        #expect(NetworkPresentation.preferredAddress(ipv4: ["192.168.1.20"], ipv6: ["2001:db8::5"]) == "192.168.1.20")
        #expect(NetworkPresentation.preferredAddress(ipv4: [], ipv6: ["fe80::1%en0", "2001:db8::5"]) == "2001:db8::5")
        #expect(NetworkPresentation.preferredAddress(ipv4: [], ipv6: ["fe80::1%en0"]) == nil)
    }

    @Test func wifiDetailHidesTheNameUnlessAllowed() {
        #expect(NetworkPresentation.wifiDetail(homeWiFi, showName: false) == "−52 dBm · 866 Mbps · Channel 36 (5 GHz)")
        #expect(
            NetworkPresentation.wifiDetail(homeWiFi, showName: true)
                == "HomeNet · −52 dBm · 866 Mbps · Channel 36 (5 GHz)")
        let unassociated = WiFiState(
            interfaceName: "en0", isPoweredOn: true, ssid: nil, rssi: nil, transmitRateMbps: nil, channel: nil,
            band: nil)
        #expect(NetworkPresentation.wifiDetail(unassociated, showName: true) == "Not Connected")
    }

    @Test func wifiDetailNamesEveryBand() {
        var wifi = homeWiFi
        wifi.band = .ghz2_4
        wifi.channel = 6
        #expect(NetworkPresentation.wifiDetail(wifi, showName: false) == "−52 dBm · 866 Mbps · Channel 6 (2.4 GHz)")
        wifi.band = .ghz6
        #expect(NetworkPresentation.wifiDetail(wifi, showName: false)?.hasSuffix("(6 GHz)") == true)
        wifi.band = nil
        #expect(NetworkPresentation.wifiDetail(wifi, showName: false)?.hasSuffix("Channel 6") == true)
    }
}
