import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import CPUFeature

@Suite struct CPUCoreGroupTests {
    /// In kernel order, which is also the design's.
    @Test func efficiencyCoresComeFirst() {
        let topology = CPUTopology(chipName: "Test", kinds: [(.efficiency, 2), (.performance, 3)])
        let groups = CPUCoreGroup.groups(perCore: [0.1, 0.2, 0.3, 0.4, 0.5], topology: topology)
        #expect(groups.map(\.kind) == [.efficiency, .performance])
        #expect(groups.map { $0.cores.map(\.load) } == [[0.1, 0.2], [0.3, 0.4, 0.5]])
        #expect(groups.map { $0.cores.map(\.number) } == [[1, 2], [1, 2, 3]])
    }

    @Test func aGroupIsAsBusyAsItsCoresAreOnAverage() {
        let groups = CPUCoreGroup.groups(perCore: SampleCPU.coreLoads, topology: SampleCPU.grouped)
        #expect(groups.map { ($0.load * 1_000).rounded() } == [420, 170])
    }

    /// macOS puts cores to sleep: one that didn't run at all says nothing about how busy the others are.
    @Test func aSleepingCoreDoesNotCountInItsGroup() {
        let groups = CPUCoreGroup.groups(perCore: [0.5, nil, 0.3, nil], topology: SampleCPU.ungrouped)
        #expect(groups.map { ($0.load * 100).rounded() } == [40])
        #expect(groups.first?.cores.map(\.load) == [0.5, nil, 0.3, nil])
        let asleep = CPUCoreGroup.groups(perCore: [nil, nil], topology: SampleCPU.ungrouped)
        #expect(asleep.map(\.load) == [0])
    }

    @Test func coresThatCannotBeToldApartAreOneGroup() {
        let groups = CPUCoreGroup.groups(perCore: [0.1, 0.2, 0.3, 0.4], topology: SampleCPU.ungrouped)
        #expect(groups.map(\.kind) == [.unknown])
        #expect(groups.first?.cores.count == 4)
    }

    /// While loading, and after a failed read, the bars and the ring keep their places.
    @Test func withoutAReadingEveryCoreIsThereAndIdle() {
        let groups = CPUCoreGroup.groups(perCore: nil, topology: SampleCPU.grouped)
        #expect(groups.map(\.cores.count) == [4, 10])
        #expect(groups.map(\.load) == [0, 0])
    }

    @Test func loadsStayBetweenNothingAndFull() {
        let groups = CPUCoreGroup.groups(perCore: [-0.5, 1.5, 0, 0], topology: SampleCPU.ungrouped)
        #expect(groups.first?.cores.map(\.load) == [0, 1, 0, 0])
    }

    /// As long as its share of the cores, filled by its load.
    @Test func eachGroupIsASegmentOfTheRing() throws {
        let groups = CPUCoreGroup.groups(perCore: SampleCPU.coreLoads, topology: SampleCPU.grouped)
        let parts = CPUCoreGroup.ringParts(groups)
        try #require(parts.count == 2)
        let shares: [Double] = [4.0 / 14, 10.0 / 14]
        #expect(parts.map(\.fraction) == shares)
        #expect(parts.map { ($0.fill * 1_000).rounded() } == [420, 170])
        #expect(parts.map(\.color) == [GaugeColor.efficiencyCores, GaugeColor.capacity])
        let single = CPUCoreGroup.ringParts(
            CPUCoreGroup.groups(perCore: [0.1, 0.2, 0.3, 0.4], topology: SampleCPU.ungrouped))
        #expect(single == [RingPart(fraction: 1, color: GaugeColor.capacity, fill: 0.25)])
    }
}
