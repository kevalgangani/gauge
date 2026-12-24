import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import NetworkFeature
@testable import SystemKit

@Suite(.serialized, .survivesRunLoopStops) @MainActor struct NetworkDropdownTests {
    private let network = MadeUpNetwork()

    private func rate(_ bytes: Double) -> String { RateFormat.rate(bytes) }

    private func has(_ spoken: [String], _ parts: String...) -> Bool {
        spoken.contains { line in parts.allSatisfy(line.contains) }
    }

    /// Presses the row whose words start with `label` and returns what is read once it is open.
    private func open(_ label: String) async throws -> [String] {
        let view = HostedView(network.monitor.detailView)
        let row = try #require(try await view.elements().first { $0.spoken.hasPrefix(label) && $0.canBePressed })
        inOwnRunLoop { row.press() }
        try await view.resizeToFit()
        return try await view.elements().map { $0.spoken.replacingOccurrences(of: "\u{00A0}", with: " ") }
    }

    @Test func theSectionsAreTheBoardsInOrder() {
        defer { network.store.cleanUp() }
        let ids = NetworkDropdown.sections.map(\.id)
        let expected = [
            "overview", "traffic", "interfaces", "addresses", "publicAddress", "session", "processes", "apps",
        ]
        #expect(ids == expected)
        #expect(NetworkDropdown.colorWells.map(\.id) == ["download", "upload", "sectionTitles"])
    }

    @Test func theOverviewShowsBothRatesTheWiFiTheVPNAndTheLocalAddress() async throws {
        defer { network.store.cleanUp() }
        network.preferences.showWiFiName = true
        try await network.read()
        try network.shown("overview")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Download", rate(8_400_000)), "\(spoken)")
        #expect(has(spoken, "Upload", rate(1_200_000)), "\(spoken)")
        #expect(has(spoken, "Wi-Fi, en0", "Home Wi-Fi"), "\(spoken)")
        #expect(has(spoken, "VPN", "Connected"), "\(spoken)")
        #expect(has(spoken, "Local IP", "192.168.1.42"), "\(spoken)")
    }

    @Test func withoutTheNameOptionTheOverviewNamesTheAdapterOnly() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("overview")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Connection", "Wi-Fi (en0)"), "\(spoken)")
        #expect(!has(spoken, "Home Wi-Fi"), "\(spoken)")
    }

    @Test func combinedShowsBothRatesAsItsHeadline() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        var headline: DropdownHeadline?
        let view = HostedView(
            network.monitor.detailView.onPreferenceChange(DropdownHeadlineKey.self) { headline = $0 })
        _ = try await view.elements()
        #expect(headline?.parts.map(\.text) == [rate(8_400_000), rate(1_200_000)])
        #expect(headline?.parts.map(\.symbol) == ["arrow.down", "arrow.up"])
    }

    @Test(arguments: [TrafficGraphLayout.centred, .overlaid])
    func downAndUpKeepTheirSideColourAndNameInEveryRange(layout: TrafficGraphLayout) throws {
        defer { network.store.cleanUp() }
        network.preferences.graphLayout = layout
        let chart = try #require(network.monitor.historyCharts.first)
        #expect(chart.id == "network")
        #expect(chart.lines.map(\.seriesKey) == ["network.download", "network.upload"])
        #expect(chart.lines.map { String(localized: $0.label) } == ["Down", "Up"])
        #expect(chart.lines.map(\.wellID) == ["download", "upload"])
        if case .mirrored(let up, let down) = chart.layout {
            #expect(layout == .centred && up.seriesKey == "network.download" && down.seriesKey == "network.upload")
        } else {
            #expect(layout == .overlaid)
        }
    }

    @Test func theGraphNamesBothDirectionsWithTheirPeaks() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("traffic")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Usage history"), "\(spoken)")
        #expect(has(spoken, "Down", "peak \(rate(8_400_000))"), "\(spoken)")
        #expect(has(spoken, "Up", "peak \(rate(1_200_000))"), "\(spoken)")
    }

    @Test func everyAdapterHasARowWithItsSystemNameAndTheVPNToo() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("interfaces")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Wi-Fi", "(en0)", "\(rate(8_400_000)) down, \(rate(1_200_000)) up"), "\(spoken)")
        #expect(has(spoken, "Ethernet", "(en7)", "Not connected"), "\(spoken)")
        #expect(has(spoken, "VPN", "(utun4)", "Connected"), "\(spoken)")
    }

    @Test func anAdapterOpensToItsAddressAndWiFiLink() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("interfaces")
        let spoken = try await open("Wi-Fi")
        #expect(has(spoken, "192.168.1.42"), "\(spoken)")
        #expect(has(spoken, "dBm"), "\(spoken)")
        #expect(has(spoken, "Channel 44 (5 GHz)"), "\(spoken)")
    }

    @Test func theVPNOpensToItsTunnelAddress() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("interfaces")
        let spoken = try await open("VPN")
        #expect(has(spoken, "10.8.0.2"), "\(spoken)")
    }

    @Test func adaptersThatArentConnectedCanBeLeftOut() async throws {
        defer { network.store.cleanUp() }
        network.preferences.showInactiveAdapters = false
        try await network.read()
        try network.shown("interfaces")
        #expect(try await !has(network.spoken(), "Ethernet"))
    }

    @Test func localIPOpensToEverythingTheAddressesHeld() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("addresses")
        #expect(try await !has(network.spoken(), "Router"))
        let spoken = try await open("Local IP")
        for part in ["Interface", "Wi-Fi (en0)", "2001:", "Router", "192.168.1.1", "DNS"] {
            #expect(has(spoken, part), "\(part): \(spoken)")
        }
        #expect(!has(spoken, "fe80"), "\(spoken)")
    }

    @Test func thePublicAddressIsThereOnlyWithItsOption() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("publicAddress")
        #expect(try await !has(network.spoken(), "Public IP"))
        #expect(network.monitor.publicAddresses.ipv4 == .idle)
    }

    @Test func publicIPOpensToBothAddressesAndItsButtons() async throws {
        defer { network.store.cleanUp() }
        network.preferences.showPublicAddress = true
        try await network.read()
        try network.shown("publicAddress")
        #expect(try await has(network.spoken(), "Public IP", "203.0.113.7"))
        let spoken = try await open("Public IP")
        for part in ["2001:db8::1", "Location", "India", "Provider", "From geojs.io"] {
            #expect(has(spoken, part), "\(part): \(spoken)")
        }
        #expect(spoken.contains("Copy Address"), "\(spoken)")
        #expect(spoken.contains("Refresh"), "\(spoken)")
    }

    @Test func thisSessionShowsBothTotals() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("session")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Downloaded", RateFormat.total(8_400_000)), "\(spoken)")
        #expect(has(spoken, "Uploaded", RateFormat.total(1_200_000)), "\(spoken)")
    }

    @Test func topProcessesHaveADownAndAnUpColumn() async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("processes")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Top processes"), "\(spoken)")
        #expect(has(spoken, "Down", "Up"), "\(spoken)")
        #expect(has(spoken, "Browser", "Down \(rate(7_600_000))", "Up \(rate(310_000))"), "\(spoken)")
    }

    @Test func beforeAnyReadingNothingPretendsToBeZero() async throws {
        defer { network.store.cleanUp() }
        try network.shown("overview")
        let spoken = try await network.spoken()
        #expect(has(spoken, "Download", "Loading"), "\(spoken)")
        #expect(!has(spoken, "0 kB"), "\(spoken)")
    }

    /// Each direction keeps its own colour, so both are checked on their own.
    @Test(arguments: ["download", "upload"])
    func theUsersColoursReachTheOverviewAndTheGraph(wellID: String) async throws {
        defer { network.store.cleanUp() }
        try await network.read()
        for section in ["overview", "traffic"] {
            try network.shown(section)
            network.monitor.dropdownCustomization?.setColor(nil, wellID: wellID)
            #expect(try !drawsGreen(), "\(section)")
            network.monitor.dropdownCustomization?.setColor(RGBAColor(red: 0, green: 1, blue: 0), wellID: wellID)
            #expect(try drawsGreen(), "\(section)")
        }
    }

    /// Whether the drawn dropdown has a pixel of pure green, which no default colour is.
    private func drawsGreen() throws -> Bool {
        let image = try #require(ViewRenderer.image(of: network.monitor.detailView, width: 320, isDark: false))
        return (0..<image.pixelsWide).contains { x in
            (0..<image.pixelsHigh).contains { y in
                guard let color = image.pixelColor(x: x, y: y), color.alphaComponent > 0.9 else { return false }
                return color.greenComponent > 0.95 && color.redComponent < 0.1 && color.blueComponent < 0.1
            }
        }
    }

    @Test func theHeadersButtonOpensNetworkSettings() throws {
        defer { network.store.cleanUp() }
        let command = try #require(network.monitor.menuItems.first)
        #expect(command.id == "networkSettings")
        #expect(command.symbolName == "wifi")
    }
}
