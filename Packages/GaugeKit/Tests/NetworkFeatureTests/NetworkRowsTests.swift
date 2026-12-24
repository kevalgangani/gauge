import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import NetworkFeature
@testable import SystemKit

/// Rows that have to wrap, and Combined's open block.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct NetworkRowsTests {
    @Test func openingCombinedsBlockReadsProcessesAndClosingStops() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        network.monitor.summaryDidOpen()
        let detail = try #require(network.monitor.combinedDetail)
        network.monitor.detailDidOpen()
        let deadline = ContinuousClock.now + .seconds(10)
        while network.monitor.processes.processes == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(network.processReader.readCount > 0 && network.monitor.processes.isSampling)
        // The block shows the graph and the list, and nothing of the other sections.
        let spoken = try await network.spoken(detail)
        #expect(spoken.contains { $0.hasPrefix("Network history") }, "\(spoken)")
        #expect(spoken.contains { $0.hasPrefix("Browser") }, "\(spoken)")
        // The speeds are in the overview above, but nothing there says what the two colours are.
        #expect(spoken.contains { $0.hasPrefix("Down, peak") }, "\(spoken)")
        #expect(spoken.contains { $0.hasPrefix("Up, peak") }, "\(spoken)")
        #expect(!spoken.contains { $0.contains("Local IP") || $0.contains("VPN") }, "\(spoken)")
        network.monitor.detailDidClose()
        #expect(!network.monitor.processes.isSampling)
        network.monitor.summaryDidClose()
    }

    /// The board's block: a symbol as round as the other modules' rings, then both speeds. The connection, the
    /// VPN and the address are in the dropdown.
    @Test func combinedsSummaryIsTheTwoSpeeds() async throws {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        #expect(try await network.spoken(network.monitor.combinedSummary) == ["Download, Loading", "Upload, Loading"])
        try await network.read()
        #expect(
            try await network.spoken(network.monitor.combinedSummary) == ["Download, 8.4 MB/s", "Upload, 1.2 MB/s"])
        let failing = MadeUpNetwork(snapshots: [])
        defer { failing.store.cleanUp() }
        await failing.monitor.model.sample()
        #expect(try await failing.spoken(failing.monitor.combinedSummary) == ["Download, No data", "Upload, No data"])
    }

    /// The dimmed symbol says it to the eye. Adapters without a connection aren't listed at all if the user
    /// wants that.
    @Test(arguments: [true, false])
    func withoutAConnectionTheSummarySaysSo(showsInactive: Bool) async throws {
        let unplugged = [0, 1].map { second in
            Result<NetworkSnapshot, any Error>.success(snapshot([record("en0", in: 0, out: 0)], at: second))
        }
        let network = MadeUpNetwork(snapshots: unplugged)
        defer { network.store.cleanUp() }
        network.preferences.showInactiveAdapters = showsInactive
        for _ in 0..<2 { await network.monitor.model.sample() }
        let spoken = try await network.spoken(network.monitor.combinedSummary)
        #expect(spoken.first == "Connection, Not connected" && spoken.count == 3, "\(spoken)")
    }

    @Test func aLongPublicAddressTakesASecondLine() async throws {
        let long = PublicAddressInfo(
            family: .ipv6, address: "2001:db8:1234:5678:9abc:def0:1234:5678", countryCode: "IN",
            countryName: "India", regionName: "Gujarat", asn: "55836", organization: "Example")
        func height(_ service: FakePublicAddress) async throws -> CGFloat {
            let network = MadeUpNetwork(publicAddress: service)
            defer { network.store.cleanUp() }
            network.preferences.showPublicAddress = true
            try await network.read()
            try network.shown("publicAddress")
            let view = HostedView(network.monitor.detailView)
            try await view.resizeToFit()
            return try frame("Public IP", in: try await view.elements()).height
        }
        let short = try await height(.both())
        let taller = try await height(FakePublicAddress([.ipv6: .success(long)]))
        #expect(taller > short + 8, "\(short), then \(taller)")
    }

    /// "Not connected" is short in English; a narrow dropdown stands in for a long translation.
    @Test func aLongVPNStateTakesASecondLine() async throws {
        // The section alone: the dropdown has a width of its own.
        let section = NetworkInterfaceRows(
            rows: [], loadState: .ready, options: .standard,
            configuration: MadeUpNetwork.configuration.withoutVPN)
        func height(width: CGFloat) async throws -> CGFloat {
            let view = HostedView(section, width: width)
            try await view.resizeToFit()
            return try frame("VPN", in: try await view.elements()).height
        }
        let wide = try await height(width: 320)
        let narrow = try await height(width: 110)
        #expect(narrow > wide + 8, "\(wide), then \(narrow)")
    }

    private func frame(_ label: String, in elements: [AccessibilityElement]) throws -> CGRect {
        try #require(elements.first { $0.spoken.hasPrefix(label) }, "\(elements.map(\.spoken))").frame
    }
}

extension NetworkConfiguration {
    fileprivate var withoutVPN: NetworkConfiguration {
        NetworkConfiguration(
            primaryInterface: primaryInterface, primaryService: primaryService, ipv4Router: ipv4Router,
            ipv6Router: ipv6Router, dnsServers: dnsServers,
            services: services.filter { $0.serviceID != "vpn" })
    }
}
