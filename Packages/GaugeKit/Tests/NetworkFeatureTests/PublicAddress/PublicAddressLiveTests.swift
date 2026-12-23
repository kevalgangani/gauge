import Foundation
import Testing

@testable import NetworkFeature

extension Tag {
    /// Tests that send real requests over the internet.
    @Tag static var network: Self
}

/// Live requests are opt-in: set `GAUGE_LIVE_NETWORK=1` to run tests tagged `.network`.
/// They never run by default, in CI or with `GAUGE_SKIP_HARDWARE`.
let runLiveNetwork =
    ProcessInfo.processInfo.environment["GAUGE_LIVE_NETWORK"] != nil
    && ProcessInfo.processInfo.environment["GAUGE_SKIP_HARDWARE"] == nil

@Suite struct PublicAddressLiveTests {
    @Test(.tags(.network), .enabled(if: runLiveNetwork)) func geoJSAnswersOverIPv4WithALocation() async throws {
        let info = try await GeoJSClient().lookUp(.ipv4)
        #expect(IPFamily.ipv4.parses(info.address))
        #expect(info.countryCode != nil)
        #expect(info.organization != nil)
    }

    /// Needs IPv6 without a VPN: the address read from the Mac is the one the service sees.
    @Test(.tags(.network), .enabled(if: runLiveNetwork)) func theIPv6AddressReadLocallyIsThePublicOne() async throws {
        let known = try await SingleRequestPublicAddress(service: GeoJSClient()).lookUp(.ipv6)
        let seen = try await GeoJSClient().lookUp(.ipv6)
        #expect(known.isReadLocally)
        #expect(!seen.isReadLocally)
        #expect(known.address == seen.address)
    }

    @Test func requestTargetsTheApprovedEndpoint() {
        #expect(GeoJSClient.host == "get.geojs.io")
        #expect(GeoJSClient.path == "/v1/ip/geo.json")
        #expect(ForcedFamilyHTTPS.timeout == .seconds(5))
    }
}
