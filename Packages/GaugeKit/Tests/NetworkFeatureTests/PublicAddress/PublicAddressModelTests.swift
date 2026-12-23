import Foundation
import SystemKit
import Testing
import os

@testable import NetworkFeature

/// Polls `condition` on the main actor until it holds or `timeout` passes.
@MainActor private func waitUntil(
    timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

/// A network with en0 as the primary interface at `address`.
private func network(_ address: String, primary: String? = "en0") -> NetworkIdentity {
    NetworkIdentity(snapshot([record("en0", in: 0, out: 0, ipv4: [address])], primary: primary, at: 0))
}

@Suite @MainActor struct PublicAddressModelTests {
    @Test func openingAsksOncePerFamily() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        #expect(client.requestCount(.ipv4) == 1)
        #expect(client.requestCount(.ipv6) == 1)
        #expect(model.section.ipv4 == "203.0.113.7")
        #expect(model.section.ipv6 == "2001:db8::1")
    }

    /// "From geojs.io · 2 min. ago" is about the service, not an address read from the Mac.
    @Test func onlyTheServicesAnswerCountsAsAnUpdate() async {
        let client = FakePublicAddress([.ipv6: .success(.init(readLocally: "2001:db8::1"))])
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        #expect(model.section.ipv6 == "2001:db8::1")
        #expect(model.section.ipv4 == nil)
        #expect(model.section.location == nil)
        #expect(model.updatedAt == nil)
        client.answer(.ipv4, with: .success(.fixtureV4))
        model.refresh()
        #expect(await waitUntil { !model.isLookingUp })
        #expect(model.updatedAt != nil)
    }

    @Test func reopeningUsesTheCache() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        model.close()
        model.open(network: network("192.168.1.20"))
        model.observe(network: network("192.168.1.20"), isOpen: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(client.requests.count == 2)
        #expect(model.section.ipv4 == "203.0.113.7")
    }

    @Test func aNetworkChangeWhileOpenRefetches() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { client.requests.count == 2 && !model.section.isLoading })
        client.answer(.ipv4, with: .success(PublicAddressInfo.fixtureV4.with(address: "198.51.100.4")))
        model.observe(network: network("10.0.0.4"), isOpen: true)
        #expect(await waitUntil { model.section.ipv4 == "198.51.100.4" })
        #expect(client.requestCount(.ipv4) == 2)
        #expect(client.requestCount(.ipv6) == 2)
    }

    @Test func aPrimaryInterfaceChangeRefetches() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20", primary: "en0"))
        #expect(await waitUntil { client.requests.count == 2 && !model.section.isLoading })
        model.observe(network: network("192.168.1.20", primary: "utun4"), isOpen: true)
        #expect(await waitUntil { client.requests.count == 4 })
    }

    @Test func anUnknownPrimaryIsNotAChange() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20", primary: nil))
        #expect(await waitUntil { client.requests.count == 2 && !model.section.isLoading })
        model.observe(network: network("192.168.1.20", primary: "en0"), isOpen: true)
        model.observe(network: network("192.168.1.20", primary: nil), isOpen: true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(client.requests.count == 2)
    }

    @Test func aNetworkChangeWhileClosedClearsTheCacheWithoutARequest() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        model.close()
        model.observe(network: network("10.0.0.4"), isOpen: false)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(client.requests.count == 2)
        #expect(model.ipv4 == .idle)
        model.open(network: network("10.0.0.4"))
        #expect(await waitUntil { client.requests.count == 4 })
    }

    @Test func reopeningAfterSuccessMakesNoRequest() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        for _ in 0..<3 {
            model.close()
            model.open(network: network("192.168.1.20"))
            #expect(!model.section.isLoading)
        }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(client.requests.count == 2)
    }

    @Test func aFailureIsCachedForTheCooldown() async {
        let clock = TestClock()
        let client = FakePublicAddress([.ipv4: .success(.fixtureV4)])
        let model = PublicAddressModel(provider: client, now: clock.read)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        #expect(model.ipv6 == .failed)
        #expect(model.section.ipv6 == nil)
        #expect(model.section.ipv4 == "203.0.113.7")
        // Samples while open don't retry it, and neither does a reopen within the cooldown.
        model.observe(network: network("192.168.1.20"), isOpen: true)
        clock.advance(by: PublicAddressModel.failureCooldown - .seconds(1))
        model.close()
        model.open(network: network("192.168.1.20"))
        #expect(!model.section.isLoading)
        #expect(model.section.ipv6 == nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(client.requestCount(.ipv6) == 1)
        #expect(client.requestCount(.ipv4) == 1)
    }

    @Test func aReopenAfterTheCooldownRetriesTheFailedFamilyOnce() async {
        let clock = TestClock()
        let client = FakePublicAddress([.ipv4: .success(.fixtureV4)])
        let model = PublicAddressModel(provider: client, now: clock.read)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        clock.advance(by: PublicAddressModel.failureCooldown)
        model.close()
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { client.requestCount(.ipv6) == 2 && !model.section.isLoading })
        model.close()
        model.open(network: network("192.168.1.20"))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(client.requestCount(.ipv6) == 2)
        #expect(client.requestCount(.ipv4) == 1)
    }

    @Test func aNetworkChangeClearsTheCacheAndTheCooldown() async {
        let clock = TestClock()
        let client = FakePublicAddress([.ipv4: .success(.fixtureV4)])
        let model = PublicAddressModel(provider: client, now: clock.read)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        model.close()
        model.observe(network: network("10.0.0.4"), isOpen: false)
        #expect(model.ipv4 == .idle)
        #expect(model.ipv6 == .idle)
        model.open(network: network("10.0.0.4"))
        #expect(await waitUntil { client.requests.count == 4 && !model.section.isLoading })
        #expect(client.requestCount(.ipv6) == 2)
    }

    @Test func steadySnapshotsKeepTheIdentity() {
        let records = [
            record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"], ipv6: ["fe80::1%en0", "2001:db8::20"]),
            record("utun3", in: 0, out: 0, ipv6: ["fe80::a%utun3"]),
            record("awdl0", in: 0, out: 0, ipv6: ["fe80::b%awdl0"]),
            record("llw0", in: 0, out: 0, ipv6: ["fe80::c%llw0"]),
            record("lo0", in: 0, out: 0, ipv4: ["127.0.0.1"], ipv6: ["::1"]),
        ]
        let closed = NetworkIdentity(snapshot(records, primary: nil, at: 0))
        let open = NetworkIdentity(snapshot(records, primary: "en0", at: 1))
        let later = NetworkIdentity(snapshot(records.reversed(), primary: "en0", at: 2))
        #expect(!closed.differs(from: open))
        #expect(!open.differs(from: closed))
        #expect(!open.differs(from: later))
        #expect(open.addresses == ["192.168.1.20", "2001:db8::20"])
    }

    @Test func closingLetsALookupInFlightFinishAndCachesIt() async {
        let gate = GatedPublicAddress()
        let model = PublicAddressModel(provider: gate)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { gate.started == 2 })
        model.close()
        model.open(network: network("192.168.1.20"))
        model.close()
        gate.release()
        #expect(await waitUntil { !model.section.isLoading })
        model.open(network: network("192.168.1.20"))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(gate.started == 2)
        #expect(model.section.ipv4 == "203.0.113.7")
    }

    @Test func refreshAsksOncePerFamilyEvenWhenCached() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        model.refresh()
        #expect(model.section.isLoading)
        #expect(await waitUntil { !model.section.isLoading })
        #expect(client.requestCount(.ipv4) == 2)
        #expect(client.requestCount(.ipv6) == 2)
    }

    @Test func refreshPutsBothFamiliesIntoLoadingAtOnce() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        model.refresh()
        #expect(model.ipv4 == .loading)
        #expect(model.ipv6 == .loading)
        #expect(model.section.ipv4 == nil)
        #expect(model.section.isLoading(.ipv4))
        #expect(model.section.isLoading(.ipv6))
        #expect(await waitUntil { !model.section.isLoading })
    }

    @Test func refreshIgnoresTheFailureCooldown() async {
        let clock = TestClock()
        let client = FakePublicAddress([.ipv4: .success(.fixtureV4)])
        let model = PublicAddressModel(provider: client, now: clock.read)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        clock.advance(by: .seconds(5))
        model.refresh()
        #expect(await waitUntil { client.requestCount(.ipv6) == 2 && !model.section.isLoading })
        #expect(client.requestCount(.ipv4) == 2)
    }

    @Test func aSecondRefreshWithinTheMinimumIntervalMakesNoRequest() async {
        let clock = TestClock()
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client, now: clock.read)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        model.refresh()
        #expect(await waitUntil { client.requests.count == 4 && !model.section.isLoading })
        clock.advance(by: PublicAddressModel.manualRefreshInterval - .milliseconds(1))
        model.refresh()
        #expect(!model.section.isLoading)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(client.requests.count == 4)
        clock.advance(by: .milliseconds(1))
        model.refresh()
        #expect(await waitUntil { client.requests.count == 6 })
    }

    @Test func refreshDoesNotDuplicateALookupInFlight() async {
        let gate = GatedPublicAddress()
        let model = PublicAddressModel(provider: gate)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { gate.started == 2 })
        model.refresh()
        gate.release()
        #expect(await waitUntil { !model.section.isLoading })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(gate.started == 2)
    }

    @Test func resetForgetsEverything() async {
        let client = FakePublicAddress.both()
        let model = PublicAddressModel(provider: client)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { !model.section.isLoading })
        model.reset()
        #expect(model.ipv4 == .idle)
        #expect(model.ipv6 == .idle)
        model.open(network: network("192.168.1.20"))
        #expect(await waitUntil { client.requests.count == 4 })
    }
}

/// A client whose lookups wait until ``release()``, then answer with the fixtures.
private final class GatedPublicAddress: PublicAddressProviding {
    private let state = OSAllocatedUnfairLock(initialState: (started: 0, released: false))

    var started: Int { state.withLock { $0.started } }

    func release() { state.withLock { $0.released = true } }

    func lookUp(_ family: IPFamily) async throws -> PublicAddressInfo {
        state.withLock { $0.started += 1 }
        while !state.withLock({ $0.released }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        return family == .ipv4 ? .fixtureV4 : .fixtureV6
    }
}

/// A clock the test moves by hand.
@MainActor private final class TestClock {
    private(set) var now = ContinuousClock.now

    /// The current instant, to inject as the model's clock.
    var read: @MainActor () -> ContinuousClock.Instant { { [unowned self] in now } }

    func advance(by duration: Duration) { now += duration }
}

extension PublicAddressInfo {
    /// A copy with a different address.
    func with(address: String) -> PublicAddressInfo {
        PublicAddressInfo(
            family: family, address: address, countryCode: countryCode, countryName: countryName,
            regionName: regionName, asn: asn, organization: organization)
    }

    /// A copy with a different country code.
    func with(countryCode: String?) -> PublicAddressInfo {
        PublicAddressInfo(
            family: family, address: address, countryCode: countryCode, countryName: countryName,
            regionName: regionName, asn: asn, organization: organization)
    }
}
