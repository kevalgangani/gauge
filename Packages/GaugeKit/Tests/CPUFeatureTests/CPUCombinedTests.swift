import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import CPUFeature

/// Pins CPU's block in the Combined dropdown, closed and opened.
@Suite(.serialized) @MainActor struct CPUCombinedTests {
    @Test func combinedShowsTheRingWithTwoReadings() async throws {
        let cpu = await SampleCPU().sampled()
        #expect(
            try await spoken(cpu.monitor.combinedSummary) == [
                "CPU load, 24%", "1 min load, 2.07", "Uptime, 4 days, 18 hr",
            ])
    }

    /// Opened, its block has the main graph and the first processes. The graph keeps its legend, because
    /// its blue is the user's share, and the ring's blue above it the performance cores.
    @Test func anOpenBlockHasTheGraphWithItsLegendAndTheProcesses() async throws {
        let cpu = await SampleCPU().sampled()
        #expect(
            try await spoken(#require(cpu.monitor.combinedDetail)) == [
                "CPU history, User: 16%, System: 8%", "System, 8%", "User, 16%", "Idle, 76%", "Xcode, 142.0%",
                "Safari, 38.6%", "Photos, 21.3%",
            ])
    }

    /// Without the graph, and with "None" for the processes, a block would open to nothing.
    @Test func aBlockWithNothingToShowDoesNotOpen() async throws {
        let cpu = await SampleCPU().sampled()
        cpu.preferences.processes.topProcessCount = 0
        #expect(try await spoken(#require(cpu.monitor.combinedDetail)).last == "Idle, 76%")
        cpu.customization?.setShown(false, sectionID: "graph")
        #expect(cpu.monitor.combinedDetail == nil)
        cpu.preferences.processes.topProcessCount = 3
        #expect(try await spoken(#require(cpu.monitor.combinedDetail)).first == "Xcode, 142.0%")
        cpu.customization?.setShown(false, sectionID: "processes")
        #expect(cpu.monitor.combinedDetail == nil)
    }
}
