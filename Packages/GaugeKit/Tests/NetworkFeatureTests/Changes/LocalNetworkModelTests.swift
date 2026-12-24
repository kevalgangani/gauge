import Foundation
import GaugeTestSupport
import SystemKit
import Testing

@testable import NetworkFeature

@Suite @MainActor final class LocalNetworkModelTests {
    let watcher = FakeNetworkChangeWatcher()
    let reader = FakeConfigurationReader(.wifi(), wifiName: "HomeNet")
    let events = NetworkEvents()
    var heard: [NetworkEvent] = []
    var subscription: NetworkEvents.Subscription?

    private func makeModel() -> LocalNetworkModel {
        let model = LocalNetworkModel(watcher: watcher, reader: reader, events: events)
        subscription = events.subscribe { [weak self] in self?.heard.append($0) }
        return model
    }

    @Test func startReadsOnceAndRaisesNothing() async {
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        #expect(model.configuration == .wifi())
        #expect(watcher.startCount == 1)
        #expect(heard.isEmpty)
    }

    @Test func aRoutingChangeRaisesEvents() async {
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        reader.set(.wifi(ipv4: "10.0.0.4", ipv6: ["fe80::1%en0"]))
        watcher.changeConfiguration()
        #expect(await waitUntil { heard.count == 2 })
        #expect(heard == [.localIPv4Changed(["10.0.0.4"]), .localIPv6Changed([])])
    }

    @Test func aChangeThatChangesNothingRaisesNothing() async {
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        watcher.changeConfiguration()
        #expect(await waitUntil { reader.readCount == 2 })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(heard.isEmpty)
    }

    @Test func theWiFiNameIsReadAndComparedOnlyWhenAllowed() async {
        let model = makeModel()
        model.isWiFiNameReadable = { true }
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        reader.set(.wifi(), wifiName: "Cafe")
        watcher.changeConfiguration()
        #expect(await waitUntil { heard == [.wifiNetworkChanged("Cafe")] })
    }

    /// Paused, the watcher stops; on resume it watches again and raises what changed meanwhile.
    @Test func pausingStopsWatchingAndResumingCatchesUp() async {
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        model.setPaused(true)
        #expect(watcher.stopCount == 1)
        reader.set(.wifi(ipv4: "10.0.0.4"))
        let reads = reader.readCount
        model.refresh()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(reader.readCount == reads)
        model.setPaused(false)
        #expect(watcher.startCount == 2)
        #expect(await waitUntil { heard == [.localIPv4Changed(["10.0.0.4"])] })
    }

    /// Stopped, nothing tells whether the internet is reachable, so it reads as unknown.
    @Test func stoppingForgetsReachability() async {
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        watcher.changeReachability(true)
        #expect(await waitUntil { model.isOnline == true })
        model.stop()
        #expect(model.isOnline == nil)
    }

    @Test func reachabilityRaisesOnlineAndOffline() async {
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        watcher.changeReachability(true)
        #expect(await waitUntil { model.isOnline == true })
        watcher.changeReachability(false)
        #expect(await waitUntil { heard == [.internetStatusChanged(isOnline: false)] })
    }

    @Test func detectsAVPN() async {
        reader.set(.wifi(vpn: "utun3"))
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.vpnInterface == "utun3" })
    }

    @Test func stopStopsWatchingAndChangesAreIgnored() async {
        let model = makeModel()
        model.start()
        #expect(await waitUntil { model.configuration != nil })
        model.stop()
        #expect(watcher.stopCount == 1)
        reader.set(.wifi(ipv4: "10.0.0.4"))
        model.refresh()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(heard.isEmpty)
        #expect(reader.readCount == 1)
    }
}
