import SystemKit
import Testing

@testable import MemoryFeature

@Suite struct MemoryCalculatorTests {
    private let gib: UInt64 = 1 << 30

    @Test func usageFollowsActivityMonitorDefinitions() {
        let usage = memoryUsage(from: fixtureStatistics(), physicalBytes: fixturePhysicalBytes)
        #expect(usage.physicalBytes == 16 * gib)
        #expect(usage.appBytes == 4 * gib)
        #expect(usage.wiredBytes == 2 * gib)
        #expect(usage.compressedBytes == 1 * gib)
        #expect(usage.cachedBytes == 4 * gib)
        #expect(usage.usedBytes == 7 * gib)
        #expect(usage.usedFraction == 0.4375)
    }

    @Test func appMemoryNeverUnderflows() {
        let usage = memoryUsage(
            from: fixtureStatistics(internalPages: 327_680, purgeablePages: 400_000),
            physicalBytes: fixturePhysicalBytes)
        #expect(usage.appBytes == 0)
    }

    @Test func fractionsClampToOne() {
        let usage = memoryUsage(from: fixtureStatistics(wiredPages: 2_000_000), physicalBytes: fixturePhysicalBytes)
        #expect(usage.usedFraction == 1)
    }

    @Test func zeroPhysicalMemoryGivesZeroFractions() {
        let usage = memoryUsage(from: fixtureStatistics(), physicalBytes: 0)
        #expect(usage.usedFraction == 0)
    }

    @Test func pressureLevelMapsKernelValues() {
        #expect(MemoryPressure(kernelLevel: 1) == .normal)
        #expect(MemoryPressure(kernelLevel: 2) == .warning)
        #expect(MemoryPressure(kernelLevel: 4) == .critical)
        for level: Int32 in [0, 3, 8] {
            #expect(MemoryPressure(kernelLevel: level) == nil)
        }
    }

    @Test func topProcessesSortByFootprintThenPid() {
        let footprints = [(1, 100), (2, 300), (3, 200), (4, 300)].map { pid, bytes in
            ProcessMemoryFootprint(pid: Int32(pid), name: "p\(pid)", bytes: UInt64(bytes))
        }
        #expect(topProcesses(footprints, limit: 3).map(\.subject.name) == ["p2", "p4", "p3"])
        #expect(topProcesses(footprints, limit: 0).isEmpty)
    }
}
