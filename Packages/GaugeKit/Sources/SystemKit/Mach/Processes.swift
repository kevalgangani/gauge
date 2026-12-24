// Hand-written over libproc calls: no maintained Swift library wraps per-process CPU times.
import Darwin

/// Cumulative CPU time consumed by one process.
public struct ProcessCPUTime: Sendable, Equatable {
    /// Process identifier.
    public let pid: Int32
    /// When this run started, in the kernel's clock ticks. With the pid it tells a process
    /// from a later one given the same pid; it is no date.
    public let startedAt: UInt64
    /// Process name, falling back to the executable file name or "pid <n>".
    public let name: String
    /// Cumulative user plus system CPU time, in nanoseconds.
    public let cpuTimeNanos: UInt64

    /// Creates a process CPU time record.
    public init(pid: Int32, startedAt: UInt64, name: String, cpuTimeNanos: UInt64) {
        self.pid = pid
        self.startedAt = startedAt
        self.name = name
        self.cpuTimeNanos = cpuTimeNanos
    }
}

/// Process enumeration.
public enum Processes {
    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }()

    /// Returns cumulative CPU time for every visible process; skips pids that fail.
    public static func cpuTimes() -> [ProcessCPUTime] {
        allPIDs().compactMap { pid in
            var usage = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard status == 0 else { return nil }
            let ticks = usage.ri_user_time &+ usage.ri_system_time
            let nanos =
                ticks / timebase.denom * timebase.numer
                + ticks % timebase.denom * timebase.numer / timebase.denom
            return ProcessCPUTime(
                pid: pid, startedAt: usage.ri_proc_start_abstime, name: name(of: pid), cpuTimeNanos: nanos)
        }
    }

    /// Every live process id; shared with other SystemKit readers (for example, process memory).
    static func allPIDs() -> [pid_t] {
        let needed = proc_listallpids(nil, 0)
        guard needed > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(needed) + 64)
        let bytes = pids.count * MemoryLayout<pid_t>.stride
        let filled = proc_listallpids(&pids, Int32(bytes))
        guard filled > 0 else { return [] }
        return pids.prefix(Int(filled)).filter { $0 > 0 }
    }

    /// The short name of `pid`; shared with other SystemKit readers.
    static func name(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: 256)
        let nameLength = Int(proc_name(pid, &buffer, UInt32(buffer.count)))
        if nameLength > 0 {
            // Lossy UTF-8 on purpose (see below).
            // swiftlint:disable:next optional_data_string_conversion
            let name = String(decoding: buffer.prefix(nameLength), as: UTF8.self)
            if !name.isEmpty { return name }
        }
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let pathLength = Int(proc_pidpath(pid, &path, UInt32(path.count)))
        if pathLength > 0,
            // Lossy UTF-8 on purpose: invalid bytes display as U+FFFD instead of dropping the name.
            // swiftlint:disable:next optional_data_string_conversion
            let last = String(decoding: path.prefix(pathLength), as: UTF8.self)
                .split(separator: "/").last
        {
            return String(last)
        }
        return "pid \(pid)"
    }
}
