import Foundation
import GaugeCore
import GaugeUI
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

/// Counts sampler ticks so tests can wait for whole passes instead of fixed sleeps.
@MainActor private final class TickCounter {
    var ticks = 0
}

/// Two en0 snapshots one second apart: 1 MB/s down, 250 kB/s up.
private func twoSamples() -> [Result<NetworkSnapshot, any Error>] {
    [
        .success(snapshot([record("en0", in: 0, out: 0)], at: 0)),
        .success(snapshot([record("en0", in: 1_000_000, out: 250_000)], at: 1)),
    ]
}

@Suite @MainActor final class NetworkMonitorTests {
    /// Suites handed out by this test's helpers; cleared when the test's suite instance goes away.
    private var suiteNames: [String] = []

    isolated deinit {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    private let location = FakeLocationAccess()
    private let processes = FakeProcessReader()

    private func makeMonitor(
        reader: any NetworkReading = FakeNetworkReader([]),
        publicAddress: any PublicAddressProviding = FakePublicAddress(), test: String = #function
    ) throws -> (NetworkMonitor, NetworkPreferences) {
        let (defaults, name) = try testDefaults(test)
        suiteNames.append(name)
        let preferences = NetworkPreferences(defaults: defaults)
        let monitor = NetworkMonitor(
            reader: reader, preferences: preferences, locationAccess: location, publicAddress: publicAddress,
            changeWatcher: FakeNetworkChangeWatcher(), configurationReader: FakeConfigurationReader(.wifi()),
            processReader: processes)
        return (monitor, preferences)
    }

    @Test func describesItself() {
        #expect(NetworkMonitor.id == "network")
        #expect(NetworkMonitor.symbolName == "gauge.network")
        #expect(String(localized: NetworkMonitor.displayName) == "Network")
    }

    @Test func contributesTheNetworkItemInEveryStyleWithNoWarning() throws {
        let (monitor, _) = try makeMonitor()
        #expect(monitor.isAvailable)
        let item = try #require(monitor.menuBarItems.first)
        #expect(item.id == "network")
        #expect(item.supportedStyles == MenuBarStyle.standard)
        #expect(item.warningRule == nil)
        #expect(item.defaultEnabled)
        #expect(String(localized: item.summary) == "Download and upload rates across Wi-Fi and Ethernet.")
    }

    @Test func menuBarReadingPairsDownloadOverUpload() async throws {
        let (monitor, _) = try makeMonitor(reader: FakeNetworkReader(twoSamples()))
        await monitor.model.sample()
        await monitor.model.sample()
        let reading = NetworkMonitor.menuBarReading(monitor.model)
        #expect(reading.pair?.top.symbol == "arrow.down")
        #expect(reading.pair?.top.valueText == RateFormat.rate(1_000_000))
        #expect(reading.pair?.top.fraction == 1.0)
        #expect(reading.pair?.bottom.symbol == "arrow.up")
        #expect(reading.pair?.bottom.valueText == RateFormat.rate(250_000))
        #expect(reading.pair?.bottom.fraction == 0.25)  // peak = floor 1_000_000
        #expect(reading.pair?.reservedValueTexts == RateFormat.steadyWidthTexts())
        #expect(reading.valueText == RateFormat.rate(1_000_000))
        #expect(reading.fraction == 1.0)
        #expect(reading.history == [1_000_000])
        #expect(reading.historyRange == 0...1_000_000)
        #expect(reading.warningValue == nil)
    }

    @Test func singleValueShowsTheLargerRate() async throws {
        let reader = FakeNetworkReader([
            .success(snapshot([record("en0", in: 0, out: 0)], at: 0)),
            .success(snapshot([record("en0", in: 100_000, out: 2_000_000)], at: 1)),
        ])
        let (monitor, _) = try makeMonitor(reader: reader)
        await monitor.model.sample()
        await monitor.model.sample()
        let reading = NetworkMonitor.menuBarReading(monitor.model)
        #expect(reading.valueText == RateFormat.rate(2_000_000))
        #expect(reading.pair?.top.valueText == RateFormat.rate(100_000))
    }

    @Test func menuBarReadingIsUnavailableUntilRatesAreKnown() throws {
        let (monitor, _) = try makeMonitor()
        let reading = try #require(monitor.menuBarItems.first).reading()
        #expect(reading.valueText == nil)
        #expect(reading.fraction == nil)
        #expect(reading.pair?.top.valueText == nil)
        #expect(reading.pair?.bottom.fraction == nil)
    }

    @Test func detailVisibilityTogglesWiFiSampling() throws {
        let (monitor, _) = try makeMonitor()
        #expect(!monitor.model.includeWiFi)
        monitor.detailDidOpen()
        #expect(monitor.model.includeWiFi)
        monitor.detailDidClose()
        #expect(!monitor.model.includeWiFi)
    }

    /// The dropdown and a preview of it can be open at once: closing one keeps the other going.
    @Test func theDetailStaysOnUntilItsLastViewCloses() throws {
        let (monitor, _) = try makeMonitor()
        monitor.detailDidOpen()
        monitor.detailDidOpen()
        monitor.detailDidClose()
        #expect(monitor.isDetailOpen && monitor.model.includeWiFi && monitor.processes.isSampling)
        monitor.detailDidClose()
        #expect(!monitor.isDetailOpen && !monitor.model.includeWiFi && !monitor.processes.isSampling)
        // A close without an open doesn't swallow the next open.
        monitor.detailDidClose()
        monitor.detailDidOpen()
        #expect(monitor.isDetailOpen)
        monitor.detailDidClose()
    }

    /// The live buffers keep 600 samples for the dropdown; the menu bar draws the last 300, on a
    /// scale of those alone.
    @Test func theMenuBarDrawsTheLast300OfTheLiveSamples() async {
        var received: UInt32 = 0
        // The first sample is only a baseline. The burst is in the buffer but not in the menu bar.
        let reads = (0...700).map { second -> Result<NetworkSnapshot, any Error> in
            received += second == 250 ? 50_000_000 : 1_000
            return .success(snapshot([record("en0", in: received, out: 0)], at: second))
        }
        let model = NetworkModel(reader: FakeNetworkReader(reads))
        for _ in reads { await model.sample() }
        #expect(model.downloadHistory.count == 600 && model.uploadHistory.count == 600)
        #expect(model.chartPeak == 50_000_000)
        let reading = NetworkMonitor.menuBarReading(model)
        #expect(reading.history == Array(repeating: 1_000, count: 300))
        #expect(reading.historyRange == 0...NetworkModel.chartFloor)
        #expect(reading.fraction == 0.001 && reading.pair?.top.fraction == 0.001)
    }

    @Test func startSamplesImmediatelyAndStopUnsubscribes() async throws {
        let reader = FakeNetworkReader([])
        let (monitor, _) = try makeMonitor(reader: reader)
        let sampler = Sampler(interval: .milliseconds(10))
        let counter = TickCounter()
        let probe = sampler.subscribe { counter.ticks += 1 }

        monitor.start(sampler: sampler)
        #expect(await waitUntil { reader.readCount >= 1 })
        sampler.start()
        let afterStart = reader.readCount
        #expect(await waitUntil { reader.readCount > afterStart })

        monitor.stop()
        // A read started before `stop()` may still land; let a few passes drain it.
        var ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        let reads = reader.readCount
        ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        sampler.stop()
        #expect(reader.readCount == reads)
        probe.cancel()
    }

    @Test func wiFiNameOffNeverRequestsLocation() async throws {
        let reader = FakeNetworkReader([])
        let (monitor, preferences) = try makeMonitor(reader: reader)
        let sampler = Sampler(interval: .seconds(60))
        monitor.start(sampler: sampler)
        monitor.detailDidOpen()
        #expect(await waitUntil { reader.readCount >= 2 })
        monitor.detailDidClose()
        preferences.showInactiveAdapters = false
        monitor.stop()
        #expect(location.requestCount == 0)
    }

    @Test func turningOnWiFiNameRequestsLocationOnce() throws {
        let (monitor, preferences) = try makeMonitor()
        preferences.showWiFiName = true
        #expect(location.requestCount == 1)
        location.isAuthorized = true
        preferences.showWiFiName = false
        preferences.showWiFiName = true
        #expect(location.requestCount == 1)
        withExtendedLifetime(monitor) {}
    }

    @Test func publicAddressOffMakesNoRequests() async throws {
        let client = FakePublicAddress.both()
        let reader = FakeNetworkReader([])
        let (monitor, _) = try makeMonitor(reader: reader, publicAddress: client)
        monitor.detailDidOpen()
        #expect(await waitUntil { reader.readCount >= 1 })
        try await Task.sleep(for: .milliseconds(50))
        monitor.detailDidClose()
        #expect(client.requests.isEmpty)
    }

    @Test func aStoppedMonitorWithTheDropdownClosedMakesNoRequests() async throws {
        let client = FakePublicAddress.both()
        let (monitor, preferences) = try makeMonitor(reader: FakeNetworkReader(twoSamples()), publicAddress: client)
        preferences.showPublicAddress = true
        try await Task.sleep(for: .milliseconds(50))
        #expect(client.requests.isEmpty)
        withExtendedLifetime(monitor) {}
    }

    @Test func openingWithPublicAddressOnAsksOncePerFamilyThenCaches() async throws {
        let client = FakePublicAddress.both()
        let (monitor, preferences) = try makeMonitor(reader: FakeNetworkReader(twoSamples()), publicAddress: client)
        preferences.showPublicAddress = true
        monitor.detailDidOpen()
        #expect(await waitUntil { monitor.publicAddresses.section.ipv6 == "2001:db8::1" })
        monitor.detailDidClose()
        monitor.detailDidOpen()
        try await Task.sleep(for: .milliseconds(50))
        monitor.detailDidClose()
        #expect(client.requestCount(.ipv4) == 1)
        #expect(client.requestCount(.ipv6) == 1)
    }

    @Test func aNetworkChangeWhileOpenRefetches() async throws {
        let client = FakePublicAddress.both()
        let reader = FakeNetworkReader([
            .success(snapshot([record("en0", in: 0, out: 0, ipv4: ["192.168.1.20"])], primary: "en0", at: 0)),
            .success(snapshot([record("en0", in: 0, out: 0, ipv4: ["10.0.0.4"])], primary: "en0", at: 1)),
        ])
        let (monitor, preferences) = try makeMonitor(reader: reader, publicAddress: client)
        preferences.showPublicAddress = true
        monitor.detailDidOpen()
        #expect(await waitUntil { client.requests.count == 2 && !monitor.publicAddresses.section.isLoading })
        await monitor.model.sample()
        #expect(await waitUntil { client.requests.count == 4 })
        monitor.detailDidClose()
    }

    @Test func turningPublicAddressOnWhileOpenAsksAndOffForgets() async throws {
        let client = FakePublicAddress.both()
        let (monitor, preferences) = try makeMonitor(publicAddress: client)
        monitor.detailDidOpen()
        preferences.showPublicAddress = true
        #expect(await waitUntil { client.requests.count == 2 && !monitor.publicAddresses.section.isLoading })
        preferences.showPublicAddress = false
        #expect(monitor.publicAddresses.ipv4 == .idle)
        monitor.detailDidClose()
        preferences.showPublicAddress = true
        try await Task.sleep(for: .milliseconds(50))
        #expect(client.requests.count == 2)
    }

    @Test func offersNetworkSettingsMenuItem() throws {
        let (monitor, _) = try makeMonitor()
        #expect(monitor.menuItems.map(\.id) == ["networkSettings"])
        #expect(NetworkMonitor.networkSettingsURL.scheme == "x-apple.systempreferences")
    }

    @Test func settingsViewIsProvided() throws {
        let (monitor, _) = try makeMonitor()
        #expect(monitor.settingsView != nil)
    }
}
