import Foundation
import NetworkFeature
import os

/// A public-address client that answers from a fixed script and makes no request.
///
/// Thread-safe without `@unchecked Sendable`: the request log sits behind a lock.
final class FakePublicAddress: PublicAddressProviding {
    private let answers: OSAllocatedUnfairLock<[IPFamily: Result<PublicAddressInfo, PublicAddressError>]>
    private let log = OSAllocatedUnfairLock<[IPFamily]>(initialState: [])

    /// Answers each family from `answers`; a family without an answer fails as unreachable.
    init(_ answers: [IPFamily: Result<PublicAddressInfo, PublicAddressError>] = [:]) {
        self.answers = OSAllocatedUnfairLock(initialState: answers)
    }

    /// Answers both families with the documentation fixtures.
    static func both() -> FakePublicAddress {
        FakePublicAddress([.ipv4: .success(.fixtureV4), .ipv6: .success(.fixtureV6)])
    }

    /// Every family asked for so far, in order.
    var requests: [IPFamily] { log.withLock { $0 } }

    /// How many times `family` was asked for.
    func requestCount(_ family: IPFamily) -> Int { requests.filter { $0 == family }.count }

    /// Replaces the answer for `family`.
    func answer(_ family: IPFamily, with result: Result<PublicAddressInfo, PublicAddressError>) {
        answers.withLock { $0[family] = result }
    }

    func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo {
        log.withLock { $0.append(family) }
        let answer = answers.withLock { $0[family] } ?? .failure(.connectionFailed)
        return try answer.get()
    }
}

extension PublicAddressInfo {
    /// The IPv4 fixture, with a documentation address in place of the real one.
    static let fixtureV4 = PublicAddressInfo(
        family: .ipv4, address: "203.0.113.7", countryCode: "IN", countryName: "India", regionName: "Maharashtra",
        asn: "55836", organization: "Reliance Jio Infocomm Limited")
    /// The IPv6 fixture, with a documentation address and a region that disagrees with IPv4's.
    static let fixtureV6 = PublicAddressInfo(
        family: .ipv6, address: "2001:db8::1", countryCode: "IN", countryName: "India", regionName: "Gujarat",
        asn: "55836", organization: "Reliance Jio Infocomm Limited")
}

/// geojs.io's answers as recorded, with documentation addresses and without the real place.
enum PublicAddressFixtures {
    static let ipv4 = Data(
        #"""
        {"accuracy":100,"area_code":"0","asn":55836,"city":"Example","continent_code":"AS","country":"India",\#
        "country_code":"IN","country_code3":"IND","ip":"203.0.113.7","latitude":"0.0000","longitude":"0.0000",\#
        "organization":"AS55836 Reliance Jio Infocomm Limited","organization_name":"Reliance Jio Infocomm Limited",\#
        "region":"Maharashtra","timezone":"Asia\/Kolkata"}
        """#.utf8)

    static let ipv6 = Data(
        #"""
        {"accuracy":50,"area_code":"0","asn":55836,"city":"Example","continent_code":"AS","country":"India",\#
        "country_code":"IN","country_code3":"IND","ip":"2001:db8::1","latitude":"0.0000","longitude":"0.0000",\#
        "organization":"AS55836 Reliance Jio Infocomm Limited","organization_name":"Reliance Jio Infocomm Limited",\#
        "region":"Gujarat","timezone":"Asia\/Kolkata"}
        """#.utf8)
}
