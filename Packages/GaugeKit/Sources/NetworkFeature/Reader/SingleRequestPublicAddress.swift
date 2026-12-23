import Darwin
import SystemKit

/// Reads the address the Mac sends from, without asking anyone.
protocol OutgoingAddressReading: Sendable {
    /// The IPv4 source address, or `nil` without an IPv4 route.
    func ipv4() -> OutgoingAddress?
    /// The IPv6 source address, or `nil` without an IPv6 route.
    func ipv6() -> OutgoingAddress?
}

/// The real Mac's outgoing addresses.
struct SystemOutgoingAddressReader: OutgoingAddressReading {
    func ipv4() -> OutgoingAddress? { OutgoingAddress.ipv4() }
    func ipv6() -> OutgoingAddress? { OutgoingAddress.ipv6() }
}

/// Makes a round of lookups one request to one service, instead of one per family.
///
/// A service sees only the address it is asked from, so it can't report both families at
/// once. IPv6 needs no asking, though: it isn't translated on the way, so the address the Mac
/// sends from is the public one. The service is asked over IPv4, which brings the location
/// and provider, and the IPv6 address is read from the Mac.
///
/// The service is asked over IPv6 as well only when the Mac's own address can't be trusted
/// (a VPN's, whose far end sends from another address, or a private one), or when there is no
/// IPv4, so that answer is the only one that says where the address is. Without a route for a
/// family its request fails before anything is sent.
struct SingleRequestPublicAddress: PublicAddressProviding {
    private let service: any PublicAddressProviding
    private let reader: any OutgoingAddressReading

    init(service: any PublicAddressProviding, reader: any OutgoingAddressReading = SystemOutgoingAddressReader()) {
        self.service = service
        self.reader = reader
    }

    func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo {
        if family == .ipv6, hasIPv4, let address = publicIPv6 {
            return PublicAddressInfo(readLocally: address)
        }
        return try await service.lookUp(family)
    }

    /// Whether the Mac has an IPv4 address it can reach the internet from. A self-assigned
    /// one (169.254.0.0/16) means the network gave it none.
    private var hasIPv4: Bool {
        guard let address = reader.ipv4()?.address else { return false }
        return !address.hasPrefix("169.254.") && address != "0.0.0.0"
    }

    /// The IPv6 address the Mac sends from, when that is also what the internet sees.
    private var publicIPv6: String? {
        guard let outgoing = reader.ipv6(), let interface = outgoing.interfaceName,
            !NetworkConfiguration.isTunnel(interface), Self.isGlobal(outgoing.address)
        else { return nil }
        return outgoing.address
    }

    /// Whether `address` is IPv6 global unicast (2000::/3), so not a private (fc00::/7) or
    /// link-local one.
    static func isGlobal(_ address: String) -> Bool {
        var parsed = in6_addr()
        guard IPFamily.ipv6.parses(address), inet_pton(AF_INET6, address, &parsed) == 1 else { return false }
        return withUnsafeBytes(of: parsed) { $0[0] & 0xE0 == 0x20 }
    }
}

extension PublicAddressInfo {
    /// An IPv6 address read from this Mac, so without a location or provider.
    init(readLocally address: String) {
        self.init(
            family: .ipv6, address: address, countryCode: nil, countryName: nil, regionName: nil, asn: nil,
            organization: nil, isReadLocally: true)
    }
}
