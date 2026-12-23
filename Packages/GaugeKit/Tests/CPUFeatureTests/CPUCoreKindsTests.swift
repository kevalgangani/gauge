import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import CPUFeature

/// Pins that every kind of core has its own name and colour wherever the dropdown counts, names or
/// draws cores: on an M5 Pro, whose slower cores are its performance cores, on a chip with three kinds
/// and on one with a kind that Gauge doesn't know.
@Suite(.serialized) @MainActor struct CPUCoreKindsTests {
    private static let m5Pro = CPUTopology(chipName: "Apple M5 Pro", kinds: [(.performance, 10), (.super, 5)])
    private static let threeKinds = CPUTopology(
        chipName: "Test", kinds: [(.efficiency, 4), (.performance, 6), (.super, 2)])
    private static let newKinds = CPUTopology(
        chipName: "Test", kinds: [(.performance, 6), (.other("Turbo"), 1), (.other("Hyper"), 4)])

    /// A Mac on which the cores of the first group are 10% busy, of the second 20%, and so on.
    private func cpu(_ topology: CPUTopology) async -> SampleCPU {
        let start = ContinuousClock.now
        let results = (0..<2).map { sample in
            var cores = Array(repeating: CPUTicks(user: 0, system: 0, idle: 0, nice: 0), count: topology.coreCount)
            for (place, group) in topology.groups.enumerated() {
                let busy = 10 * (place + 1)
                for core in group.cores {
                    cores[core].user = UInt32(sample * busy)
                    cores[core].idle = UInt32(sample * (100 - busy))
                }
            }
            return Result<CPUSnapshot, any Error>.success(
                CPUSnapshot(cores: cores, processes: [], timestamp: start + .seconds(sample)))
        }
        return await SampleCPU(topology: topology, results: results).sampled()
    }

    private func spoken(_ cpu: SampleCPU) async throws -> [String] {
        try await HostedView(CPUCoresSection(model: cpu.monitor.model, preferences: cpu.preferences))
            .elements().map(\.spoken)
    }

    @Test func theM5ProHasSuperAndPerformanceCores() async throws {
        let cpu = await cpu(Self.m5Pro)
        let all = try await spoken(cpu)
        #expect(all.filter { $0.contains("core ") }.count == 15)
        #expect(all.contains("Performance core 10, 10%") && all.contains("Super core 1, 20%"))
        #expect(all.suffix(2) == ["10 Performance, 10%", "5 Super, 20%"])
        #expect(!all.contains { $0.contains("Efficiency") })
        cpu.preferences.groupsCoresByKind = true
        #expect(try await spoken(cpu).suffix(2) == ["Performance, 10 cores, 10%", "Super, 5 cores, 20%"])
        // The chip's row counts them all.
        let dropdown = try await HostedView(cpu.dropdown()).elements().map(\.spoken)
        #expect(dropdown.contains("Apple M5 Pro, 15 cores"))
    }

    @Test func threeKindsHaveThreeNames() async throws {
        let cpu = await cpu(Self.threeKinds)
        #expect(try await spoken(cpu).suffix(3) == ["4 Efficiency, 10%", "6 Performance, 20%", "2 Super, 30%"])
        cpu.preferences.groupsCoresByKind = true
        #expect(
            try await spoken(cpu).suffix(3) == [
                "Efficiency, 4 cores, 10%", "Performance, 6 cores, 20%", "Super, 2 cores, 30%",
            ])
    }

    @Test func aNewKindHasMacOSsName() async throws {
        let cpu = await cpu(Self.newKinds)
        let all = try await spoken(cpu)
        #expect(all.contains("Turbo core 1, 20%") && all.contains("Hyper core 4, 30%"))
        #expect(all.suffix(3) == ["6 Performance, 10%", "1 Turbo, 20%", "4 Hyper, 30%"])
        cpu.preferences.groupsCoresByKind = true
        #expect(
            try await spoken(cpu).suffix(3) == [
                "Performance, 6 cores, 10%", "Turbo, 1 core, 20%", "Hyper, 4 cores, 30%",
            ])
    }

    /// The segments of the ring, the bars and the names have one colour for each kind.
    @Test func eachKindHasItsOwnColour() {
        for topology in [Self.m5Pro, Self.threeKinds, Self.newKinds] {
            let groups = CPUCoreGroup.groups(perCore: nil, topology: topology)
            #expect(Set(groups.map(\.color)).count == groups.count)
            #expect(CPUCoreGroup.ringParts(groups).map(\.color) == groups.map(\.color))
        }
        let colors = CPUCoreGroup.groups(perCore: nil, topology: Self.threeKinds).map(\.color)
        #expect(colors == [GaugeColor.efficiencyCores, GaugeColor.capacity, GaugeColor.superCores])
    }

    /// Nothing has to be told apart, whatever macOS calls them, as in a virtual Mac.
    @Test(arguments: [CoreKind.unknown, .performance, .super, .other("Virtual")])
    func aSingleKindHasTheStandardColour(kind: CoreKind) {
        let topology = CPUTopology(chipName: "Test", kinds: [(kind, 4)])
        #expect(CPUCoreGroup.groups(perCore: nil, topology: topology).map(\.color) == [GaugeColor.capacity])
    }

    /// The cores of an M1 Ultra aren't in order: each bar has the load of its own core.
    @Test func coresOfAKindNeedNotBeNeighbours() {
        let topology = CPUTopology(
            chipName: "Test",
            groups: [
                CPUTopology.CoreGroup(kind: .efficiency, cores: [0, 3]),
                CPUTopology.CoreGroup(kind: .performance, cores: [1, 2, 4, 5]),
            ])
        let groups = CPUCoreGroup.groups(perCore: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6], topology: topology)
        #expect(groups.map { $0.cores.map(\.load) } == [[0.1, 0.4], [0.2, 0.3, 0.5, 0.6]])
    }

    /// cpu-m5-pro.png and cpu-three-kinds.png, to look at.
    @Test func rendersOtherChips() async throws {
        for (topology, name) in [(Self.m5Pro, "cpu-m5-pro"), (Self.threeKinds, "cpu-three-kinds")] {
            let cpu = await cpu(topology)
            cpu.preferences.groupsCoresByKind = topology.groups.count == 3
            try ViewRenderer.write(
                VStack(spacing: 0) {
                    CPUOverview(model: cpu.monitor.model)
                    CPUCoresSection(model: cpu.monitor.model, preferences: cpu.preferences)
                }.padding(14).background(Color(nsColor: .windowBackgroundColor)), named: name, width: 320)
        }
    }
}
