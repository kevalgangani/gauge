import Foundation
import Testing
import os

@testable import NetworkFeature

/// A transport that answers every GET with one recorded raw HTTP response, or an error,
/// and logs what was asked. Nothing is sent.
final class RecordedTransport: HTTPSFetching {
    struct Request: Equatable {
        let host: String
        let path: String
        let family: IPFamily
    }

    private let answer: Result<Data, PublicAddressError>
    private let log = OSAllocatedUnfairLock<[Request]>(initialState: [])

    init(status: String = "200 OK", body: String) {
        let text = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n\(body)"
        answer = .success(Data(text.utf8))
    }

    init(failing error: PublicAddressError) {
        answer = .failure(error)
    }

    var requests: [Request] { log.withLock { $0 } }

    func fetch(host: String, path: String, over family: IPFamily) async throws(PublicAddressError) -> Data {
        log.withLock { $0.append(Request(host: host, path: path, family: family)) }
        return try answer.get()
    }
}

private let body = String(bytes: PublicAddressFixtures.ipv4, encoding: .utf8) ?? ""

@Suite struct GeoJSClientTests {
    @Test func oneRequestBringsTheAddressAndLocation() async throws {
        let transport = RecordedTransport(body: body)
        let info = try await GeoJSClient(transport: transport).lookUp(.ipv4)
        #expect(info == .fixtureV4)
        #expect(transport.requests == [.init(host: "get.geojs.io", path: "/v1/ip/geo.json", family: .ipv4)])
    }

    @Test func theSameHostIsAskedOverIPv6() async throws {
        let transport = RecordedTransport(body: #"{"ip":"2001:db8::1"}"#)
        let info = try await GeoJSClient(transport: transport).lookUp(.ipv6)
        #expect(info.address == "2001:db8::1")
        #expect(transport.requests == [.init(host: "get.geojs.io", path: "/v1/ip/geo.json", family: .ipv6)])
    }

    @Test(arguments: ["not json", "[1,2]", "", "{}"])
    func malformedBodiesAreRejected(body: String) async {
        let client = GeoJSClient(transport: RecordedTransport(body: body))
        await #expect(throws: PublicAddressError.malformedResponse) { try await client.lookUp(.ipv4) }
    }

    @Test func anAddressOfTheWrongFamilyIsRejected() async {
        let client = GeoJSClient(transport: RecordedTransport(body: body))
        await #expect(throws: PublicAddressError.invalidAddress) { try await client.lookUp(.ipv6) }
    }

    @Test func rateLimitingIsReported() async {
        let transport = RecordedTransport(status: "429 Too Many Requests", body: #"{"error":"rate limited"}"#)
        await #expect(throws: PublicAddressError.rateLimited) {
            try await GeoJSClient(transport: transport).lookUp(.ipv4)
        }
    }

    @Test func otherStatusesAreReported() async {
        let transport = RecordedTransport(status: "503 Service Unavailable", body: "oops")
        await #expect(throws: PublicAddressError.httpStatus(503)) {
            try await GeoJSClient(transport: transport).lookUp(.ipv4)
        }
    }

    @Test func connectionFailuresPassThrough() async {
        let client = GeoJSClient(transport: RecordedTransport(failing: .timedOut))
        await #expect(throws: PublicAddressError.timedOut) { try await client.lookUp(.ipv4) }
    }
}
