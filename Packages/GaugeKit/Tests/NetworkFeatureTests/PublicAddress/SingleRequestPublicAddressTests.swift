import Foundation
import SystemKit
import Testing

@testable import NetworkFeature

/// Outgoing addresses from a script instead of the Mac's routing table.
private struct FakeOutgoingAddresses: OutgoingAddressReading {
    var v4: OutgoingAddress? = OutgoingAddress(address: "192.168.1.20", interfaceName: "en0")
    var v6: OutgoingAddress?

    func ipv4() -> OutgoingAddress? { v4 }
    func ipv6() -> OutgoingAddress? { v6 }
}

@Suite struct SingleRequestPublicAddressTests {
    private static let ownIPv6 = "2606:4700::20"

    private func answers(
        _ service: FakePublicAddress, _ reader: FakeOutgoingAddresses
    ) async throws -> (ipv4: PublicAddressInfo?, ipv6: PublicAddressInfo?) {
        let client = SingleRequestPublicAddress(service: service, reader: reader)
        return (try? await client.lookUp(.ipv4), try? await client.lookUp(.ipv6))
    }

    @Test func aRoundIsOneRequestWithTheIPv6AddressReadFromTheMac() async throws {
        let service = FakePublicAddress.both()
        let reader = FakeOutgoingAddresses(v6: .init(address: Self.ownIPv6, interfaceName: "en0"))
        let (ipv4, ipv6) = try await answers(service, reader)
        #expect(service.requests == [.ipv4])
        #expect(ipv4 == .fixtureV4)
        #expect(ipv6?.address == Self.ownIPv6)
        #expect(ipv6?.family == .ipv6)
        #expect(ipv6?.isReadLocally == true)
        #expect(ipv6?.countryCode == nil)
    }

    /// Some VPNs (Cloudflare WARP) give the Mac an address that looks public and send from another.
    @Test(arguments: ["utun4", "ipsec0", "ppp0"])
    func aVPNsAddressIsAskedOfTheService(interface: String) async throws {
        let service = FakePublicAddress.both()
        let reader = FakeOutgoingAddresses(v6: .init(address: Self.ownIPv6, interfaceName: interface))
        let (_, ipv6) = try await answers(service, reader)
        #expect(service.requests == [.ipv4, .ipv6])
        #expect(ipv6 == .fixtureV6)
    }

    @Test(arguments: ["fd12:3456::1", "fe80::1", "fe80::1%en0", "::1", "not an address"])
    func anAddressThatIsNotPublicIsAskedOfTheService(address: String) async throws {
        let service = FakePublicAddress.both()
        let reader = FakeOutgoingAddresses(v6: .init(address: address, interfaceName: "en0"))
        let (_, ipv6) = try await answers(service, reader)
        #expect(service.requests == [.ipv4, .ipv6])
        #expect(ipv6 == .fixtureV6)
    }

    @Test func anAddressNoInterfaceListsIsAskedOfTheService() async throws {
        let service = FakePublicAddress.both()
        let reader = FakeOutgoingAddresses(v6: .init(address: Self.ownIPv6, interfaceName: nil))
        _ = try await answers(service, reader)
        #expect(service.requests == [.ipv4, .ipv6])
    }

    /// Without IPv4 the IPv6 answer is the only one that says where the address is.
    @Test(arguments: [nil, "169.254.10.20", "0.0.0.0"])
    func withoutIPv4TheLocationComesOverIPv6(ipv4 address: String?) async throws {
        let service = FakePublicAddress([.ipv6: .success(.fixtureV6)])
        let reader = FakeOutgoingAddresses(
            v4: address.map { .init(address: $0, interfaceName: "en0") },
            v6: .init(address: Self.ownIPv6, interfaceName: "en0"))
        let (ipv4, ipv6) = try await answers(service, reader)
        #expect(ipv4 == nil)
        #expect(ipv6 == .fixtureV6)
        #expect(ipv6?.isReadLocally == false)
    }

    @Test func withoutIPv6TheServicesFailureIsPassedOn() async {
        let service = FakePublicAddress([.ipv4: .success(.fixtureV4)])
        let client = SingleRequestPublicAddress(service: service, reader: FakeOutgoingAddresses())
        await #expect(throws: PublicAddressError.connectionFailed) { try await client.lookUp(.ipv6) }
    }

    @Test func aFailedIPv4LookupIsNotAnsweredFromTheMac() async {
        let service = FakePublicAddress([.ipv4: .failure(.timedOut)])
        let client = SingleRequestPublicAddress(service: service, reader: FakeOutgoingAddresses())
        await #expect(throws: PublicAddressError.timedOut) { try await client.lookUp(.ipv4) }
    }

    @Test func onlyGlobalUnicastCountsAsPublic() {
        #expect(SingleRequestPublicAddress.isGlobal("2a00:1450::1"))
        #expect(SingleRequestPublicAddress.isGlobal("3fff::1"))
        #expect(!SingleRequestPublicAddress.isGlobal("4000::1"))
        #expect(!SingleRequestPublicAddress.isGlobal("fc00::1"))
        #expect(!SingleRequestPublicAddress.isGlobal("203.0.113.7"))
        #expect(!SingleRequestPublicAddress.isGlobal(""))
    }
}
