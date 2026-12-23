import Foundation
import Testing

@testable import NetworkFeature

@Suite struct GeoJSResponseTests {
    @Test func decodesTheIPv4Fixture() throws {
        #expect(try GeoJSResponse.decode(PublicAddressFixtures.ipv4, family: .ipv4) == .fixtureV4)
    }

    @Test func decodesTheIPv6Fixture() throws {
        #expect(try GeoJSResponse.decode(PublicAddressFixtures.ipv6, family: .ipv6) == .fixtureV6)
    }

    @Test(arguments: [#"{"ip":"203.0.113.7","#, "[]", #"{"country":"India"}"#, #"{"ip":7}"#])
    func rejectsMalformedJSON(_ json: String) {
        #expect(throws: PublicAddressError.malformedResponse) {
            try GeoJSResponse.decode(Data(json.utf8), family: .ipv4)
        }
    }

    @Test(arguments: [
        ("203.0.113.999", IPFamily.ipv4),
        ("2001:db8::1", .ipv4),
        ("203.0.113.7", .ipv6),
        ("fe80::1%en0", .ipv6),
        ("<script>", .ipv4),
        ("203.0.113.7, 10.0.0.1", .ipv4),
        ("", .ipv4),
    ])
    func rejectsAnInvalidAddress(_ address: String, _ family: IPFamily) {
        #expect(throws: PublicAddressError.invalidAddress) {
            try GeoJSResponse.decode(Data(#"{"ip":"\#(address)"}"#.utf8), family: family)
        }
    }

    /// What the service sends for an address it can't place, recorded.
    @Test func standInsForUnknownAreDropped() throws {
        let json = """
            {"area_code":"0","asn":64512,"ip":"203.0.113.7","latitude":"nil","longitude":"nil","region":"nil",\
            "organization":"AS64512 Unknown","organization_name":"Unknown"}
            """
        let info = try GeoJSResponse.decode(Data(json.utf8), family: .ipv4)
        #expect(info.address == "203.0.113.7")
        #expect(info.asn == nil)
        #expect(info.organization == nil)
        #expect(info.regionName == nil)
        #expect(info.countryName == nil)
        #expect(info.countryCode == nil)
        #expect(!info.isReadLocally)
    }

    @Test func capsLongTextAndDropsBadCodes() throws {
        let long = String(repeating: "x", count: 500)
        let json = """
            {"ip":"203.0.113.7","country":"\(long)","country_code":"I1","region":"  ","asn":"AS12",\
            "organization_name":"\(long)","extra":{"nested":[1,2]}}
            """
        let info = try GeoJSResponse.decode(Data(json.utf8), family: .ipv4)
        #expect(info.countryName?.count == PublicAddressResponse.maxTextLength)
        #expect(info.organization?.count == PublicAddressResponse.maxTextLength)
        #expect(info.countryCode == nil)
        #expect(info.regionName == nil)
        #expect(info.asn == nil)
    }

    @Test func acceptsATextASNAndIgnoresWronglyTypedOptionalFields() throws {
        let json = #"{"ip":"203.0.113.7","asn":"55836","country":7,"country_code":"in","region":[]}"#
        let info = try GeoJSResponse.decode(Data(json.utf8), family: .ipv4)
        #expect(info.asn == "55836")
        #expect(info.countryName == nil)
        #expect(info.countryCode == "IN")
        #expect(info.regionName == nil)
    }

    @Test func rejectsAnOversizedBody() {
        let body = Data(repeating: UInt8(ascii: " "), count: PublicAddressResponse.maxBodyBytes + 1)
        #expect(throws: PublicAddressError.malformedResponse) { try GeoJSResponse.decode(body, family: .ipv4) }
    }
}
