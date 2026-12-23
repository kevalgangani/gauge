import Testing

@testable import SystemKit

/// Reads the real routing table. A family without a route (IPv6 on many networks and in CI)
/// reads as `nil`, which is right too.
@Suite struct OutgoingAddressTests {
    @Test func theAddressBelongsToTheInterfaceItNames() throws {
        let interfaces = try NetworkInterfaces.current()
        for outgoing in [OutgoingAddress.ipv4(), OutgoingAddress.ipv6()].compactMap({ $0 }) {
            let name = try #require(outgoing.interfaceName)
            let owner = try #require(interfaces.first { $0.name == name })
            #expect((owner.ipv4 + owner.ipv6).contains(outgoing.address))
            #expect(owner.isUp)
            #expect(!owner.isLoopback)
        }
    }

    @Test func eachFamilyReadsItsOwnKindOfAddress() {
        #expect(OutgoingAddress.ipv4()?.address.contains(":") != true)
        #expect(OutgoingAddress.ipv6()?.address.contains(".") != true)
    }
}
