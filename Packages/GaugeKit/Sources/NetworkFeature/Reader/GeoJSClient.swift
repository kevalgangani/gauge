import Foundation

/// Looks up the public address with one HTTPS request to geojs.io, over ``ForcedFamilyHTTPS``.
///
/// - Terms: https://www.geojs.io/tos/ (free, open source, no key, no sign-up).
/// - Limit: none stated; the terms ask for no excessive use. Gauge sends one request every
///   10 minutes and after a network change, plus manual refreshes at most every 3 s.
/// - Privacy: https://www.geojs.io/privacy/ (no access logs; anonymised error logs).
/// - Sent: a GET for `/v1/ip/geo.json` with only `Host`, `Connection` and `Accept` headers;
///   the service sees the Mac's public address, as with any connection.
/// - Answers: the address with its country, region and network operator, over either family.
public struct GeoJSClient: PublicAddressProviding {
    /// The service's name as the footnotes write it. Not localized.
    static let name = "geojs.io"
    /// The service's host, which answers over both families.
    static let host = "get.geojs.io"
    /// The JSON endpoint, which describes the caller when given no address.
    static let path = "/v1/ip/geo.json"

    private let transport: any HTTPSFetching

    /// Creates the client.
    public init() {
        self.init(transport: ForcedFamilyHTTPS())
    }

    /// Creates the client over `transport`; tests answer with recorded responses.
    init(transport: any HTTPSFetching) {
        self.transport = transport
    }

    /// The public address seen over `family`, with its location and provider.
    public func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo {
        let body = try await transport.get(host: Self.host, path: Self.path, over: family)
        return try GeoJSResponse.decode(body, family: family)
    }
}

/// Decodes and validates geojs.io's JSON answer, which is untrusted input.
///
/// The address must parse as the family asked for. Text is trimmed and capped, malformed
/// optional fields are dropped, and unknown fields are ignored. For what it can't place the
/// service sends stand-ins ("Unknown", "nil", AS64512), which are dropped too.
enum GeoJSResponse {
    /// The private-use number the service sends for an address without a known operator.
    private static let unknownASN = "64512"
    private static let standIns: Set<String> = ["unknown", "nil", "null"]

    /// The validated information in `data`, which answered a request over `family`.
    static func decode(_ data: Data, family: IPFamily) throws(PublicAddressError) -> PublicAddressInfo {
        guard data.count <= PublicAddressResponse.maxBodyBytes,
            let payload = try? JSONDecoder().decode(GeoJSPayload.self, from: data)
        else { throw .malformedResponse }
        guard family.parses(payload.ip) else { throw .invalidAddress }
        let asn = PublicAddressResponse.asn(payload.asn)
        return PublicAddressInfo(
            family: family, address: payload.ip, countryCode: PublicAddressResponse.countryCode(payload.countryCode),
            countryName: known(payload.country), regionName: known(payload.region),
            asn: asn == unknownASN ? nil : asn, organization: known(payload.organization))
    }

    /// `text` capped, or `nil` when it is empty or a stand-in for "not known".
    private static func known(_ text: String?) -> String? {
        guard let text = PublicAddressResponse.capped(text), !standIns.contains(text.lowercased()) else { return nil }
        return text
    }
}

/// The fields Gauge uses. Every other field in the answer is ignored.
private struct GeoJSPayload: Decodable {
    let ip: String  // swiftlint:disable:this identifier_name
    let country: String?
    let countryCode: String?
    let region: String?
    let asn: String?
    let organization: String?

    private enum CodingKeys: String, CodingKey {
        case ip, country, region, asn  // swiftlint:disable:this identifier_name
        case countryCode = "country_code"
        case organization = "organization_name"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ip = try container.decode(String.self, forKey: .ip)
        country = Self.text(container, .country)
        countryCode = Self.text(container, .countryCode)
        region = Self.text(container, .region)
        organization = Self.text(container, .organization)
        // The service sends the number as a JSON number; accept a string too.
        let number = (try? container.decodeIfPresent(Int.self, forKey: .asn)) ?? nil
        asn = number.map(String.init) ?? Self.text(container, .asn)
    }

    /// An optional string, or `nil` when it is missing, null or not a string.
    private static func text(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        (try? container.decodeIfPresent(String.self, forKey: key)) ?? nil
    }
}
