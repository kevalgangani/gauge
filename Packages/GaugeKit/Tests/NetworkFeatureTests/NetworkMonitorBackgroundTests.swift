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

/// Two en0 snapshots one second apart.
private func twoSamples() -> [Result<NetworkSnapshot, any Error>] {
    [
        .success(snapshot([record("en0", in: 0, out: 0)], at: 0)),
        .success(snapshot([record("en0", in: 1_000_000, out: 250_000)], at: 1)),
    ]
}

/// The monitor's background public-address lookups, Country item and process sampling.
@Suite @MainActor final class NetworkMonitorBackgroundTests {
    private var suiteNames: [String] = []

    isolated deinit {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
    }

    private let processes = FakeProcessReader()

    private func makeMonitor(
        reader: any NetworkReading = FakeNetworkReader([]),
        publicAddress: any PublicAddressProviding = FakePublicAddress(), test: String = #function
    ) throws -> (NetworkMonitor, NetworkPreferences) {
        let (defaults, name) = try testDefaults(test)
        suiteNames.append(name)
        let preferences = NetworkPreferences(defaults: defaults)
        let monitor = NetworkMonitor(
            reader: reader, preferences: preferences, locationAccess: FakeLocationAccess(),
            publicAddress: publicAddress, changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(.wifi()), processReader: processes)
        return (monitor, preferences)
    }

    @Test func aRunningMonitorLooksUpInTheBackgroundAndStopsWhenTurnedOff() async throws {
        let client = FakePublicAddress.both()
        let (monitor, preferences) = try makeMonitor(reader: FakeNetworkReader(twoSamples()), publicAddress: client)
        preferences.showPublicAddress = true
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        #expect(await waitUntil { monitor.refresher.countryCode == "IN" })
        #expect(client.requests.count == 2)
        #expect(monitor.menuBarItems.last?.isPresent == true)
        preferences.showPublicAddress = false
        #expect(monitor.refresher.countryCode == nil)
        #expect(monitor.menuBarItems.last?.isPresent == false)
        monitor.stop()
    }

    @Test func stoppingTheMonitorStopsTheBackgroundLookups() async throws {
        let client = FakePublicAddress.both()
        let (monitor, preferences) = try makeMonitor(reader: FakeNetworkReader(twoSamples()), publicAddress: client)
        preferences.showPublicAddress = true
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        #expect(await waitUntil { monitor.refresher.countryCode != nil })
        monitor.stop()
        #expect(!monitor.refresher.isActive)
        #expect(monitor.refresher.countryCode == nil)
    }

    @Test func choosingAnotherServiceAsksItAtOnce() async throws {
        let client = FakePublicAddress.both()
        let (monitor, preferences) = try makeMonitor(reader: FakeNetworkReader(twoSamples()), publicAddress: client)
        preferences.showPublicAddress = true
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        #expect(await waitUntil { client.requests.count == 2 && !monitor.publicAddresses.isLookingUp })
        preferences.publicAddressService = .ipinfo
        #expect(await waitUntil { client.requests.count == 4 })
        monitor.stop()
    }

    @Test func theCountryItemIsOffByDefaultAndAwayUntilACountryIsKnown() throws {
        let (monitor, _) = try makeMonitor()
        let item = try #require(monitor.menuBarItems.first { $0.id == "network.country" })
        #expect(!item.defaultEnabled)
        #expect(!item.isPresent)
        #expect(item.supportedStyles == [.value])
    }

    @Test func theCountryReadingIsTheFlagReadAsTheCountry() {
        let reading = NetworkMonitor.countryReading("NZ", locale: Locale(identifier: "en_US"))
        #expect(reading.valueText == "🇳🇿")
        #expect(reading.valueLayout == .textOnly)
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "New Zealand")
        #expect(NetworkMonitor.countryReading(nil).valueText == nil)
        #expect(NetworkMonitor.countryReading("12").valueText == nil)
    }

    @Test func theCountryItemsPresenceChangeIsReported() async throws {
        let (monitor, preferences) = try makeMonitor(
            reader: FakeNetworkReader(twoSamples()), publicAddress: FakePublicAddress.both())
        var changes = 0
        monitor.observeMenuBarItems { changes += 1 }
        preferences.showPublicAddress = true
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        #expect(await waitUntil { changes == 1 })
        monitor.stop()
        #expect(changes == 2)
    }

    /// Pausing stops the public-address refresher and the process sampling of an open
    /// dropdown; resuming starts them again without forgetting the country.
    @Test func pausingStopsBackgroundWorkAndResumingKeepsTheCountry() async throws {
        let client = FakePublicAddress.both()
        let (monitor, preferences) = try makeMonitor(reader: FakeNetworkReader(twoSamples()), publicAddress: client)
        var changes = 0
        monitor.observeMenuBarItems { changes += 1 }
        preferences.showPublicAddress = true
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        #expect(await waitUntil { monitor.refresher.countryCode == "IN" && !monitor.publicAddresses.isLookingUp })
        monitor.detailDidOpen()
        #expect(await waitUntil { monitor.processes.isSampling })
        monitor.setPaused(true)
        #expect(monitor.refresher.isPaused)
        #expect(!monitor.processes.isSampling)
        preferences.publicAddressService = .ipinfo
        try await Task.sleep(for: .milliseconds(30))
        let asked = client.requests.count
        #expect(monitor.refresher.countryCode == "IN")
        monitor.resetBaseline()
        monitor.setPaused(false)
        #expect(!monitor.refresher.isPaused)
        #expect(monitor.processes.isSampling)
        #expect(await waitUntil { client.requests.count > asked })
        #expect(monitor.refresher.countryCode == "IN")
        #expect(changes == 1)
        monitor.detailDidClose()
        monitor.stop()
    }

    /// After a pause the next rates are measured afresh, not over the pause.
    @Test func resetBaselineDropsTheRateBaseline() async throws {
        let (monitor, _) = try makeMonitor(reader: FakeNetworkReader(twoSamples()))
        await monitor.model.sample()
        #expect(monitor.model.hasBaseline)
        monitor.resetBaseline()
        #expect(!monitor.model.hasBaseline)
    }

    @Test func processesAreSampledOnlyWhileTheDropdownIsOpen() async throws {
        let (monitor, _) = try makeMonitor()
        try await Task.sleep(for: .milliseconds(30))
        #expect(processes.readCount == 0)
        monitor.detailDidOpen()
        #expect(await waitUntil { processes.readCount >= 1 })
        #expect(monitor.processes.isSampling)
        monitor.detailDidClose()
        #expect(!monitor.processes.isSampling)
        let reads = processes.readCount
        try await Task.sleep(for: .milliseconds(50))
        #expect(processes.readCount <= reads + 1)
    }

    @Test func groupByAppReachesTheProcessList() throws {
        let (monitor, preferences) = try makeMonitor()
        #expect(monitor.processes.groupsProcesses)
        preferences.groupsProcesses = false
        #expect(!monitor.processes.groupsProcesses)
    }
}
