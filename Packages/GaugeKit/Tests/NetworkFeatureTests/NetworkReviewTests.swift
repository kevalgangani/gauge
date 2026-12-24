import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import NetworkFeature
@testable import SystemKit

/// Speeds, long values, buttons and pickers, each tried as a user would.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct NetworkReviewTests {
    /// Three reads of a network receiving and sending `down` and `up` bytes a second.
    private static func steady(down: UInt32, upload: UInt32 = 1_000) -> [Result<NetworkSnapshot, any Error>] {
        (0..<2).map { second in
            let inUse = record(
                "en0", in: UInt32(second) * down, out: UInt32(second) * upload, ipv4: ["192.168.1.42"])
            return .success(snapshot([inUse], primary: "en0", at: second))
        }
    }

    private func elements(_ view: some View) async throws -> [AccessibilityElement] {
        try await HostedView(view).elements()
    }

    private func frame(_ label: String, in elements: [AccessibilityElement]) throws -> CGRect {
        try #require(elements.first { $0.spoken.hasPrefix(label) }, "\(elements.map(\.spoken))").frame
    }

    @Test(arguments: [UInt32(2_000), 14_600_000, 112_000_000])
    func theSpeedsAndTheRowsBesideThemKeepTheirPlace(down: UInt32) async throws {
        var places: [CGFloat] = []
        for bytes in [UInt32(0), down] {
            let network = MadeUpNetwork(snapshots: Self.steady(down: bytes, upload: bytes))
            defer { network.store.cleanUp() }
            network.preferences.rateUnit = .kilobytes
            network.preferences.rateDecimals = 2
            try await network.read()
            try network.shown("overview")
            let view = HostedView(network.monitor.detailView)
            let found = try await view.elements()
            let left = view.window.frame.minX
            let download = try frame("Download", in: found)
            let beside = try frame("Local IP", in: found)
            #expect(download.maxX <= beside.minX, "\(bytes): \(download) reaches \(beside)")
            places += [download.minX - left, beside.minX - left]
        }
        #expect(places[0] == places[2] && places[1] == places[3], "\(places)")
    }

    @Test func aLongValueTakesASecondLineAndTheNameStays() async throws {
        func height(_ row: String, section: String, long: Bool) async throws -> CGFloat {
            let network = MadeUpNetwork(
                configuration: long ? Self.longAddress : MadeUpNetwork.configuration,
                snapshots: Self.steady(down: long ? 14_600_000 : 0, upload: long ? 14_600_000 : 0))
            defer { network.store.cleanUp() }
            network.preferences.rateUnit = .kilobytes
            network.preferences.rateDecimals = 2
            try await network.read()
            try network.shown(section)
            let view = HostedView(network.monitor.detailView)
            try await view.resizeToFit()
            let found = try await view.elements()
            return try frame(row, in: found).height
        }
        for (row, section) in [("Wi-Fi", "interfaces"), ("Local IP", "addresses")] {
            let short = try await height(row, section: section, long: false)
            let long = try await height(row, section: section, long: true)
            #expect(long > short + 8, "\(row): \(short), then \(long)")
        }
    }

    private static let longService = ServiceAddressState(
        serviceID: "wifi", interfaceName: "en0", ipv6: ["2001:db8:1234:5678:9abc:def0:1234:5678"])
    private static let longAddress = NetworkConfiguration(
        primaryInterface: "en0", primaryService: "wifi", ipv4Router: nil, ipv6Router: nil, dnsServers: [],
        services: [longService])

    @Test func aNumberNeverEndsALineWithoutItsUnit() {
        let kept = NetworkInterfaceRows.keepingUnits("14,600.00 kB/s down, 112 MB/s up · 5 GHz")
        #expect(kept == "14,600.00\u{00A0}kB/s down, 112\u{00A0}MB/s up · 5\u{00A0}GHz")
    }

    @Test func adaptersStayListedWhenReadsKeepFailing() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        try await network.read()
        for _ in 0..<4 { await network.monitor.model.sample() }
        #expect(network.monitor.model.status == .unavailable)
        try network.shown("interfaces")
        let spoken = try await network.spoken()
        #expect(spoken.contains { $0.contains("Wi-Fi") && $0.contains("— down, — up") }, "\(spoken)")
    }

    @Test func everySpeedFollowsTheChosenUnitAndDecimals() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        network.preferences.rateUnit = .megabits
        network.preferences.rateDecimals = 2
        try await network.read()
        network.monitor.processes.open()
        while network.monitor.processes.processes == nil {
            try await Task.sleep(for: .milliseconds(5))
        }
        for (section, rate) in [
            ("overview", "67.20"), ("traffic", "67.20"), ("interfaces", "67.20"), ("processes", "60.80"),
        ] {
            try network.shown(section)
            let spoken = try await network.spoken()
            let text = spoken.joined(separator: "\n")
            #expect(text.contains("\(rate) Mbps"), "\(section): \(text)")
            #expect(!text.contains("B/s"), "\(section): \(text)")
        }
        network.monitor.processes.close()
    }

    @Test(arguments: [("Wi-Fi", "192.168.1.42", "10.0.0.7"), ("Ethernet", "10.0.0.7", "192.168.1.42")])
    func eachConnectedAdapterOpensOnlyItself(name: String, own: String, other: String) async throws {
        let ports: [HardwarePort] = [HardwarePort(bsdName: "en7", displayName: "Ethernet", kind: .ethernet), .en0Wifi]
        let snapshots: [Result<NetworkSnapshot, any Error>] = (0..<2).map { second in
            .success(
                snapshot(
                    [
                        record("en7", in: 0, out: 0, ipv4: ["10.0.0.7"]),
                        record("en0", in: 0, out: 0, ipv4: ["192.168.1.42"]),
                    ], ports: ports, primary: "en0", at: second))
        }
        let network = MadeUpNetwork(snapshots: snapshots)
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("interfaces")
        let view = HostedView(network.monitor.detailView)
        let row = try #require(try await view.elements().first { $0.spoken.hasPrefix(name) && $0.canBePressed })
        inOwnRunLoop { row.press() }
        try await view.resizeToFit()
        let text = try await view.elements().map(\.spoken).joined(separator: "\n")
        #expect(text.contains(own), "\(text)")
        #expect(!text.contains(other), "\(text)")
    }

    @Test func eachDirectionsColourIsAtItsOwnArrowAndUpIsInTheLegend() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("overview")
        let customization = try #require(network.monitor.dropdownCustomization)
        customization.setColor(RGBAColor(red: 0, green: 1, blue: 0), wellID: "download")
        customization.setColor(RGBAColor(red: 1, green: 0, blue: 1), wellID: "upload")
        let image = try #require(ViewRenderer.image(of: network.monitor.detailView, width: 320, isDark: false))
        func rows(green: Double, red: Double, blue: Double) -> [Int] {
            (0..<image.pixelsHigh).filter { y in
                (0..<image.pixelsWide).contains { x in
                    guard let color = image.pixelColor(x: x, y: y) else { return false }
                    return abs(color.greenComponent - green) < 0.08 && abs(color.redComponent - red) < 0.08
                        && abs(color.blueComponent - blue) < 0.08
                }
            }
        }
        let download = rows(green: 1, red: 0, blue: 0)
        let upload = rows(green: 0, red: 1, blue: 1)
        let below = try #require(download.max())
        let above = try #require(upload.min())
        #expect(below < above, "\(below) \(above)")
        try network.shown("traffic")
        let spoken = try await network.spoken()
        #expect(spoken.contains { $0.hasPrefix("Up") && $0.contains("peak") }, "\(spoken)")
    }

    /// Opens "Public IP" in a dropdown that copies to `copied`.
    private func publicAddress(
        _ network: MadeUpNetwork, copied: @escaping @MainActor (String) -> Void
    ) async throws -> HostedView {
        network.preferences.showPublicAddress = true
        try await network.read()
        try network.shown("publicAddress")
        let view = HostedView(network.monitor.detailView.environment(\.copyAddress, copied))
        try await press("Public IP", in: view)
        return view
    }

    private func press(_ label: String, in view: HostedView) async throws {
        let found = try await view.elements()
        let button = try #require(
            found.first { $0.canBePressed && $0.spoken.hasPrefix(label) }, "\(found.map(\.spoken))")
        inOwnRunLoop { button.press() }
        try await view.resizeToFit()
    }

    @Test func theButtonAndTheRowsCopyAndSaySo() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        var copied: [String] = []
        let view = try await publicAddress(network) { copied.append($0) }
        try await press("Copy Address", in: view)
        #expect(copied == ["203.0.113.7"])
        #expect(try await view.elements().contains { $0.spoken == "Copied" })
        let row = try #require(
            try await view.elements().first { $0.spoken.hasPrefix("Public IPv6 address") })
        inOwnRunLoop { _ = row.perform("Copy Address") }
        #expect(copied == ["203.0.113.7", "2001:db8::1"])
    }

    @Test func refreshAsksTheServiceAgain() async throws {
        let service = FakePublicAddress.both()
        let network = MadeUpNetwork(publicAddress: service)
        defer { network.store.cleanUp() }
        let view = try await publicAddress(network) { _ in }
        let before = service.requests.count
        try await press("Refresh", in: view)
        let deadline = ContinuousClock.now + .seconds(10)
        while service.requests.count < before + 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(service.requests.count == before + 2)
    }

    @Test func openPrivacySettingsOpensTheLocationPane() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        network.preferences.showWiFiName = true
        let location = FakeLocationAccess()
        location.isDenied = true
        var opened: [URL] = []
        var options = NetworkOptionsView(preferences: network.preferences, locationAccess: location, ports: [])
        options.openPane = {
            opened.append($0)
            return true
        }
        let view = HostedView(form: AnyView(options))
        try await press("Open Privacy Settings", in: view)
        #expect(opened == [NetworkOptionsView.locationPrivacyURL])
    }

    /// Opening beside the picture goes on reading, and the list stays on screen meanwhile.
    @Test func aDropdownBesideThePictureKeepsItsList() async throws {
        let processes = FakeProcessReader([.success([ProcessTraffic(pid: 7, name: "busy", download: 10, upload: 5)])])
        let store = TestDefaults()
        defer { store.cleanUp() }
        let monitor = NetworkMonitor(
            reader: FakeNetworkReader(MadeUpNetwork.snapshots),
            preferences: NetworkPreferences(defaults: store.defaults), locationAccess: FakeLocationAccess(),
            publicAddress: FakePublicAddress.both(), changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(MadeUpNetwork.configuration),
            processReader: processes, settings: SettingsStore(defaults: store.defaults))
        monitor.previewDidOpen()
        #expect(await waitUntil { !monitor.processes.isSampling && monitor.processes.processes != nil })
        let listed = monitor.processes.processes
        monitor.detailDidOpen()
        #expect(monitor.processes.processes == listed && monitor.processes.isSampling)
        #expect(await waitUntil { processes.readCount >= 2 })
        #expect(monitor.processes.processes?.isEmpty == false)
        monitor.detailDidClose()
        monitor.previewDidClose()
    }

    @Test func aSummaryReadsNoProcesses() async throws {
        let processes = FakeProcessReader()
        let reader = FakeNetworkReader(MadeUpNetwork.snapshots)
        let service = FakePublicAddress.both()
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = NetworkPreferences(defaults: store.defaults)
        preferences.showPublicAddress = true
        let monitor = NetworkMonitor(
            reader: reader, preferences: preferences, locationAccess: FakeLocationAccess(), publicAddress: service,
            changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(MadeUpNetwork.configuration),
            processReader: processes, settings: SettingsStore(defaults: store.defaults))
        monitor.summaryDidOpen()
        let deadline = ContinuousClock.now + .seconds(10)
        while reader.readCount == 0, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        // It shows nothing of the Wi-Fi network either.
        #expect(reader.includeWiFiRequests == [false])
        try await Task.sleep(for: .milliseconds(100))
        #expect(processes.readCount == 0)
        #expect(service.requests.isEmpty)
        monitor.summaryDidClose()
    }
}

/// The address is asked for no more often than the switch promises, whoever starts the module.
@Suite @MainActor struct NetworkAddressKeptTests {
    private func settle(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func stoppingAndStartingWithinTenMinutesAsksOnce() async throws {
        let service = FakePublicAddress.both()
        let scheduler = FakeScheduler()
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = NetworkPreferences(defaults: store.defaults)
        preferences.showPublicAddress = true
        let monitor = NetworkMonitor(
            reader: FakeNetworkReader(MadeUpNetwork.snapshots), preferences: preferences,
            locationAccess: FakeLocationAccess(), publicAddress: service,
            changeWatcher: FakeNetworkChangeWatcher(),
            configurationReader: FakeConfigurationReader(MadeUpNetwork.configuration), scheduler: scheduler,
            processReader: FakeProcessReader(), settings: SettingsStore(defaults: store.defaults))
        let sampler = Sampler(interval: .seconds(60))
        monitor.start(sampler: sampler)
        await settle { monitor.refresher.countryCode != nil }
        let answered = monitor.publicAddresses.updatedAt
        monitor.stop()
        scheduler.advance(by: .seconds(300))
        monitor.start(sampler: sampler)
        #expect(service.requests.count == 2)
        #expect(monitor.publicAddresses.section.ipv4 == "203.0.113.7")
        #expect(monitor.publicAddresses.updatedAt == answered)
        #expect(monitor.refresher.countryCode == "IN")
        // The rest of the ten minutes later, it asks again.
        scheduler.advance(by: .seconds(301))
        await settle { service.requests.count == 4 }
        #expect(service.requests.count == 4)
        monitor.stop()
        preferences.showPublicAddress = false
        #expect(monitor.publicAddresses.section.ipv4 == nil)
        #expect(monitor.publicAddresses.updatedAt == nil)
        #expect(monitor.refresher.countryCode == nil)
    }
}
