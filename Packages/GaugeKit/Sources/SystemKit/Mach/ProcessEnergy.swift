import Darwin

/// Processor energy one run of a process has used since it started.
public struct ProcessEnergy: Sendable, Equatable {
    /// Process identifier.
    public let pid: Int32
    /// When this run started, in the kernel's clock ticks. With the pid it tells a process
    /// from a later one given the same pid; it is no date.
    public let startedAt: UInt64
    /// Process name, falling back to the executable file name or "pid <n>".
    public let name: String
    /// Energy used so far, in nanojoules.
    public let nanojoules: UInt64

    /// Creates a process energy record.
    public init(pid: Int32, startedAt: UInt64, name: String, nanojoules: UInt64) {
        self.pid = pid
        self.startedAt = startedAt
        self.name = name
        self.nanojoules = nanojoules
    }
}

extension Processes {
    /// Returns the energy used so far by every process Gauge may ask about, the user's own;
    /// skips the rest.
    ///
    /// The number is `ri_energy_nj` from `proc_pid_rusage`. The header names it but doesn't
    /// describe it. Measured with processes started for the purpose (December 2026, macOS 27.3,
    /// M4 Max):
    /// - It is the processor cores' energy in nanojoules, on both kinds of core, and follows
    ///   the load: 1, 2, 4 and 8 busy performance cores read 3.8, 6.9, 10.2 and 18.7 W, and a
    ///   core busy a quarter of the time a fifth of a fully busy one.
    /// - It leaves out what the rest of the Mac uses for the process. The whole Mac drew 10.6,
    ///   12.3, 12.8 and 23.6 W more meanwhile, and a process that kept the graphics processor
    ///   busy through Metal read 0.006 W.
    /// - Child processes have counters of their own, and don't add to their parent's.
    /// - It is up to date even while the process runs: readings 0.1 s apart are steady.
    ///
    /// `ri_billed_energy`, which version 4 of the structure has too, is something else: the
    /// energy other processes, such as system services, used on this one's behalf. It stayed
    /// at 0 for the busy cores above.
    public static func energy() -> [ProcessEnergy] {
        allPIDs().compactMap { pid in
            var usage = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
                }
            }
            guard status == 0 else { return nil }
            return ProcessEnergy(
                pid: pid, startedAt: usage.ri_proc_start_abstime, name: name(of: pid),
                nanojoules: usage.ri_energy_nj)
        }
    }
}
