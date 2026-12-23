import Foundation
import GaugeCore
import SystemKit

/// The kernel's memory pressure level.
public enum MemoryPressure: Sendable, Equatable {
    /// Plenty of memory is available.
    case normal
    /// The system is compressing and swapping to keep up.
    case warning
    /// Memory is critically short; apps may be terminated.
    case critical

    /// Maps `kern.memorystatus_vm_pressure_level` (1, 2 or 4); `nil` for any other value.
    public init?(kernelLevel: Int32) {
        switch kernelLevel {
        case 1: self = .normal
        case 2: self = .warning
        case 4: self = .critical
        default: return nil
        }
    }
}

/// Memory counters captured at one instant.
public struct MemorySnapshot: Sendable, Equatable {
    /// VM page counts.
    public let statistics: VMStatistics
    /// Installed physical memory, in bytes.
    public let physicalBytes: UInt64
    /// Swap usage; `nil` when that sysctl failed.
    public let swap: SwapUsage?
    /// Memory pressure level; `nil` when that sysctl failed or returned an unknown level.
    public let pressure: MemoryPressure?
    /// Per-process footprints; empty when processes were not requested.
    public let processes: [ProcessMemoryFootprint]
    /// Which app each process belongs to; none when processes were not requested.
    public let owners: ProcessOwners
    /// When the snapshot was taken.
    public let timestamp: ContinuousClock.Instant

    /// Creates a snapshot.
    public init(
        statistics: VMStatistics, physicalBytes: UInt64, swap: SwapUsage?, pressure: MemoryPressure?,
        processes: [ProcessMemoryFootprint], owners: ProcessOwners = .none, timestamp: ContinuousClock.Instant
    ) {
        self.statistics = statistics
        self.physicalBytes = physicalBytes
        self.swap = swap
        self.pressure = pressure
        self.processes = processes
        self.owners = owners
        self.timestamp = timestamp
    }
}

/// A source of memory snapshots.
///
/// The model talks to this protocol rather than to `SystemKit` directly, so tests can
/// substitute a scripted reader. Implementations may block; callers run them off the main actor.
public protocol MemoryReading: Sendable {
    /// Captures the current counters, including per-process footprints when `includeProcesses` is true.
    func read(includeProcesses: Bool) throws -> MemorySnapshot
}

/// Reads live counters from the kernel via `SystemKit`.
public struct SystemMemoryReader: MemoryReading {
    private let directory = ProcessDirectory()
    /// Logs once when the pressure sysctl starts or stops failing.
    private let pressureLog = FailureTransitionLog(category: "memory", subject: "Memory pressure")
    /// Logs once when the swap sysctl starts or stops failing.
    private let swapLog = FailureTransitionLog(category: "memory", subject: "Swap usage")

    /// Creates a reader.
    public init() {}

    /// Captures VM statistics, swap, pressure and, if requested, per-process footprints and
    /// the app each process belongs to.
    ///
    /// Throws only when the VM statistics can't be read; swap and pressure are optional
    /// extras, `nil` when their sysctl fails (logged when it starts and stops failing).
    public func read(includeProcesses: Bool) throws -> MemorySnapshot {
        let statistics = try HostMemory.statistics()
        let pressure = pressureLog.value { try HostMemory.pressureLevel() }.flatMap(MemoryPressure.init(kernelLevel:))
        let processes = includeProcesses ? Processes.memoryFootprints() : []
        // Before looking up the owners, which takes a moment and isn't part of the interval.
        let timestamp = ContinuousClock.now
        return MemorySnapshot(
            statistics: statistics, physicalBytes: ProcessInfo.processInfo.physicalMemory,
            swap: swapLog.value { try HostMemory.swapUsage() }, pressure: pressure,
            processes: processes, owners: includeProcesses ? directory.owners() : .none, timestamp: timestamp)
    }
}
