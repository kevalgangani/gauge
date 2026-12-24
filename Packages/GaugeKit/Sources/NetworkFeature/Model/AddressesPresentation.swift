import Foundation
import SystemKit

/// One row under the local address or the VPN.
struct AddressEntry: Equatable, Identifiable {
    /// What the row shows.
    enum Kind: Equatable {
        /// The primary interface, for example "Wi-Fi (en0)".
        case interface
        /// A local IPv4 address.
        case ipv4
        /// A local IPv6 address.
        case ipv6
        /// The IPv4 router.
        case router
        /// The IPv6 router.
        case ipv6Router
        /// A DNS server.
        case dns
        /// Whether a VPN is connected.
        case vpn
    }

    let kind: Kind
    /// The text shown.
    let value: String

    var id: String { "\(kind)-\(value)" }

    /// Whether the row is an address that copies when clicked.
    var isCopyable: Bool { kind != .interface && kind != .vpn }

    /// The row's label.
    var label: LocalizedStringResource {
        switch kind {
        case .interface: LocalizedStringResource("Interface", bundle: .networkFeature)
        case .ipv4: LocalizedStringResource("IPv4", bundle: .networkFeature)
        case .ipv6: LocalizedStringResource("IPv6", bundle: .networkFeature)
        case .router: LocalizedStringResource("Router", bundle: .networkFeature)
        case .ipv6Router: LocalizedStringResource("IPv6 Router", bundle: .networkFeature)
        case .dns: LocalizedStringResource("DNS", bundle: .networkFeature)
        case .vpn: LocalizedStringResource("VPN", bundle: .networkFeature)
        }
    }

    /// What VoiceOver reads, for example "Router, 192.168.1.1".
    var spokenLabel: String {
        String(
            localized: "addressRow.spoken", defaultValue: "\(String(localized: label)), \(value)", bundle: .module)
    }
}

/// Turns the routing state into address rows. Pure, so it is tested without views.
///
/// Everything comes from the dynamic store; nothing is looked up on the network.
enum AddressesPresentation {
    /// The primary service's interface, addresses (IPv6 without link-local ones), routers
    /// and DNS servers, then whether a VPN is connected. Empty while nothing is known.
    static func entries(configuration: NetworkConfiguration?, ports: [HardwarePort]) -> [AddressEntry] {
        guard let configuration else { return [] }
        var entries: [AddressEntry] = []
        if let name = configuration.primaryInterface {
            entries.append(AddressEntry(kind: .interface, value: interfaceName(name, ports: ports)))
        }
        let primary = configuration.primaryServiceState
        entries += (primary?.ipv4 ?? []).map { AddressEntry(kind: .ipv4, value: $0) }
        entries += (primary?.ipv6 ?? []).filter { !NetworkConfiguration.isLinkLocal($0) }.map {
            AddressEntry(kind: .ipv6, value: $0)
        }
        if let router = configuration.ipv4Router { entries.append(AddressEntry(kind: .router, value: router)) }
        if let router = configuration.ipv6Router { entries.append(AddressEntry(kind: .ipv6Router, value: router)) }
        entries += configuration.dnsServers.map { AddressEntry(kind: .dns, value: $0) }
        entries.append(AddressEntry(kind: .vpn, value: vpnText(configuration.vpnInterface)))
        return entries
    }

    /// The primary service's first IPv4 address, else its first IPv6 one that isn't link-local.
    static func localAddress(_ configuration: NetworkConfiguration) -> String? {
        let primary = configuration.primaryServiceState
        return primary.flatMap { NetworkPresentation.preferredAddress(ipv4: $0.ipv4, ipv6: $0.ipv6) }
    }

    /// The addresses of the services on `interface`, such as a VPN's tunnel.
    static func addresses(of interface: String, in configuration: NetworkConfiguration) -> [AddressEntry] {
        let services = configuration.services.filter { $0.interfaceName == interface }
        return services.flatMap(\.ipv4).map { AddressEntry(kind: .ipv4, value: $0) }
            + services.flatMap(\.ipv6).filter { !NetworkConfiguration.isLinkLocal($0) }.map {
                AddressEntry(kind: .ipv6, value: $0)
            }
    }

    /// The name System Settings uses with the BSD name, for example "Wi-Fi (en0)"; the BSD
    /// name alone for an interface without a hardware port, such as a VPN tunnel.
    static func interfaceName(_ bsdName: String, ports: [HardwarePort]) -> String {
        guard let port = ports.first(where: { $0.bsdName == bsdName }), port.displayName != bsdName else {
            return bsdName
        }
        return String(localized: "\(port.displayName) (\(bsdName))", bundle: .module)
    }

    /// "Connected" or "Not connected".
    static func vpnState(isConnected: Bool) -> String {
        isConnected
            ? String(localized: "Connected", bundle: .module)
            : String(localized: "Not connected", bundle: .module)
    }

    /// "Connected (utun3)" or "Not connected".
    static func vpnText(_ interface: String?) -> String {
        guard let interface else { return vpnState(isConnected: false) }
        return String(localized: "Connected (\(interface))", bundle: .module)
    }
}
