import Foundation
import Testing

@testable import SystemKit

/// Mach, sysctl and libproc work on CI virtual machines, so these are not tagged `.hardware`.
@Suite struct HostMemoryTests {
    @Test func statisticsArePlausible() throws {
        let stats = try HostMemory.statistics()
        #expect([4096, 16384].contains(stats.pageSize))
        #expect(stats.wiredPages > 0)
        #expect(
            (stats.wiredPages + stats.compressorPages) * stats.pageSize <= ProcessInfo.processInfo.physicalMemory)
    }

    @Test func activeAndInactivePagesFitInMemory() throws {
        let stats = try HostMemory.statistics()
        #expect(stats.activePages > 0)
        #expect((stats.activePages + stats.inactivePages) * stats.pageSize <= ProcessInfo.processInfo.physicalMemory)
    }

    @Test func pageCountersOnlyGrow() throws {
        let first = try HostMemory.statistics()
        let second = try HostMemory.statistics()
        #expect(second.pageins >= first.pageins)
        #expect(second.pageouts >= first.pageouts)
        #expect(second.swapouts >= first.swapouts)
    }

    @Test func swapUsedNeverExceedsTotal() throws {
        let swap = try HostMemory.swapUsage()
        #expect(swap.usedBytes <= swap.totalBytes)
    }

    @Test func pressureLevelIsAKernelValue() throws {
        #expect([1, 2, 4].contains(try HostMemory.pressureLevel()))
    }

    @Test func footprintsIncludeThisProcess() {
        let mine = Processes.memoryFootprints().first { $0.pid == getpid() }
        #expect((mine?.bytes ?? 0) > 0)
        #expect((mine?.residentBytes ?? 0) > 0)
        #expect(mine?.name.isEmpty == false)
    }
}
