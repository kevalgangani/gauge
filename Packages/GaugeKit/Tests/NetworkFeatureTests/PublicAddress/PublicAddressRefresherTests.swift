import Foundation
import Testing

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

@Suite @MainActor final class PublicAddressRefresherTests {
    let scheduler = FakeScheduler()
    let events = NetworkEvents()
    var heard: [NetworkEvent] = []
    var subscription: NetworkEvents.Subscription?
    var presenceChanges = 0

    private func make(
        _ client: FakePublicAddress = .both()
    ) -> (PublicAddressRefresher, PublicAddressModel) {
        let model = PublicAddressModel(provider: client, now: { [scheduler] in scheduler.now })
        let refresher = PublicAddressRefresher(model: model, scheduler: scheduler, events: events)
        refresher.onCountryPresenceChange = { [weak self] in self?.presenceChanges += 1 }
        subscription = events.subscribe { [weak self] in self?.heard.append($0) }
        return (refresher, model)
    }

    /// Waits until no lookup is in flight and the refresher has scheduled what comes next.
    private func settle(_ model: PublicAddressModel) async -> Bool {
        await waitUntil { !model.isLookingUp && !scheduler.pendingDelays.isEmpty }
    }

    @Test func turningOnLooksUpAtOnceThenEveryTenMinutes() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        #expect(client.requests.count == 2)
        #expect(scheduler.pendingDelays == [.seconds(600)])
        scheduler.advance(by: .seconds(599))
        #expect(client.requests.count == 2)
        scheduler.advance(by: .seconds(1))
        #expect(await waitUntil { client.requests.count == 4 })
    }

    @Test func failuresBackOffFromThirtySecondsUpToThirtyMinutes() async {
        let client = FakePublicAddress()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        var delays: [Duration] = []
        for _ in 0..<8 {
            #expect(await settle(model))
            let delay = scheduler.pendingDelays[0]
            delays.append(delay)
            scheduler.advance(by: delay)
        }
        #expect(delays.map { $0.components.seconds } == [30, 60, 120, 240, 480, 960, 1_800, 1_800])
    }

    @Test func aSuccessResetsTheBackoff() async {
        let client = FakePublicAddress()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        scheduler.advance(by: .seconds(30))
        #expect(await settle(model))
        #expect(scheduler.pendingDelays == [.seconds(60)])
        client.answer(.ipv4, with: .success(.fixtureV4))
        scheduler.advance(by: .seconds(60))
        #expect(await waitUntil { model.ipv4.info != nil && !model.isLookingUp })
        #expect(scheduler.pendingDelays == [.seconds(600)])
        #expect(refresher.nextBackoff == .seconds(30))
    }

    @Test func anIPv4AnswerAloneIsASuccess() async {
        let (refresher, model) = make(FakePublicAddress([.ipv4: .success(.fixtureV4)]))
        refresher.setActive(true)
        #expect(await settle(model))
        #expect(scheduler.pendingDelays == [.seconds(600)])
    }

    @Test func networkChangesAreDebounced() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        events.publish(.primaryInterfaceChanged("en7"))
        scheduler.advance(by: .seconds(1))
        events.publish(.localIPv4Changed(["10.0.0.4"]))
        scheduler.advance(by: .seconds(1.5))
        #expect(client.requests.count == 2)
        scheduler.advance(by: .seconds(0.5))
        #expect(await waitUntil { client.requests.count == 4 })
    }

    @Test func goingOfflineDoesNotAskButComingBackOnlineDoes() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        events.publish(.internetStatusChanged(isOnline: false))
        scheduler.advance(by: .seconds(3))
        #expect(client.requests.count == 2)
        events.publish(.internetStatusChanged(isOnline: true))
        scheduler.advance(by: .seconds(2))
        #expect(await waitUntil { client.requests.count == 4 })
    }

    @Test func aLookupStartedSinceTheChangeIsEnough() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        events.publish(.localIPv4Changed(["10.0.0.4"]))
        scheduler.advance(by: .seconds(1))
        model.refreshNow()
        #expect(await waitUntil { client.requests.count == 4 && !model.isLookingUp })
        scheduler.advance(by: .seconds(1))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(client.requests.count == 4)
    }

    /// The snapshot with the new network can arrive after the lookup for it has started.
    @Test func aLookupDroppedByANetworkChangeIsAskedAgain() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        model.observe(network: NetworkIdentity(primary: "en0", addresses: ["192.168.1.20"]), isOpen: false)
        refresher.setActive(true)
        model.observe(network: NetworkIdentity(primary: "en0", addresses: ["10.0.0.4"]), isOpen: false)
        #expect(!model.isLookingUp)
        scheduler.advance(by: .seconds(2))
        #expect(await settle(model))
        #expect(model.ipv4.info != nil)
        #expect(refresher.countryCode == "IN")
        #expect(scheduler.pendingDelays == [.seconds(600)])
    }

    @Test func aNetworkChangeWhilePausedIsAskedAboutOnResume() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        model.observe(network: NetworkIdentity(primary: "en0", addresses: ["192.168.1.20"]), isOpen: false)
        refresher.setActive(true)
        #expect(await settle(model))
        refresher.setPaused(true)
        model.observe(network: NetworkIdentity(primary: "en0", addresses: ["10.0.0.4"]), isOpen: false)
        #expect(scheduler.pendingDelays.isEmpty)
        refresher.setPaused(false)
        #expect(await waitUntil { client.requests.count == 4 })
    }

    @Test func aNewAddressRaisesAnEventButTheFirstDoesNot() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        #expect(heard.isEmpty)
        client.answer(.ipv4, with: .success(PublicAddressInfo.fixtureV4.with(address: "198.51.100.4")))
        scheduler.advance(by: .seconds(600))
        #expect(await waitUntil { heard == [.publicAddressChanged(.ipv4, "198.51.100.4")] })
        scheduler.advance(by: .seconds(600))
        #expect(await waitUntil { client.requests.count == 6 && !model.isLookingUp })
        #expect(heard.count == 1)
    }

    @Test func theCountryIsKeptAndForgottenWhenTurnedOff() async {
        let (refresher, model) = make()
        refresher.setActive(true)
        #expect(await waitUntil { refresher.countryCode == "IN" })
        #expect(presenceChanges == 1)
        refresher.setActive(false)
        #expect(refresher.countryCode == "IN")
        refresher.forget()
        #expect(refresher.countryCode == nil)
        #expect(presenceChanges == 2)
        #expect(model.ipv4 == .idle)
        #expect(scheduler.pendingDelays.isEmpty)
    }

    @Test func turningOffCancelsTheTimerAndPendingChanges() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        events.publish(.primaryInterfaceChanged("en7"))
        refresher.setActive(false)
        scheduler.advance(by: .seconds(3_600))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(client.requests.count == 2)
    }

    @Test func anAnswerWithoutACountryTakesItAway() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        #expect(refresher.countryCode == "IN")
        client.answer(.ipv4, with: .success(.fixtureV4.with(countryCode: nil)))
        scheduler.advance(by: .seconds(600))
        #expect(await settle(model))
        #expect(refresher.countryCode == nil)
        #expect(presenceChanges == 2)
    }

    /// Paused, nothing is asked: not on the timer, not after a network change.
    @Test func pausingAsksNothingAndKeepsTheCountry() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        refresher.setPaused(true)
        #expect(scheduler.pendingDelays.isEmpty)
        events.publish(.primaryInterfaceChanged("en7"))
        scheduler.advance(by: .seconds(3_600))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(client.requests.count == 2)
        #expect(refresher.countryCode == "IN")
        #expect(presenceChanges == 1)
    }

    /// Resuming after the interval passed asks at once, keeping the country and the last
    /// addresses, so an unchanged address raises no event.
    @Test func resumingAfterTheIntervalAsksAtOnce() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        refresher.setPaused(true)
        scheduler.advance(by: .seconds(900))
        refresher.setPaused(false)
        #expect(await waitUntil { client.requests.count == 4 && !model.isLookingUp })
        #expect(heard.isEmpty)
        #expect(refresher.countryCode == "IN")
        #expect(presenceChanges == 1)
    }

    /// Resuming within the interval waits for the rest of it.
    @Test func resumingWithinTheIntervalWaitsForTheRest() async {
        let client = FakePublicAddress.both()
        let (refresher, model) = make(client)
        refresher.setActive(true)
        #expect(await settle(model))
        scheduler.advance(by: .seconds(200))
        refresher.setPaused(true)
        scheduler.advance(by: .seconds(100))
        refresher.setPaused(false)
        #expect(scheduler.pendingDelays == [.seconds(300)])
        #expect(client.requests.count == 2)
    }

    /// Backoff carries across a pause instead of starting over.
    @Test func backoffIsKeptAcrossAPause() async {
        let (refresher, model) = make(FakePublicAddress())
        refresher.setActive(true)
        #expect(await settle(model))
        #expect(refresher.nextBackoff == .seconds(60))
        refresher.setPaused(true)
        refresher.setPaused(false)
        #expect(refresher.nextBackoff == .seconds(60))
        #expect(scheduler.pendingDelays == [.seconds(30)])
    }

    /// Turned on while paused, it waits for resume before asking.
    @Test func turningOnWhilePausedWaitsForResume() async {
        let client = FakePublicAddress.both()
        let (refresher, _) = make(client)
        refresher.setPaused(true)
        refresher.setActive(true)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(client.requests.isEmpty)
        refresher.setPaused(false)
        #expect(await waitUntil { client.requests.count == 2 })
    }

    @Test func nothingIsAskedWhileInactive() async {
        let client = FakePublicAddress.both()
        let (_, _) = make(client)
        events.publish(.primaryInterfaceChanged("en7"))
        scheduler.advance(by: .seconds(3_600))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(client.requests.isEmpty)
    }
}

@Suite @MainActor struct RefresherWithTheMacsOwnIPv6Tests {
    /// The Mac knows its IPv6 address with the service down, which isn't an answer from it.
    @Test func aServiceThatIsDownIsAskedAgainSoonAndTheCountryStays() async {
        let scheduler = FakeScheduler()
        let events = NetworkEvents()
        var heard: [NetworkEvent] = []
        let subscription = events.subscribe { heard.append($0) }
        defer { withExtendedLifetime(subscription) {} }
        let client = FakePublicAddress([.ipv4: .success(.fixtureV4)])
        client.answer(.ipv6, with: .success(.init(readLocally: "2001:db8::1")))
        let model = PublicAddressModel(provider: client, now: { scheduler.now })
        let refresher = PublicAddressRefresher(model: model, scheduler: scheduler, events: events)
        let settled = { @MainActor in !model.isLookingUp && !scheduler.pendingDelays.isEmpty }

        refresher.setActive(true)
        #expect(await waitUntil(settled))
        #expect(scheduler.pendingDelays == [.seconds(600)])
        #expect(refresher.countryCode == "IN")

        client.answer(.ipv4, with: .failure(.httpStatus(503)))
        client.answer(.ipv6, with: .success(.init(readLocally: "2001:db8::2")))
        scheduler.advance(by: .seconds(600))
        #expect(await waitUntil(settled))
        #expect(scheduler.pendingDelays == [.seconds(30)])
        #expect(refresher.countryCode == "IN")
        #expect(heard == [.publicAddressChanged(.ipv6, "2001:db8::2")])

        client.answer(.ipv4, with: .success(.fixtureV4))
        scheduler.advance(by: .seconds(30))
        #expect(await waitUntil(settled))
        #expect(scheduler.pendingDelays == [.seconds(600)])
    }
}
