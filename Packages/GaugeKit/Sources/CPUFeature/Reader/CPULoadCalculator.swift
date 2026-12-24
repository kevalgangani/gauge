import SystemKit

/// CPU utilisation between two snapshots. All values are fractions in 0...1.
public struct CPULoad: Sendable, Equatable {
    /// Busy fraction across all cores combined.
    public let total: Double
    /// Busy fraction of each core, in core order; `nil` for one that slept all the time, so that its
    /// ticks didn't move.
    public let perCore: [Double?]
    /// Fraction spent in user mode (including niced processes), across all cores.
    public let user: Double
    /// Fraction spent in the kernel, across all cores.
    public let system: Double

    /// Creates a load value.
    public init(total: Double, perCore: [Double?], user: Double, system: Double) {
        self.total = total
        self.perCore = perCore
        self.user = user
        self.system = system
    }
}

// MARK: - Pure calculations
//
// Everything below is a pure function of its inputs: no clocks, no kernel calls.
// That keeps the arithmetic (counter wrap, zero intervals, pid reuse) unit-testable.

/// Tick deltas for one core, computed with wrapping subtraction because the
/// kernel's 32-bit counters wrap after long uptimes.
private struct TickDelta {
    let user: UInt64
    let system: UInt64
    let idle: UInt64

    init(from old: CPUTicks, to new: CPUTicks) {
        user = UInt64(new.user &- old.user) + UInt64(new.nice &- old.nice)
        system = UInt64(new.system &- old.system)
        idle = UInt64(new.idle &- old.idle)
    }

    var busy: UInt64 { user + system }
    var all: UInt64 { busy + idle }
}

/// Returns `part / whole`, or 0 when `whole` is 0 (never NaN).
private func ratio(_ part: UInt64, _ whole: UInt64) -> Double {
    whole == 0 ? 0 : Double(part) / Double(whole)
}

/// Computes CPU load between two tick samples.
///
/// Only the first `min(from.count, later.count)` cores are compared. An interval with no
/// elapsed ticks yields zero load.
func cpuLoad(from: [CPUTicks], to later: [CPUTicks]) -> CPULoad {
    let deltas = zip(from, later).map { TickDelta(from: $0, to: $1) }
    let user = deltas.reduce(0) { $0 + $1.user }
    let system = deltas.reduce(0) { $0 + $1.system }
    let all = deltas.reduce(0) { $0 + $1.all }
    return CPULoad(
        total: ratio(user + system, all),
        perCore: deltas.map { $0.all == 0 ? nil : ratio($0.busy, $0.all) },
        user: ratio(user, all),
        system: ratio(system, all))
}

/// Each process's CPU use between two samples, as a share of one core: a process busy on two
/// cores reads 2.0 (range 0...core count).
///
/// A process is counted only if it is in both samples, matched by pid and start time, which
/// drops processes that started or exited in between and pids reused by a new process.
/// A counter that went backwards is skipped. Returns `[]` when `elapsedNanos` is 0.
func processUse(
    from: [ProcessCPUTime], to later: [ProcessCPUTime], elapsedNanos: UInt64
) -> [ProcessSample<Double>] {
    guard elapsedNanos > 0 else { return [] }
    let previous = Dictionary(from.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
    return later.compactMap { current in
        guard let old = previous[current.pid], old.startedAt == current.startedAt,
            current.cpuTimeNanos >= old.cpuTimeNanos
        else { return nil }
        let used = current.cpuTimeNanos - old.cpuTimeNanos
        return ProcessSample(pid: current.pid, name: current.name, value: ratio(used, elapsedNanos))
    }
}

/// Converts a duration to whole nanoseconds, clamping negative durations to 0
/// and durations beyond `UInt64` to `UInt64.max`.
func nanoseconds(in duration: Duration) -> UInt64 {
    let nanos = (duration / .nanoseconds(1)).rounded(.down)
    guard nanos > 0 else { return 0 }
    // `nanos` is a whole number here, so `exactly` only fails beyond UInt64's range.
    return UInt64(exactly: nanos) ?? .max
}

/// The load between two snapshots and the `processLimit` busiest processes, or apps with
/// their helpers when `groupsByApp` is on, busiest first.
///
/// The model calls this rather than the two functions above so it does not have to
/// deal with the interval arithmetic itself.
func cpuUsage(from previous: CPUSnapshot, to current: CPUSnapshot, processLimit: Int, groupsByApp: Bool = false)
    -> (load: CPULoad, processes: [ProcessListRow<Double>])
{
    let elapsed = nanoseconds(in: current.timestamp - previous.timestamp)
    let use = processUse(from: previous.processes, to: current.processes, elapsedNanos: elapsed)
    return (
        cpuLoad(from: previous.cores, to: current.cores),
        current.owners.rows(for: use, byApp: groupsByApp, limit: processLimit, adding: +, rankedBy: { $0 })
    )
}
