import SystemKit

/// One run of a process, which its pid alone doesn't tell from a later one.
private struct ProcessRun: Hashable {
    let pid: Int32
    let startedAt: UInt64

    init(_ process: ProcessEnergy) {
        pid = process.pid
        startedAt = process.startedAt
    }
}

/// Each process's average power between two readings, in watts. Pure, so it is tested without
/// a clock or a kernel.
///
/// Only a process in both readings counts, matched by pid and start time. Without an earlier
/// reading a process's counter holds everything it has used since it started, which would show
/// as one huge spike: that goes for a new process, and for one whose pid belonged to another
/// before. Both are measured from the next reading on; one that has exited is gone at once. A
/// counter that went backwards is skipped, and so is a process that used nothing.
func processPower(
    from earlier: [ProcessEnergy], to later: [ProcessEnergy], elapsed: Duration
) -> [ProcessSample<Double>] {
    let nanoseconds = elapsed / .nanoseconds(1)
    guard nanoseconds > 0 else { return [] }
    let previous = Dictionary(
        earlier.map { (ProcessRun($0), $0.nanojoules) }, uniquingKeysWith: { first, _ in first })
    return later.compactMap { process in
        guard let before = previous[ProcessRun(process)], process.nanojoules > before else { return nil }
        // Nanojoules per nanosecond are joules per second: watts.
        return ProcessSample(
            pid: process.pid, name: process.name, value: Double(process.nanojoules - before) / nanoseconds)
    }
}
