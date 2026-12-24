import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import CPUFeature

/// Pins the list of the busiest processes in the drawn dropdown. Its buttons are tested with the
/// shared section: pressed here they would act on real processes.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct CPUProcessesTests {
    private static let note = "Processes of other users and the system aren't shown."

    private func list(_ view: HostedView) async throws -> [String] {
        let all = try await view.elements().map(\.spoken)
        let start = try #require(all.firstIndex(of: "Top processes"), "\(all)")
        let end = try #require(all.firstIndex(of: Self.note), "\(all)")
        return Array(all[start..<end])
    }

    /// Shares of one core, which can be more than all of it.
    @Test func theBusiestAppsAreListedWithTheirShare() async throws {
        let view = HostedView(await SampleCPU().sampled().dropdown())
        #expect(
            try await list(view) == [
                "Top processes", "Process, CPU", "Xcode, 142.0%, Collapsed", "Safari, 38.6%, Collapsed",
                "Photos, 21.3%, Collapsed", "Music, 6.4%, Collapsed", "Mail, 2.1%, Collapsed",
            ])
    }

    @Test func aRowOpensToItsHelpersAndButtons() async throws {
        let view = HostedView(await SampleCPU().sampled().dropdown())
        try #require(try await view.element("Xcode")).press()
        let list = try await list(view)
        let start = try #require(list.firstIndex(of: "Xcode, 142.0%, Expanded"))
        #expect(
            list[(start + 1)...].prefix(4) == [
                "swift-frontend, 61.3%", "Xcode, 52.1%", "SourceKitService, 20.3%", "2 others, 8.3%",
            ])
        #expect(list.contains("Show in Finder") && list.contains("Quit") && list.contains("Force Quit"))
        #expect(list.contains("Safari, 38.6%, Collapsed"))
    }

    @Test func theListIsAsLongAsChosen() async throws {
        let cpu = await SampleCPU().sampled()
        cpu.preferences.processes.topProcessCount = 3
        #expect(
            try await list(HostedView(cpu.dropdown())).suffix(3).map { $0.prefix(5) } == ["Xcode", "Safar", "Photo"])
        cpu.preferences.processes.topProcessCount = 0
        let spoken = try await HostedView(cpu.dropdown()).elements().map(\.spoken)
        #expect(!spoken.contains("Top processes") && !spoken.contains(Self.note))
    }

    /// Ready with an empty list isn't the same as still loading.
    @Test func anEmptyListSaysSo() async throws {
        let start = ContinuousClock.now
        let results = (0..<2).map { index in
            Result<CPUSnapshot, any Error>.success(
                CPUSnapshot(
                    cores: [CPUTicks(user: UInt32(index), system: 0, idle: UInt32(index), nice: 0)], processes: [],
                    timestamp: start + .seconds(index)))
        }
        let cpu = await SampleCPU(topology: SampleCPU.ungrouped, results: results).sampled()
        #expect(try await list(HostedView(cpu.dropdown())).last == "No processes to show")
    }
}
