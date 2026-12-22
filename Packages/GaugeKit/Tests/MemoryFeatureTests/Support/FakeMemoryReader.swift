import MemoryFeature
import SystemKit
import os

/// The error a `FakeMemoryReader` throws for a scripted failure or once its script runs out.
struct ReadFailure: Error {}

/// A reader that returns scripted results in order, then fails once exhausted.
///
/// Thread-safe without `@unchecked Sendable`: all mutable state sits behind locks.
final class FakeMemoryReader: MemoryReading {
    private let script: OSAllocatedUnfairLock<[Result<MemorySnapshot, any Error>]>
    private let includeProcessesLog = OSAllocatedUnfairLock<[Bool]>(initialState: [])

    init(_ results: [Result<MemorySnapshot, any Error>]) {
        script = OSAllocatedUnfairLock(initialState: results)
    }

    /// The `includeProcesses` argument of every read so far.
    var includeProcessesRequests: [Bool] { includeProcessesLog.withLock { $0 } }

    /// How many reads have been attempted.
    var readCount: Int { includeProcessesRequests.count }

    func read(includeProcesses: Bool) throws -> MemorySnapshot {
        includeProcessesLog.withLock { $0.append(includeProcesses) }
        let next = script.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        guard let next else { throw ReadFailure() }
        return try next.get()
    }
}

/// Bytes per page in the fixture.
let fixturePageSize: UInt64 = 16_384
/// Physical memory in the fixture: 16 GiB (1 048 576 pages).
let fixturePhysicalBytes: UInt64 = 1_048_576 * fixturePageSize

/// A fixed reference time, so snapshot timestamps differ by exactly `at` seconds.
private let origin = ContinuousClock.Instant.now

/// The fixture's page counts: by default App 4 GiB, Wired 2 GiB, Compressed 1 GiB, Cached 4 GiB.
/// Active and inactive pages default to 0, as do the page-in and page-out counters.
func fixtureStatistics(
    internalPages: UInt64 = 327_680, purgeablePages: UInt64 = 65_536, wiredPages: UInt64 = 131_072,
    compressorPages: UInt64 = 65_536, activePages: UInt64 = 0, inactivePages: UInt64 = 0, pageins: UInt64 = 0,
    pageouts: UInt64 = 0, swapouts: UInt64 = 0
) -> VMStatistics {
    VMStatistics(
        pageSize: fixturePageSize, freePages: 262_144, wiredPages: wiredPages, internalPages: internalPages,
        externalPages: 196_608, purgeablePages: purgeablePages, compressorPages: compressorPages,
        activePages: activePages, inactivePages: inactivePages, pageins: pageins, pageouts: pageouts,
        swapouts: swapouts)
}

/// A fixture snapshot taken `at` seconds after a fixed origin.
func memorySnapshot(
    internalPages: UInt64 = 327_680, purgeablePages: UInt64 = 65_536, wiredPages: UInt64 = 131_072,
    compressorPages: UInt64 = 65_536, swap: SwapUsage? = SwapUsage(totalBytes: 2 << 30, usedBytes: 1 << 30),
    pressure: MemoryPressure? = .normal, processes: [ProcessMemoryFootprint] = [], activePages: UInt64 = 0,
    pageins: UInt64 = 0, pageouts: UInt64 = 0, swapouts: UInt64 = 0, at seconds: Int
) -> MemorySnapshot {
    MemorySnapshot(
        statistics: fixtureStatistics(
            internalPages: internalPages, purgeablePages: purgeablePages, wiredPages: wiredPages,
            compressorPages: compressorPages, activePages: activePages, pageins: pageins, pageouts: pageouts,
            swapouts: swapouts),
        physicalBytes: fixturePhysicalBytes, swap: swap, pressure: pressure, processes: processes,
        timestamp: origin + .seconds(seconds))
}
