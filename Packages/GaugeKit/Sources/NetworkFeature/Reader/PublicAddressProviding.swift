import Darwin

/// An IP address family, which the public-address lookup forces per request.
public enum IPFamily: Sendable, Hashable, CaseIterable {
    /// IPv4.
    case ipv4
    /// IPv6.
    case ipv6

    /// Whether `text` is a literal address of this family, with no scope or port.
    func parses(_ text: String) -> Bool {
        // Only digits, hex letters, dots and colons: no scope ("%en0"), port or brackets.
        guard !text.isEmpty, text.count <= Self.maxAddressLength,
            text.allSatisfy({ $0.isHexDigit || $0 == "." || $0 == ":" })
        else { return false }
        switch self {
        case .ipv4:
            var address = in_addr()
            return inet_pton(AF_INET, text, &address) == 1
        case .ipv6:
            var address = in6_addr()
            return inet_pton(AF_INET6, text, &address) == 1
        }
    }

    /// The longest textual address of either family (an IPv4-mapped IPv6 address).
    static let maxAddressLength = 45
}

/// The Mac's public address in one family, with where the service places it and who runs it.
///
/// Every field a service sent has already been validated and capped.
public struct PublicAddressInfo: Sendable, Equatable {
    /// The family the address belongs to.
    public let family: IPFamily
    /// The address, for example "203.0.113.7".
    public let address: String
    /// The ISO 3166-1 alpha-2 country code in upper case, for example "IN".
    public let countryCode: String?
    /// The country's name, for example "India".
    public let countryName: String?
    /// The region or state, for example "Maharashtra".
    public let regionName: String?
    /// The autonomous system number as digits, for example "55836".
    public let asn: String?
    /// The organisation that runs the autonomous system, usually the provider.
    public let organization: String?
    /// Whether the address was read from this Mac, so no service was asked and nothing says
    /// where it is.
    public let isReadLocally: Bool

    /// Creates the information for one family.
    public init(
        family: IPFamily, address: String, countryCode: String?, countryName: String?, regionName: String?,
        asn: String?, organization: String?, isReadLocally: Bool = false
    ) {
        self.family = family
        self.address = address
        self.countryCode = countryCode
        self.countryName = countryName
        self.regionName = regionName
        self.asn = asn
        self.organization = organization
        self.isReadLocally = isReadLocally
    }
}

/// Why a public-address lookup failed.
public enum PublicAddressError: Error, Equatable, Sendable {
    /// No route or connection for the family (for example, no IPv6), or the connection broke.
    case connectionFailed
    /// No complete answer within the timeout.
    case timedOut
    /// The lookup was cancelled because the dropdown closed.
    case cancelled
    /// The service answered with a status other than 200 or 429.
    case httpStatus(Int)
    /// The service is limiting requests (HTTP 429).
    case rateLimited
    /// The response wasn't valid HTTP or JSON, or was too large.
    case malformedResponse
    /// The reported address isn't a valid address of the requested family.
    case invalidAddress
}

/// Looks up the Mac's public address in one family.
///
/// ``NetworkMonitor`` asks only while "Show public IP address" is on. The app uses
/// ``GeoJSClient`` through ``SingleRequestPublicAddress``; tests inject a fake, so they make
/// no requests. Nothing else in the Network feature makes requests.
public protocol PublicAddressProviding: Sendable {
    /// The public address seen when connecting over `family`. Throws a ``PublicAddressError``.
    func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo
}
