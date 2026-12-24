import CPUFeature
import GaugeTestSupport
import SystemKit
import os

/// A reader that returns scripted results in order, then fails.
final class FakeCPUReader: CPUReading {
    private let script: ReadScript<CPUSnapshot>
    private let includeProcessesLog = OSAllocatedUnfairLock<[Bool]>(initialState: [])

    init(_ results: [Result<CPUSnapshot, any Error>]) {
        script = ReadScript(results)
    }

    /// The `includeProcesses` argument of every read so far.
    var includeProcessesRequests: [Bool] { includeProcessesLog.withLock { $0 } }

    /// How many reads have been attempted.
    var readCount: Int { includeProcessesRequests.count }

    func read(includeProcesses: Bool) throws -> CPUSnapshot {
        includeProcessesLog.withLock { $0.append(includeProcesses) }
        return try script.next()
    }
}

/// A fixed reference time, so snapshot timestamps differ by exactly `at` seconds.
private let origin = ContinuousClock.Instant.now

/// A one-core snapshot taken `at` seconds after a fixed origin.
func snapshot(busy: UInt32, idle: UInt32, processes: [ProcessCPUTime] = [], at seconds: Int)
    -> CPUSnapshot
{
    snapshot(busy: busy, idle: idle, processes: processes, at: .seconds(seconds))
}

/// A one-core snapshot taken `offset` after a fixed origin.
func snapshot(busy: UInt32, idle: UInt32, processes: [ProcessCPUTime] = [], at offset: Duration)
    -> CPUSnapshot
{
    CPUSnapshot(
        cores: [CPUTicks(user: busy, system: 0, idle: idle, nice: 0)],
        processes: processes,
        timestamp: origin + offset)
}
